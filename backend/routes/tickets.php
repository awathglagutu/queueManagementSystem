<?php

const ACTIVE_STATUSES = ['waiting', 'called', 'serving'];

// Allowed status changes for operators. Anything else is rejected by the server.
const STATUS_TRANSITIONS = [
    'waiting' => ['called', 'cancelled'],
    'called'  => ['serving', 'completed', 'no_show', 'waiting'],
    'serving' => ['completed'],
];

const TICKET_SELECT = "
    SELECT t.*, c.code AS counter_code, c.name AS counter_name, c.avg_service_minutes,
           u.full_name AS user_name, u.email AS user_email, s.full_name AS served_by_name,
           (SELECT COUNT(*) FROM queue_tickets x
              WHERE x.counter_id = t.counter_id AND x.ticket_date = t.ticket_date
                AND x.status = 'waiting' AND x.queue_number < t.queue_number) AS people_ahead
    FROM queue_tickets t
    JOIN service_counters c ON c.id = t.counter_id
    JOIN users u ON u.id = t.user_id
    LEFT JOIN users s ON s.id = t.served_by";

function format_ticket(array $t): array
{
    $ahead = $t['status'] === 'waiting' ? (int)$t['people_ahead'] : 0;
    return [
        'id'                 => (int)$t['id'],
        'ticket_code'        => $t['ticket_code'],
        'queue_number'       => (int)$t['queue_number'],
        'ticket_date'        => $t['ticket_date'],
        'status'             => $t['status'],
        'note'               => $t['note'],
        'counter'            => ['id' => (int)$t['counter_id'], 'code' => $t['counter_code'], 'name' => $t['counter_name']],
        'user'               => ['id' => (int)$t['user_id'], 'full_name' => $t['user_name'], 'email' => $t['user_email']],
        'served_by'          => $t['served_by_name'],
        'people_ahead'       => $ahead,
        'estimated_wait_min' => $ahead * (int)$t['avg_service_minutes'],
        'created_at'         => $t['created_at'],
        'called_at'          => $t['called_at'],
        'completed_at'       => $t['completed_at'],
        'cancelled_at'       => $t['cancelled_at'],
        'updated_at'         => $t['updated_at'],
    ];
}

function find_ticket(int $id): array
{
    $stmt = db()->prepare(TICKET_SELECT . ' WHERE t.id = ?');
    $stmt->execute([$id]);
    $t = $stmt->fetch();
    if (!$t) fail(404, 'Ticket not found.');
    return $t;
}

/** Loads a ticket and checks the caller may see it (owner or operator). */
function visible_ticket(int $id, array $user): array
{
    $t = find_ticket($id);
    if ($user['role'] !== 'operator' && (int)$t['user_id'] !== $user['id']) {
        fail(404, 'Ticket not found.'); // do not reveal other users' tickets
    }
    return $t;
}

function tickets_list(): void
{
    $user = require_auth();
    $where = [];
    $params = [];

    if ($user['role'] !== 'operator') {
        $where[] = 't.user_id = ?';
        $params[] = $user['id'];
    }
    if (!empty($_GET['counter_id'])) {
        $cid = filter_var($_GET['counter_id'], FILTER_VALIDATE_INT);
        if ($cid === false) fail(422, 'counter_id must be a number.');
        $where[] = 't.counter_id = ?';
        $params[] = $cid;
    }
    if (!empty($_GET['date'])) {
        $date = $_GET['date'] === 'today' ? today() : $_GET['date'];
        $d = DateTime::createFromFormat('Y-m-d', $date);
        if (!$d || $d->format('Y-m-d') !== $date) fail(422, 'date must be YYYY-MM-DD or "today".');
        $where[] = 't.ticket_date = ?';
        $params[] = $date;
    }
    if (!empty($_GET['status'])) {
        $statuses = array_filter(explode(',', $_GET['status']));
        $valid = ['waiting', 'called', 'serving', 'completed', 'cancelled', 'no_show', 'active'];
        foreach ($statuses as $s) if (!in_array($s, $valid, true)) fail(422, "Unknown status '$s'.");
        if (in_array('active', $statuses, true)) $statuses = array_merge(array_diff($statuses, ['active']), ACTIVE_STATUSES);
        $where[] = 't.status IN (' . implode(',', array_fill(0, count($statuses), '?')) . ')';
        array_push($params, ...$statuses);
    }

    $sql = TICKET_SELECT . ($where ? ' WHERE ' . implode(' AND ', $where) : '')
         . ($user['role'] === 'operator'
            ? ' ORDER BY t.ticket_date DESC, c.code, t.queue_number'
            : ' ORDER BY t.ticket_date DESC, t.created_at DESC')
         . ' LIMIT 200';
    $stmt = db()->prepare($sql);
    $stmt->execute($params);
    ok(array_map('format_ticket', $stmt->fetchAll()));
}

