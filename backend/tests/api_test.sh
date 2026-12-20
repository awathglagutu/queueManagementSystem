#!/usr/bin/env bash
# API test evidence: runs the demo workflow plus failure cases.
# Usage:  bash tests/api_test.sh http://localhost:8000/index.php
# Needs curl and jq. Run against a freshly seeded database (php database/seed.php --reset).
BASE="${1:-http://localhost:8000/index.php}"
PASS=0; FAIL=0

call() { # method path token body
  local args=(-s -o /tmp/qbody -w '%{http_code}' -X "$1" "$BASE/$2" -H 'Content-Type: application/json')
  [ -n "$3" ] && args+=(-H "Authorization: Bearer $3")
  [ -n "$4" ] && args+=(-d "$4")
  curl "${args[@]}"
}
check() { # description expected_status actual_status
  if [ "$2" = "$3" ]; then PASS=$((PASS+1)); echo "PASS  [$3] $1 -> $(jq -r .message /tmp/qbody)";
  else FAIL=$((FAIL+1)); echo "FAIL  expected $2 got $3: $1"; cat /tmp/qbody; echo; fi
}

echo "== Authentication"
s=$(call POST auth/login "" '{"email":"user@queue.test","password":"wrong"}'); check "login with wrong password rejected" 401 $s
s=$(call POST auth/login "" '{"email":"bad","password":""}');               check "login validation errors" 422 $s
s=$(call POST auth/login "" '{"email":"user@queue.test","password":"user123"}'); check "user login" 200 $s
USER=$(jq -r .data.token /tmp/qbody)
s=$(call POST auth/login "" '{"email":"operator@queue.test","password":"operator123"}'); check "operator login" 200 $s
OP=$(jq -r .data.token /tmp/qbody)
s=$(call GET auth/me "$USER");                                               check "me returns current user" 200 $s
s=$(call GET counters "");                                                   check "no token -> 401" 401 $s
s=$(call POST auth/register "" '{"full_name":"New Person","email":"new@queue.test","password":"secret1","role":"operator"}'); check "register (role forced to user)" 201 $s
[ "$(jq -r .data.user.role /tmp/qbody)" = "user" ] && echo "      role in response: user (operator role ignored)"
s=$(call POST auth/register "" '{"full_name":"Dup","email":"new@queue.test","password":"secret1"}'); check "duplicate email rejected" 409 $s

echo "== Counters"
s=$(call GET counters "$USER");                                              check "list counters" 200 $s
s=$(call POST counters "$USER" '{"code":"E","name":"Hacker"}');              check "user cannot create counter (operator-only)" 403 $s
s=$(call POST counters "$OP" '{"code":"","name":"x","avg_service_minutes":500}'); check "counter validation" 422 $s
s=$(call POST counters "$OP" '{"code":"E","name":"Enquiry Desk","avg_service_minutes":4}'); check "operator creates counter" 201 $s
CE=$(jq -r .data.id /tmp/qbody)
s=$(call POST counters "$OP" '{"code":"e","name":"Duplicate"}');             check "duplicate counter code rejected" 409 $s
s=$(call PUT counters/$CE "$OP" '{"name":"Enquiry Desk 2","is_open":false}'); check "operator updates counter" 200 $s
s=$(call DELETE counters/$CE "$OP");                                         check "operator deactivates counter" 200 $s
s=$(call DELETE counters/1 "$OP");                                           check "cannot deactivate counter with active queue" 409 $s

