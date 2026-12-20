<?php
// Demo data (no real personal data). Runs automatically when the database file is first created.
// Can also be run manually from the command line:  php database/seed.php --reset

function seed_database(PDO $pdo): void
{
    $now = date('Y-m-d H:i:s');
    $today = date('Y-m-d');
    $yesterday = date('Y-m-d', strtotime('-1 day'));

    $pdo->beginTransaction();

    $users = $pdo->prepare('INSERT INTO users (full_name, email, password_hash, role, created_at) VALUES (?, ?, ?, ?, ?)');
    $users->execute(['Demo Operator', 'operator@queue.test', password_hash('operator123', PASSWORD_DEFAULT), 'operator', $now]);
    $users->execute(['Ali Demo',      'user@queue.test',     password_hash('user123', PASSWORD_DEFAULT),     'user',     $now]);
    $users->execute(['Siti Demo',     'siti@queue.test',     password_hash('user123', PASSWORD_DEFAULT),     'user',     $now]);
    $users->execute(['Kumar Demo',    'kumar@queue.test',    password_hash('user123', PASSWORD_DEFAULT),     'user',     $now]);

    $c = $pdo->prepare('INSERT INTO service_counters (code, name, description, avg_service_minutes, is_open, is_active, created_at, updated_at) VALUES (?, ?, ?, ?, ?, 1, ?, ?)');
    $c->execute(['A', 'Customer Service',   'General enquiries and account help', 5,  1, $now, $now]);
    $c->execute(['B', 'Payments',           'Bill payment and receipts',          3,  1, $now, $now]);
    $c->execute(['C', 'Document Collection','Collect approved documents',         8,  1, $now, $now]);
    $c->execute(['D', 'Technical Support',  'Device and service troubleshooting', 10, 0, $now, $now]);

    $t = $pdo->prepare('INSERT INTO queue_tickets
        (user_id, counter_id, ticket_date, queue_number, ticket_code, status, note, served_by, created_at, called_at, completed_at, cancelled_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)');

    // Yesterday's history
    $t->execute([2, 1, $yesterday, 1, 'A-001', 'completed', 'Update phone number', 1, "$yesterday 09:05:00", "$yesterday 09:10:00", "$yesterday 09:16:00", null, "$yesterday 09:16:00"]);
    $t->execute([3, 1, $yesterday, 2, 'A-002', 'no_show',   null,                  1, "$yesterday 09:07:00", "$yesterday 09:17:00", null, null, "$yesterday 09:20:00"]);
    $t->execute([2, 2, $yesterday, 1, 'B-001', 'cancelled', null,                  null, "$yesterday 10:00:00", null, null, "$yesterday 10:05:00", "$yesterday 10:05:00"]);

    // Today's queue (counter A: 1 completed, 1 serving, 2 waiting; counter B: 1 waiting)
    $t->execute([3, 1, $today, 1, 'A-001', 'completed', null,                 1, "$today 08:30:00", "$today 08:35:00", "$today 08:41:00", null, "$today 08:41:00"]);
    $t->execute([4, 1, $today, 2, 'A-002', 'serving',   'Address change',     1, "$today 08:40:00", "$today 08:42:00", null, null, "$today 08:43:00"]);
    $t->execute([3, 1, $today, 3, 'A-003', 'waiting',   null,                 null, "$today 08:50:00", null, null, null, "$today 08:50:00"]);
    $t->execute([4, 2, $today, 1, 'B-001', 'waiting',   'Pay water bill',     null, "$today 08:55:00", null, null, null, "$today 08:55:00"]);

    $pdo->commit();
}

if (PHP_SAPI === 'cli' && realpath($argv[0] ?? '') === __FILE__) {
    $GLOBALS['APP_CONFIG'] = require __DIR__ . '/../config.php';
    $path = $GLOBALS['APP_CONFIG']['db_path'];
    if (in_array('--reset', $argv, true)) {
        foreach ([$path, "$path-wal", "$path-shm"] as $f) {
            if (is_file($f)) unlink($f);
        }
    }
    require_once __DIR__ . '/../lib/db.php';
    db(); // creates + seeds if missing
    echo "Database ready at $path\n";
}
