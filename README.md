# Q-Line: Digital Queue Management (Option 8)

A Flutter Android app with a PHP + SQLite API. Users take a queue ticket for a service counter. Operators call customers, serve them and mark the service complete.

```
digitalQueueManagementProject/
├── backend/            PHP API (deploy this folder to your PHP host)
│   ├── index.php       single entry point / router
│   ├── config.php      DB path, timezone, token lifetime
│   ├── lib/            db.php (PDO SQLite), auth.php (tokens/roles), http.php (JSON helpers)
│   ├── routes/         auth.php, counters.php, tickets.php
│   ├── database/       schema.sql + seed.php (reproducible creation and demo data)
│   ├── data/           SQLite file is created here (blocked by .htaccess)
│   └── tests/api_test.sh   46 automated API checks, including failure cases
└── flutter_app/        Flutter Android client
```

## 1. Problem and roles

People waiting for a service (bank, clinic, campus office) don't want to stand in line. With Q-Line they take a numbered ticket on their phone and see how many people are ahead of them and the estimated wait. Staff run the queue from the same app.

| Role | Can do |
|---|---|
| **User** (regular) | Register or log in, view counters (open/closed, waiting count, now serving, estimated wait), take a ticket, view own active tickets and history, edit the note on a waiting ticket, cancel own ticket |
| **Operator** (administrator) | Everything in the live queue: call next, start serving, complete, no-show, send back to queue, cancel. Create, edit, open/close and deactivate counters. View all tickets with filters |

**Test accounts** (created by the seed script):

| Role | Email | Password |
|---|---|---|
| User | `user@queue.test` | `user123` |
| Operator | `operator@queue.test` | `operator123` |
| Extra users | `siti@queue.test`, `kumar@queue.test` | `user123` |

Operator accounts cannot be created through the API. Public registration always creates a `user`, and the server ignores any `role` field the client sends.

## 2. Business rule: sequential queue numbers per counter per day

Implemented in `backend/routes/tickets.php` → `tickets_create()`:

1. Each counter's numbering starts at 1 every day and goes up by 1 (`A-001`, `A-002`, …). Cancelled numbers are **never reused**.
2. The number is allocated inside a `BEGIN IMMEDIATE` transaction, so two people taking a ticket at the same moment can't get the same number. The `UNIQUE(counter_id, ticket_date, queue_number)` constraint guarantees this at the database level too.
3. Tickets are refused when the counter is **closed** or inactive, or when the user **already has an active ticket** (waiting/called/serving) at that counter today.

Supporting rules: operators can only change a status along allowed transitions (for example `waiting → completed` is rejected). Each counter serves one ticket at a time. "Call next" always picks the lowest waiting number.

**Demo, accepted vs rejected:**
- Accepted: log in as `user@queue.test` → Counters → A Customer Service → *Get queue number* → you get `A-004` (the seed already used A-001 to A-003).
- Rejected: tap Counter A again → *"You already have an active ticket (A-004) for this counter today."* (HTTP 409)
- Rejected: Counter D (closed) → *"Counter D (Technical Support) is closed and not issuing tickets."* (HTTP 409)

## 3. Database (SQLite)

```mermaid
erDiagram
    users ||--o{ queue_tickets : "takes (user_id)"
    users ||--o{ queue_tickets : "serves (served_by)"
    users ||--o{ auth_tokens : has
    service_counters ||--o{ queue_tickets : issues

    users {
        INTEGER id PK
        TEXT full_name
        TEXT email UK
        TEXT password_hash
        TEXT role "user | operator"
        TEXT created_at
    }
    service_counters {
        INTEGER id PK
        TEXT code UK "A, B, C..."
        TEXT name
        TEXT description
        INTEGER avg_service_minutes "1-120"
        INTEGER is_open "0/1"
        INTEGER is_active "0/1 soft delete"
        TEXT created_at
        TEXT updated_at
    }
    queue_tickets {
        INTEGER id PK
        INTEGER user_id FK
        INTEGER counter_id FK
        TEXT ticket_date "YYYY-MM-DD"
        INTEGER queue_number "UNIQUE per counter+date"
        TEXT ticket_code "A-004"
        TEXT status "waiting|called|serving|completed|cancelled|no_show"
        TEXT note
        INTEGER served_by FK
        TEXT created_at
        TEXT called_at
        TEXT completed_at
        TEXT cancelled_at
        TEXT updated_at
    }
    auth_tokens {
        INTEGER id PK
        INTEGER user_id FK
        TEXT token_hash UK "SHA-256, raw token never stored"
        TEXT expires_at
        TEXT created_at
    }
```

- `PRAGMA foreign_keys = ON` runs on **every** connection (`lib/db.php`). CHECK constraints validate roles, statuses, the date format and value ranges.
- Passwords use `password_hash()` (bcrypt). Tokens are random 256-bit values, and only their SHA-256 hash is stored.
- The DB file is created and seeded automatically on the first request. To reset it: `php database/seed.php --reset`.
- Demo data uses dates relative to today, so "today's queue" always has entries when you demo.

## 4. API endpoints

Base URL: `http://<host>/<folder>/index.php`. Routes go in `?route=` (works everywhere), or as a path (`index.php/tickets/5`) when PATH_INFO is supported. Authenticated requests send `Authorization: Bearer <token>` (or `X-Auth-Token: <token>` if the host strips Authorization).

