<?php
// Token authentication and role checks (enforced on the server, not just hidden in Flutter).

function bearer_token(): ?string
{
    $header = $_SERVER['HTTP_AUTHORIZATION']
        ?? $_SERVER['REDIRECT_HTTP_AUTHORIZATION']
        ?? (function_exists('getallheaders') ? (array_change_key_case(getallheaders())['authorization'] ?? '') : '');
    if ($header && preg_match('/^Bearer\s+([A-Za-z0-9]+)$/i', trim($header), $m)) {
        return $m[1];
    }
    // Some shared hosts strip the Authorization header; accept a custom header as a fallback.
    $alt = $_SERVER['HTTP_X_AUTH_TOKEN'] ?? '';
    return preg_match('/^[A-Za-z0-9]+$/', $alt) ? $alt : null;
}

function issue_token(int $userId): string
{
    $token = bin2hex(random_bytes(32));
    $ttl = (int)$GLOBALS['APP_CONFIG']['token_ttl_days'];
    $stmt = db()->prepare('INSERT INTO auth_tokens (user_id, token_hash, expires_at, created_at) VALUES (?, ?, ?, ?)');
    $stmt->execute([$userId, hash('sha256', $token), date('Y-m-d H:i:s', strtotime("+$ttl days")), now()]);
    return $token; // only the hash is stored
}

function current_user(): ?array
{
    static $user = false;
    if ($user !== false) {
        return $user;
    }
    $token = bearer_token();
    if (!$token) {
        return $user = null;
    }
    $stmt = db()->prepare('SELECT u.id, u.full_name, u.email, u.role
                           FROM auth_tokens t JOIN users u ON u.id = t.user_id
                           WHERE t.token_hash = ? AND t.expires_at > ?');
    $stmt->execute([hash('sha256', $token), now()]);
    $row = $stmt->fetch();
    return $user = ($row ?: null);
}

function require_auth(): array
{
    $user = current_user();
    if (!$user) {
        fail(401, 'Please log in to continue.');
    }
    $user['id'] = (int)$user['id'];
    return $user;
}

function require_role(string $role): array
{
    $user = require_auth();
    if ($user['role'] !== $role) {
        fail(403, 'You do not have permission to perform this action.');
    }
    return $user;
}

function public_user(array $u): array
{
    return [
        'id'        => (int)$u['id'],
        'full_name' => $u['full_name'],
        'email'     => $u['email'],
        'role'      => $u['role'],
    ];
}
