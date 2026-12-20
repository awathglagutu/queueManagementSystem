<?php
// Digital Queue Management API - single entry point.
// Routes can be passed as PATH_INFO (index.php/tickets/5) or as ?route=tickets/5
// so the API works on hosts without URL rewriting.

declare(strict_types=1);

$GLOBALS['APP_CONFIG'] = require __DIR__ . '/config.php';
require __DIR__ . '/lib/http.php';
require __DIR__ . '/lib/db.php';
require __DIR__ . '/lib/auth.php';
require __DIR__ . '/routes/auth.php';
require __DIR__ . '/routes/counters.php';
require __DIR__ . '/routes/tickets.php';

header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Headers: Content-Type, Authorization, X-Auth-Token, X-HTTP-Method-Override');
header('Access-Control-Allow-Methods: GET, POST, PUT, PATCH, DELETE, OPTIONS');
header('X-Content-Type-Options: nosniff');

$method = strtoupper($_SERVER['REQUEST_METHOD'] ?? 'GET');
if ($method === 'POST' && !empty($_SERVER['HTTP_X_HTTP_METHOD_OVERRIDE'])) {
    // For hosts that block PUT/PATCH/DELETE.
    $method = strtoupper($_SERVER['HTTP_X_HTTP_METHOD_OVERRIDE']);
}
if ($method === 'OPTIONS') {
    http_response_code(204);
    exit;
}

$route = $_GET['route'] ?? ($_SERVER['PATH_INFO'] ?? '');
$route = trim((string)$route, '/');
$seg = $route === '' ? [] : explode('/', $route);

// [method, pattern, handler]. {id} matches a positive integer.
$routes = [
    ['GET',    '',                        fn() => ok(['name' => 'Digital Queue Management API', 'version' => '1.0', 'time' => now()])],
    ['POST',   'auth/login',              'auth_login'],
    ['POST',   'auth/register',           'auth_register'],
    ['GET',    'auth/me',                 'auth_me'],
    ['POST',   'auth/logout',             'auth_logout'],

    ['GET',    'counters',                'counters_list'],
    ['POST',   'counters',                'counters_create'],
    ['GET',    'counters/{id}',           'counters_show'],
    ['PUT',    'counters/{id}',           'counters_update'],
    ['DELETE', 'counters/{id}',           'counters_delete'],
    ['POST',   'counters/{id}/call-next', 'counters_call_next'],

    ['GET',    'tickets',                 'tickets_list'],
    ['POST',   'tickets',                 'tickets_create'],
    ['GET',    'tickets/{id}',            'tickets_show'],
    ['PUT',    'tickets/{id}',            'tickets_update'],
    ['PUT',    'tickets/{id}/cancel',     'tickets_cancel'],
    ['PUT',    'tickets/{id}/status',     'tickets_set_status'],
];

try {
    $pathMatched = false;
    foreach ($routes as [$m, $pattern, $handler]) {
        $parts = $pattern === '' ? [] : explode('/', $pattern);
        if (count($parts) !== count($seg)) continue;
        $args = [];
        $match = true;
        foreach ($parts as $i => $p) {
            if ($p === '{id}') {
                if (!ctype_digit($seg[$i]) || (int)$seg[$i] < 1) { $match = false; break; }
                $args[] = (int)$seg[$i];
            } elseif ($p !== $seg[$i]) {
                $match = false;
                break;
            }
        }
        if (!$match) continue;
        $pathMatched = true;
        if ($m !== $method) continue;
        $handler(...$args);
        exit;
    }
    if ($pathMatched) fail(405, "Method $method is not allowed for this endpoint.");
    fail(404, 'Endpoint not found.');
} catch (ApiException $e) {
    $payload = ['success' => false, 'message' => $e->getMessage()];
    if ($e->errors) $payload['errors'] = $e->errors;
    send_json($e->status, $payload);
} catch (PDOException $e) {
    error_log('[queue-api] ' . $e->getMessage());
    $isConstraint = str_contains($e->getMessage(), 'constraint');
    send_json($isConstraint ? 409 : 500, [
        'success' => false,
        'message' => $isConstraint ? 'The request conflicts with existing data.' : 'A database error occurred. Please try again.',
    ] + ($GLOBALS['APP_CONFIG']['debug'] ? ['debug' => $e->getMessage()] : []));
} catch (Throwable $e) {
    error_log('[queue-api] ' . $e->getMessage());
    send_json(500, ['success' => false, 'message' => 'Unexpected server error.']
        + ($GLOBALS['APP_CONFIG']['debug'] ? ['debug' => $e->getMessage()] : []));
}