echo "== Business rule: sequential numbers per counter per day"
s=$(call POST tickets "$USER" '{"counter_id":1,"note":"Renew card"}');       check "take ticket at A (accepted)" 201 $s
T1=$(jq -r .data.id /tmp/qbody); echo "      issued: $(jq -r .data.ticket_code /tmp/qbody)  (seed had A-001..A-003, so expect A-004)"
s=$(call POST tickets "$USER" '{"counter_id":1}');                           check "second active ticket same counter (rejected)" 409 $s
s=$(call POST tickets "$USER" '{"counter_id":4}');                           check "closed counter D (rejected)" 409 $s
s=$(call POST tickets "$USER" '{"counter_id":999}');                         check "unknown counter" 404 $s
s=$(call POST tickets "$USER" '{}');                                         check "missing counter_id" 422 $s
s=$(call POST tickets "$OP" '{"counter_id":1}');                             check "operator cannot take a ticket" 403 $s
s=$(call POST tickets "$USER" '{"counter_id":2}');                           check "take ticket at B" 201 $s
T2=$(jq -r .data.id /tmp/qbody); echo "      issued: $(jq -r .data.ticket_code /tmp/qbody)  (expect B-002)"

echo "== User update / cancel"
s=$(call PUT tickets/$T1 "$USER" '{"note":"Renew ID card"}');                check "user edits note" 200 $s
s=$(call PUT tickets/$T2/cancel "$USER");                                    check "user cancels ticket" 200 $s
s=$(call PUT tickets/$T2/cancel "$USER");                                    check "cancel twice rejected" 409 $s
s=$(call POST tickets "$USER" '{"counter_id":2}');                           check "new ticket after cancel" 201 $s
echo "      issued: $(jq -r .data.ticket_code /tmp/qbody)  (expect B-003: cancelled numbers are not reused)"
s=$(call GET tickets/5 "$USER");                                             check "cannot view another user's ticket" 404 $s

echo "== Operator workflow"
s=$(call PUT tickets/$T1/status "$USER" '{"status":"completed"}');           check "user cannot change status (operator-only API)" 403 $s
s=$(call POST counters/1/call-next "$OP");                                   check "call-next blocked while A-002 serving" 409 $s
s=$(call PUT tickets/5/status "$OP" '{"status":"completed"}');               check "complete A-002" 200 $s
s=$(call POST counters/1/call-next "$OP");                                   check "call next at A" 200 $s
echo "      called: $(jq -r .data.ticket_code /tmp/qbody) (expect A-003, lowest waiting number)"
s=$(call PUT tickets/6/status "$OP" '{"status":"no_show"}');                 check "mark A-003 no-show" 200 $s
s=$(call PUT tickets/$T1/status "$OP" '{"status":"completed"}');             check "invalid transition waiting->completed" 409 $s
s=$(call PUT tickets/$T1/status "$OP" '{"status":"called"}');                check "call user's ticket" 200 $s
s=$(call PUT tickets/$T1/status "$OP" '{"status":"serving"}');               check "start serving" 200 $s
s=$(call PUT tickets/$T1/status "$OP" '{"status":"completed"}');             check "complete" 200 $s
s=$(call PUT tickets/$T1/status "$OP" '{"status":"flying"}');                check "unknown status" 422 $s

echo "== User sees the updated result"
s=$(call GET tickets/$T1 "$USER");                                           check "user reads ticket" 200 $s
echo "      status now: $(jq -r .data.status /tmp/qbody)"
s=$(call GET "tickets?route=tickets&date=today" "$OP");                      check "operator lists today's tickets" 200 $s
s=$(call GET "tickets?date=31-12-2026" "$OP");                               check "bad date filter" 422 $s
s=$(call GET nothing "$OP");                                                 check "unknown endpoint" 404 $s
s=$(call DELETE tickets "$OP");                                              check "wrong method" 405 $s
s=$(curl -s -o /tmp/qbody -w '%{http_code}' -X POST "$BASE/auth/login" -H 'Content-Type: application/json' -d '{bad json'); check "malformed JSON" 400 $s
s=$(call POST auth/logout "$USER");                                          check "logout" 200 $s
s=$(call GET auth/me "$USER");                                               check "token invalid after logout" 401 $s

echo; echo "Passed: $PASS  Failed: $FAIL"
[ $FAIL -eq 0 ]
