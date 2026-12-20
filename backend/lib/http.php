<?php
// JSON request/response helpers.

class ApiException extends Exception
{
    public int $status;
    public array $errors;

    public function __construct(int $status, string $message, array $errors = [])
    {
        parent::__construct($message);
        $this->status = $status;
        $this->errors = $errors;
    }
}

function send_json(int $status, array $payload): void
{
    http_response_code($status);
    header('Content-Type: application/json; charset=utf-8');
    echo json_encode($payload, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

function ok($data = null, string $message = 'OK', int $status = 200): void
{
    send_json($status, ['success' => true, 'message' => $message, 'data' => $data]);
}

function fail(int $status, string $message, array $errors = []): void
{
    throw new ApiException($status, $message, $errors);
}

/** Reads the JSON body (or form data as a fallback). */
function request_body(): array
{
    static $body = null;
    if ($body !== null) {
        return $body;
    }
    $raw = file_get_contents('php://input');
    if ($raw === false || trim($raw) === '') {
        $body = $_POST ?: [];
        return $body;
    }
    $decoded = json_decode($raw, true);
    if (!is_array($decoded)) {
        fail(400, 'Request body must be valid JSON.');
    }
    $body = $decoded;
    return $body;
}

function str_field(array $body, string $key): string
{
    $v = $body[$key] ?? '';
    return is_scalar($v) ? trim((string)$v) : '';
}

function int_field(array $body, string $key, ?int $default = null): ?int
{
    if (!array_key_exists($key, $body) || $body[$key] === '' || $body[$key] === null) {
        return $default;
    }
    $v = filter_var($body[$key], FILTER_VALIDATE_INT);
    return $v === false ? PHP_INT_MIN : $v; // PHP_INT_MIN = "present but invalid"
}

function bool_field(array $body, string $key, ?bool $default = null): ?bool
{
    if (!array_key_exists($key, $body)) {
        return $default;
    }
    $v = filter_var($body[$key], FILTER_VALIDATE_BOOLEAN, FILTER_NULL_ON_FAILURE);
    return $v;
}

function now(): string
{
    return date('Y-m-d H:i:s');
}

function today(): string
{
    return date('Y-m-d');
}
