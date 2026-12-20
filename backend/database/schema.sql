-- Digital Queue Management - SQLite schema
-- Foreign keys are enabled on every connection in lib/db.php (PRAGMA foreign_keys = ON).

CREATE TABLE IF NOT EXISTS users (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    full_name     TEXT    NOT NULL CHECK (length(trim(full_name)) BETWEEN 2 AND 100),
    email         TEXT    NOT NULL UNIQUE COLLATE NOCASE CHECK (email LIKE '%_@_%._%'),
    password_hash TEXT    NOT NULL,
    role          TEXT    NOT NULL DEFAULT 'user' CHECK (role IN ('user', 'operator')),
    created_at    TEXT    NOT NULL
);

CREATE TABLE IF NOT EXISTS auth_tokens (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id     INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    token_hash  TEXT    NOT NULL UNIQUE,
    expires_at  TEXT    NOT NULL,
    created_at  TEXT    NOT NULL
);

CREATE TABLE IF NOT EXISTS service_counters (
    id                  INTEGER PRIMARY KEY AUTOINCREMENT,
    code                TEXT    NOT NULL UNIQUE COLLATE NOCASE CHECK (length(code) BETWEEN 1 AND 5),
    name                TEXT    NOT NULL CHECK (length(trim(name)) BETWEEN 2 AND 100),
    description         TEXT,
    avg_service_minutes INTEGER NOT NULL DEFAULT 5 CHECK (avg_service_minutes BETWEEN 1 AND 120),
    is_open             INTEGER NOT NULL DEFAULT 1 CHECK (is_open IN (0, 1)),
    is_active           INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
    created_at          TEXT    NOT NULL,
    updated_at          TEXT    NOT NULL
);

CREATE TABLE IF NOT EXISTS queue_tickets (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id       INTEGER NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    counter_id    INTEGER NOT NULL REFERENCES service_counters(id) ON DELETE RESTRICT,
    ticket_date   TEXT    NOT NULL CHECK (ticket_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
    queue_number  INTEGER NOT NULL CHECK (queue_number > 0),
    ticket_code   TEXT    NOT NULL,
    status        TEXT    NOT NULL DEFAULT 'waiting'
                  CHECK (status IN ('waiting', 'called', 'serving', 'completed', 'cancelled', 'no_show')),
    note          TEXT    CHECK (note IS NULL OR length(note) <= 200),
    served_by     INTEGER REFERENCES users(id) ON DELETE SET NULL,
    created_at    TEXT    NOT NULL,
    called_at     TEXT,
    completed_at  TEXT,
    cancelled_at  TEXT,
    updated_at    TEXT    NOT NULL,
    -- Business rule backed by the database: one number per counter per day, never repeated.
    UNIQUE (counter_id, ticket_date, queue_number)
);

CREATE INDEX IF NOT EXISTS idx_tickets_user        ON queue_tickets(user_id, ticket_date);
CREATE INDEX IF NOT EXISTS idx_tickets_counter_day ON queue_tickets(counter_id, ticket_date, status);
CREATE INDEX IF NOT EXISTS idx_tokens_user         ON auth_tokens(user_id);
