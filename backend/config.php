<?php
// Application configuration. Copy values into config.local.php to override them on your host
// (config.local.php is optional and should not be committed publicly).

date_default_timezone_set('Asia/Kuala_Lumpur');

$config = [
    // Absolute path to the SQLite file. Best practice: a folder OUTSIDE the public web directory,
    // e.g. '/home/student/private/queue.sqlite'. The default folder is protected by .htaccess.
    'db_path'         => __DIR__ . '/data/queue.sqlite',
    'token_ttl_days'  => 7,
    'debug'           => false, // never true on a demo/public host
];

if (is_file(__DIR__ . '/config.local.php')) {
    $local = require __DIR__ . '/config.local.php';
    if (is_array($local)) {
        $config = array_merge($config, $local);
    }
}

return $config;
