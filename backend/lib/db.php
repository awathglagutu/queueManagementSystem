<?php
// PDO SQLite connection. Creates and seeds the database on first use.

function db(): PDO
{
    static $pdo = null;
    if ($pdo !== null) {
        return $pdo;
    }
    $config = $GLOBALS['APP_CONFIG'];
    $path = $config['db_path'];
    $isNew = !is_file($path);

    $dir = dirname($path);
    if (!is_dir($dir) && !mkdir($dir, 0770, true)) {
        throw new RuntimeException('Database folder is not writable.');
    }

    $pdo = new PDO('sqlite:' . $path, null, null, [
        PDO::ATTR_ERRMODE            => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        PDO::ATTR_EMULATE_PREPARES   => false,
    ]);
    $pdo->exec('PRAGMA foreign_keys = ON');
    $pdo->exec('PRAGMA busy_timeout = 5000');
    $pdo->exec('PRAGMA journal_mode = WAL');

    if ($isNew) {
        $pdo->exec(file_get_contents(__DIR__ . '/../database/schema.sql'));
        require_once __DIR__ . '/../database/seed.php';
        seed_database($pdo);
    }
    return $pdo;
}
