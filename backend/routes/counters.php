<?php

const COUNTER_SELECT = "
    SELECT c.*,
        (SELECT COUNT(*) FROM queue_tickets t WHERE t.counter_id = c.id AND t.ticket_date = :today AND t.status = 'waiting') AS waiting_count,
        (SELECT t.ticket_code FROM queue_tickets t WHERE t.counter_id = c.id AND t.ticket_date = :today AND t.status IN ('called','serving')
            ORDER BY t.queue_number DESC LIMIT 1) AS now_serving,
        (SELECT COALESCE(MAX(t.queue_number), 0) FROM queue_tickets t WHERE t.counter_id = c.id AND t.ticket_date = :today) AS last_number
    FROM service_counters c";

function format_counter(array $c): array
{
    return [
        'id'                  => (int)$c['id'],
        'code'                => $c['code'],
        'name'                => $c['name'],
        'description'         => $c['description'],
        'avg_service_minutes' => (int)$c['avg_service_minutes'],
        'is_open'             => (bool)$c['is_open'],
        'is_active'           => (bool)$c['is_active'],
        'waiting_count'       => (int)($c['waiting_count'] ?? 0),
        'now_serving'         => $c['now_serving'] ?? null,
        'last_number'         => (int)($c['last_number'] ?? 0),
        'estimated_wait_min'  => (int)($c['waiting_count'] ?? 0) * (int)$c['avg_service_minutes'],
        'updated_at'          => $c['updated_at'],
    ];
}

function find_counter(int $id): array
{
    $stmt = db()->prepare(COUNTER_SELECT . ' WHERE c.id = :id');
    $stmt->execute([':today' => today(), ':id' => $id]);
    $c = $stmt->fetch();
    if (!$c) fail(404, 'Service counter not found.');
    return $c;
}

function counters_list(): void
{
    $user = require_auth();
    // Regular users only see active counters; operators may include deactivated ones.
    $includeInactive = $user['role'] === 'operator' && ($_GET['include_inactive'] ?? '') === '1';
    $sql = COUNTER_SELECT . ($includeInactive ? '' : ' WHERE c.is_active = 1') . ' ORDER BY c.code';
    $stmt = db()->prepare($sql);
    $stmt->execute([':today' => today()]);
    ok(array_map('format_counter', $stmt->fetchAll()));
}

function counters_show(int $id): void
{
    $user = require_auth();
    $c = find_counter($id);
    if (!$c['is_active'] && $user['role'] !== 'operator') fail(404, 'Service counter not found.');
    ok(format_counter($c));
}

/** Validates counter input. $partial = true for updates (only provided fields are checked). */
function validate_counter(array $b, bool $partial): array
{
    $errors = [];
    $data = [];

    if (!$partial || array_key_exists('code', $b)) {
        $code = strtoupper(str_field($b, 'code'));
        if (!preg_match('/^[A-Z0-9]{1,5}$/', $code)) $errors['code'] = 'Code must be 1-5 letters/digits.';
        $data['code'] = $code;
    }
    if (!$partial || array_key_exists('name', $b)) {
        $name = str_field($b, 'name');
        if (mb_strlen($name) < 2 || mb_strlen($name) > 100) $errors['name'] = 'Name must be 2-100 characters.';
        $data['name'] = $name;
    }
    if (array_key_exists('description', $b)) {
        $desc = str_field($b, 'description');
        if (mb_strlen($desc) > 255) $errors['description'] = 'Description must be at most 255 characters.';
        $data['description'] = $desc === '' ? null : $desc;
    }
    if (!$partial || array_key_exists('avg_service_minutes', $b)) {
        $min = int_field($b, 'avg_service_minutes', 5);
        if ($min === PHP_INT_MIN || $min < 1 || $min > 120) $errors['avg_service_minutes'] = 'Average service time must be 1-120 minutes.';
        $data['avg_service_minutes'] = $min;
    }
    foreach (['is_open', 'is_active'] as $flag) {
        if (array_key_exists($flag, $b)) {
            $v = bool_field($b, $flag);
            if ($v === null) $errors[$flag] = "$flag must be true or false.";
            $data[$flag] = $v ? 1 : 0;
        }
    }
    if ($errors) fail(422, 'Please correct the highlighted fields.', $errors);
    return $data;
}

function assert_code_unique(string $code, int $exceptId = 0): void
{
    $stmt = db()->prepare('SELECT 1 FROM service_counters WHERE code = ? AND id <> ?');
    $stmt->execute([$code, $exceptId]);
    if ($stmt->fetchColumn()) fail(409, "Counter code '$code' is already used.", ['code' => 'Code already used.']);
}

function counters_create(): void
{
    require_role('operator');
    $d = validate_counter(request_body(), false);
    assert_code_unique($d['code']);
    $stmt = db()->prepare('INSERT INTO service_counters (code, name, description, avg_service_minutes, is_open, is_active, created_at, updated_at)
                           VALUES (?, ?, ?, ?, ?, 1, ?, ?)');
    $stmt->execute([$d['code'], $d['name'], $d['description'] ?? null, $d['avg_service_minutes'], $d['is_open'] ?? 1, now(), now()]);
    ok(format_counter(find_counter((int)db()->lastInsertId())), 'Counter created.', 201);
}

function counters_update(int $id): void
{
    require_role('operator');
    find_counter($id);
    $d = validate_counter(request_body(), true);
    if (!$d) fail(422, 'Nothing to update.');
    if (isset($d['code'])) assert_code_unique($d['code'], $id);

    $sets = [];
    $params = [];
    foreach ($d as $col => $val) {           // column names come from the whitelist in validate_counter()
        $sets[] = "$col = ?";
        $params[] = $val;
    }
    $sets[] = 'updated_at = ?';
    $params[] = now();
    $params[] = $id;
    db()->prepare('UPDATE service_counters SET ' . implode(', ', $sets) . ' WHERE id = ?')->execute($params);
    ok(format_counter(find_counter($id)), 'Counter updated.');
}

/** Soft delete: deactivates the counter so ticket history stays intact. */
function counters_delete(int $id): void
{
    require_role('operator');
    $c = find_counter($id);
    $active = db()->prepare("SELECT COUNT(*) FROM queue_tickets WHERE counter_id = ? AND ticket_date = ? AND status IN ('waiting','called','serving')");
    $active->execute([$id, today()]);
    if ((int)$active->fetchColumn() > 0) {
        fail(409, 'This counter still has people in today\'s queue. Serve or cancel them first.');
    }
    db()->prepare('UPDATE service_counters SET is_active = 0, is_open = 0, updated_at = ? WHERE id = ?')->execute([now(), $id]);
    ok(['id' => (int)$c['id']], 'Counter deactivated.');
}
