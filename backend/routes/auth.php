<?php

function auth_login(): void
{
    $b = request_body();
    $email = strtolower(str_field($b, 'email'));
    $password = (string)($b['password'] ?? '');

    $errors = [];
    if ($email === '' || !filter_var($email, FILTER_VALIDATE_EMAIL)) $errors['email'] = 'Enter a valid email address.';
    if ($password === '') $errors['password'] = 'Password is required.';
    if ($errors) fail(422, 'Please correct the highlighted fields.', $errors);

    $stmt = db()->prepare('SELECT * FROM users WHERE email = ?');
    $stmt->execute([$email]);
    $user = $stmt->fetch();
    if (!$user || !password_verify($password, $user['password_hash'])) {
        fail(401, 'Incorrect email or password.');
    }

    // Housekeeping: drop this user's expired tokens.
    db()->prepare('DELETE FROM auth_tokens WHERE user_id = ? AND expires_at <= ?')->execute([$user['id'], now()]);

    ok(['token' => issue_token((int)$user['id']), 'user' => public_user($user)], 'Login successful.');
}

function auth_register(): void
{
    $b = request_body();
    $name = str_field($b, 'full_name');
    $email = strtolower(str_field($b, 'email'));
    $password = (string)($b['password'] ?? '');

    $errors = [];
    if (mb_strlen($name) < 2 || mb_strlen($name) > 100) $errors['full_name'] = 'Name must be 2-100 characters.';
    if (!filter_var($email, FILTER_VALIDATE_EMAIL)) $errors['email'] = 'Enter a valid email address.';
    if (strlen($password) < 6) $errors['password'] = 'Password must be at least 6 characters.';
    if ($errors) fail(422, 'Please correct the highlighted fields.', $errors);

    $exists = db()->prepare('SELECT 1 FROM users WHERE email = ?');
    $exists->execute([$email]);
    if ($exists->fetchColumn()) fail(409, 'An account with this email already exists.', ['email' => 'Email already registered.']);

    // Public registration can only ever create regular users; any "role" sent by the client is ignored.
    $stmt = db()->prepare("INSERT INTO users (full_name, email, password_hash, role, created_at) VALUES (?, ?, ?, 'user', ?)");
    $stmt->execute([$name, $email, password_hash($password, PASSWORD_DEFAULT), now()]);
    $id = (int)db()->lastInsertId();

    ok([
        'token' => issue_token($id),
        'user'  => ['id' => $id, 'full_name' => $name, 'email' => $email, 'role' => 'user'],
    ], 'Account created.', 201);
}

function auth_me(): void
{
    ok(public_user(require_auth()));
}

function auth_logout(): void
{
    require_auth();
    db()->prepare('DELETE FROM auth_tokens WHERE token_hash = ?')->execute([hash('sha256', bearer_token())]);
    ok(null, 'Logged out.');
}