| # | Method | Route | Role | Purpose |
|---|---|---|---|---|
| 1 | POST | `auth/login` | public | Log in → `{token, user}` |
| 2 | POST | `auth/register` | public | Create a regular user account |
| 3 | GET | `auth/me` | any | Current user |
| 4 | POST | `auth/logout` | any | Revoke token |
| 5 | GET | `counters` | any | List counters with live stats (`include_inactive=1` for operators) |
| 6 | GET | `counters/{id}` | any | One counter |
| 7 | POST | `counters` | operator | Create counter |
| 8 | PUT | `counters/{id}` | operator | Update counter (name, open/closed, active…) |
| 9 | DELETE | `counters/{id}` | operator | Soft-delete (deactivate). Refused if today's queue is not empty |
| 10 | POST | `counters/{id}/call-next` | operator | Call the lowest waiting number |
| 11 | GET | `tickets` | any | User: own tickets. Operator: all. Filters `counter_id`, `date` (`today`/YYYY-MM-DD), `status` (`active`, `completed`, …) |
| 12 | POST | `tickets` | user | **Take a ticket (business rule)** |
| 13 | GET | `tickets/{id}` | owner/operator | Ticket detail with people ahead and estimated wait |
| 14 | PUT | `tickets/{id}` | owner | Edit note (waiting tickets only) |
| 15 | PUT | `tickets/{id}/cancel` | owner | Cancel (soft delete) |
| 16 | PUT | `tickets/{id}/status` | operator | Change status following allowed transitions |

**Response format:** `{"success": true, "message": "...", "data": ...}` or `{"success": false, "message": "...", "errors": {"field": "..."}}`.
**Status codes used:** 200, 201, 400 (bad JSON), 401 (not logged in / bad login), 403 (wrong role), 404, 405, 409 (business rule / conflict), 422 (validation), 500.

All SQL uses PDO prepared statements. Role checks run in PHP (`require_role()`), so for example a user calling `PUT tickets/1/status` gets **403** even without the app.

## 5. Running the backend

### Local (for development with the emulator)
```bash
cd backend
php -S 0.0.0.0:8000          # needs PHP 8.0+ with pdo_sqlite
```
The emulator reaches it at `http://10.0.2.2:8000/index.php` (the app's default). A real phone on the same Wi-Fi uses `http://<your-PC-IP>:8000/index.php`. Add that IP to `network_security_config.xml`.

### StudentWebHost (http://10.19.1.21:5173/) or your own host
1. Upload the **contents of `backend/`** (keep the folders) to your site folder, e.g. `queue/`.
2. Make sure `data/` is writable by PHP. The DB file is created on the first request.
3. Open `http://<host>/queue/index.php`: you should see `{"success":true,...,"name":"Digital Queue Management API"}`.
4. Check that `http://<host>/queue/data/queue.sqlite` is **blocked** (403/404). If the host doesn't support `.htaccess` (e.g. nginx), set `db_path` in `config.local.php` to a folder outside the public web root:
   ```php
   <?php return ['db_path' => '/home/youruser/private/queue.sqlite'];
   ```
5. Optional: run the test script against it (resets nothing, but expects fresh seed data):
   `bash tests/api_test.sh http://<host>/queue/index.php`

## 6. Running the Flutter app

Requires Flutter 3.27 or newer.
```bash
cd flutter_app
flutter create --platforms=android --org com.example --project-name queue_app .
flutter pub get
flutter run
```
`flutter create .` generates the missing Android/Gradle files. It **keeps** the provided `AndroidManifest.xml` (INTERNET permission + network config) and `res/xml/network_security_config.xml`, which allow cleartext HTTP only for `10.19.1.21`, `10.0.2.2` and localhost. If the manifest gets replaced anyway, copy those two files back from this repo.

**Set the API address in the app:** on the login screen, tap the gear icon and enter e.g. `http://10.19.1.21/queue/index.php`. It's saved on the device, so you don't need to rebuild. To change the default instead, edit `defaultBaseUrl` in `lib/services/session.dart`.

### Screens (9)
1. **Login** (demo-account chips, server settings) · 2. **Register**
3. **User: Counters** (live list) · 4. **Take ticket** (create) · 5. **My tickets** (active + history)
6. **Ticket detail** (auto-refresh every 15 s, edit note, cancel; operator status buttons)
7. **Operator: Live queue** (per-counter, Call next, current ticket actions, waiting list)
8. **Operator: Manage counters** + **Counter form** (create/edit/open-close/deactivate)
9. **Operator: Ticket history** (filters)

Every list has loading, empty, error-with-retry and pull-to-refresh states. Network failures show a clear message (no connection, timeout, wrong address). An expired session sends you back to the login screen.

## 7. End-to-end demonstration script

1. Log in as **user@queue.test** → Counters → **A** → enter a purpose → *Get queue number* → ticket **A-004**, 1 ahead.
2. Show the stored record through the API, e.g. in a browser or Postman: `GET index.php?route=tickets` with the user's token, or open `data/queue.sqlite` in *DB Browser for SQLite*.
3. Log out → log in as **operator@queue.test** → Live queue, Counter A: complete **A-002** → *Call next customer* (A-003) → *No-show* → *Call next* (**A-004**) → *Start serving* → *Complete*.
4. Log out → log in as the user → My tickets → **A-004 Completed**, handled by Demo Operator.
5. Business rule: take another ticket at A (accepted, **A-005**). Try again (rejected, already active). Try Counter D (rejected, closed).
6. Unauthorized action: send `PUT index.php?route=tickets/5/status` with the **user** token → `403 You do not have permission…`
7. Persistence: restart the app (and the PHP server). All tickets and counter changes are still there.

## 8. API test evidence

`backend/tests/api_test.sh` (needs `curl` and `jq`) runs the full workflow plus failure cases: wrong password, validation errors, duplicate email/counter code, operator-only endpoints called as a user, closed counter, duplicate active ticket, invalid status transition, foreign ticket access, bad JSON, wrong method, logout invalidation. Current result: **46 passed, 0 failed**. Seed a fresh database first: `php database/seed.php --reset`.