function tickets_show(int $id): void
{
    ok(format_ticket(visible_ticket($id, require_auth())));
}

/**
 * BUSINESS RULE: issue sequential queue numbers per counter per day.
 * - Numbers start at 1 each day for each counter and increase by 1 (cancelled numbers are never reused).
 * - Counter must exist, be active and open.
 * - A user may hold only one active ticket (waiting/called/serving) per counter per day.
 * The number is allocated inside a write-locked transaction (BEGIN IMMEDIATE) and the
 * UNIQUE(counter_id, ticket_date, queue_number) constraint guarantees no duplicates.
 */
function tickets_create(): void
{
    $user = require_role('user');
    $b = request_body();
    $counterId = int_field($b, 'counter_id');
    $note = str_field($b, 'note');

    $errors = [];
    if ($counterId === null || $counterId === PHP_INT_MIN || $counterId < 1) $errors['counter_id'] = 'Choose a service counter.';
    if (mb_strlen($note) > 200) $errors['note'] = 'Note must be at most 200 characters.';
    if ($errors) fail(422, 'Please correct the highlighted fields.', $errors);

    $pdo = db();
    $pdo->exec('BEGIN IMMEDIATE'); // takes the write lock before reading MAX(queue_number)
    try {
        $c = $pdo->prepare('SELECT * FROM service_counters WHERE id = ?');
        $c->execute([$counterId]);
        $counter = $c->fetch();
        if (!$counter || !$counter['is_active']) fail(404, 'Service counter not found.');
        if (!$counter['is_open']) fail(409, "Counter {$counter['code']} ({$counter['name']}) is closed and not issuing tickets.");

        $date = today();
        $dup = $pdo->prepare("SELECT ticket_code FROM queue_tickets
                              WHERE user_id = ? AND counter_id = ? AND ticket_date = ? AND status IN ('waiting','called','serving')");
        $dup->execute([$user['id'], $counterId, $date]);
        if ($existing = $dup->fetchColumn()) {
            fail(409, "You already have an active ticket ($existing) for this counter today.");
        }

        $next = $pdo->prepare('SELECT COALESCE(MAX(queue_number), 0) + 1 FROM queue_tickets WHERE counter_id = ? AND ticket_date = ?');
        $next->execute([$counterId, $date]);
        $number = (int)$next->fetchColumn();
        $code = sprintf('%s-%03d', strtoupper($counter['code']), $number);

        $ins = $pdo->prepare("INSERT INTO queue_tickets (user_id, counter_id, ticket_date, queue_number, ticket_code, status, note, created_at, updated_at)
                              VALUES (?, ?, ?, ?, ?, 'waiting', ?, ?, ?)");
        $ins->execute([$user['id'], $counterId, $date, $number, $code, $note === '' ? null : $note, now(), now()]);
        $id = (int)$pdo->lastInsertId();
        $pdo->exec('COMMIT');
    } catch (Throwable $e) {
        $pdo->exec('ROLLBACK');
        throw $e;
    }
    ok(format_ticket(find_ticket($id)), "Ticket $code issued.", 201);
}

/** User edits the note on their own waiting ticket. */
function tickets_update(int $id): void
{
    $user = require_role('user');
    $t = visible_ticket($id, $user);
    if ($t['status'] !== 'waiting') fail(409, 'Only waiting tickets can be edited.');
    $note = str_field(request_body(), 'note');
    if (mb_strlen($note) > 200) fail(422, 'Please correct the highlighted fields.', ['note' => 'Note must be at most 200 characters.']);
    db()->prepare('UPDATE queue_tickets SET note = ?, updated_at = ? WHERE id = ?')->execute([$note === '' ? null : $note, now(), $id]);
    ok(format_ticket(find_ticket($id)), 'Ticket updated.');
}

/** User cancels (soft delete) their own ticket while it is still waiting or called. */
function tickets_cancel(int $id): void
{
    $user = require_auth();
    $t = visible_ticket($id, $user);
    if ($user['role'] === 'operator') fail(403, 'Operators should use the status endpoint.');
    if (!in_array($t['status'], ['waiting', 'called'], true)) {
        fail(409, "A ticket that is '{$t['status']}' can no longer be cancelled.");
    }
    db()->prepare("UPDATE queue_tickets SET status = 'cancelled', cancelled_at = ?, updated_at = ? WHERE id = ?")
        ->execute([now(), now(), $id]);
    ok(format_ticket(find_ticket($id)), 'Ticket cancelled.');
}

/** Operator changes a ticket's status, following STATUS_TRANSITIONS. */
function tickets_set_status(int $id): void
{
    $op = require_role('operator');
    $t = find_ticket($id);
    $new = str_field(request_body(), 'status');
    $allowed = STATUS_TRANSITIONS[$t['status']] ?? [];

    if (!in_array($new, ['waiting', 'called', 'serving', 'completed', 'cancelled', 'no_show'], true)) {
        fail(422, 'Please correct the highlighted fields.', ['status' => 'Unknown status.']);
    }
    if (!in_array($new, $allowed, true)) {
        fail(409, "Cannot change a ticket from '{$t['status']}' to '$new'.");
    }
    if (in_array($new, ['called', 'serving'], true)) {
        assert_counter_free((int)$t['counter_id'], $t['ticket_date'], $id);
    }

    $sets = ['status = ?', 'updated_at = ?', 'served_by = ?'];
    $params = [$new, now(), $op['id']];
    if ($new === 'called')    { $sets[] = 'called_at = ?';    $params[] = now(); }
    if ($new === 'completed' || $new === 'no_show') { $sets[] = 'completed_at = ?'; $params[] = now(); }
    if ($new === 'cancelled') { $sets[] = 'cancelled_at = ?'; $params[] = now(); }
    if ($new === 'waiting')   { $sets[] = 'called_at = NULL'; }
    $params[] = $id;
    db()->prepare('UPDATE queue_tickets SET ' . implode(', ', $sets) . ' WHERE id = ?')->execute($params);
    ok(format_ticket(find_ticket($id)), "Ticket {$t['ticket_code']} is now $new.");
}

/** A counter serves one person at a time. */
function assert_counter_free(int $counterId, string $date, int $exceptTicketId = 0): void
{
    $busy = db()->prepare("SELECT ticket_code FROM queue_tickets
                           WHERE counter_id = ? AND ticket_date = ? AND status IN ('called','serving') AND id <> ?");
    $busy->execute([$counterId, $date, $exceptTicketId]);
    if ($code = $busy->fetchColumn()) {
        fail(409, "Finish ticket $code before calling another at this counter.");
    }
}

/** Operator calls the next waiting ticket (lowest number today) at a counter. */
function counters_call_next(int $counterId): void
{
    $op = require_role('operator');
    $counter = find_counter($counterId);
    if (!$counter['is_active']) fail(404, 'Service counter not found.');

    $pdo = db();
    $pdo->exec('BEGIN IMMEDIATE');
    try {
        assert_counter_free($counterId, today());
        $next = $pdo->prepare("SELECT id FROM queue_tickets WHERE counter_id = ? AND ticket_date = ? AND status = 'waiting'
                               ORDER BY queue_number LIMIT 1");
        $next->execute([$counterId, today()]);
        $id = $next->fetchColumn();
        if (!$id) fail(404, 'No one is waiting at this counter.');
        $pdo->prepare("UPDATE queue_tickets SET status = 'called', called_at = ?, served_by = ?, updated_at = ? WHERE id = ?")
            ->execute([now(), $op['id'], now(), $id]);
        $pdo->exec('COMMIT');
    } catch (Throwable $e) {
        $pdo->exec('ROLLBACK');
        throw $e;
    }
    $t = find_ticket((int)$id);
    ok(format_ticket($t), "Now calling {$t['ticket_code']}.");
}
