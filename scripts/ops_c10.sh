#!/usr/bin/env bash
set -uo pipefail

REV="${1:?usage: PY=/path/to/python scripts/ops_c10.sh REV [PORT]  (C10: success, refused collision, database outage + recovery, restart; isolated instance of REV, DJANGO_DEBUG=0)}"
PORT="${2:-8766}"
PY="${PY:-python3}"
ORACLE_PY="${ORACLE_PY:-$PY}"
ROOT="$PWD"
BASE="http://127.0.0.1:$PORT"
WORK="$(mktemp -d)"
LOG="$WORK/server.log"
SERVER=""
MARK=1

export DJANGO_DEBUG=0

stop_server() {
  if [ -n "$SERVER" ]; then
    kill "$SERVER" 2>/dev/null
    wait "$SERVER" 2>/dev/null
    SERVER=""
  fi
}
trap 'chmod 644 "$DB" 2>/dev/null; stop_server' EXIT

start_server() {
  (cd "$WORK/src" && exec "$PY" manage.py runserver "127.0.0.1:$PORT" --noreload >>"$LOG" 2>&1) &
  SERVER=$!
  for _ in $(seq 100); do
    curl -s -o /dev/null "$BASE/admin/login/" && break
    sleep 0.1
  done
}

post() {
  curl -s -o "$WORK/body.json" -w '%{http_code}' -H 'Content-Type: application/json' -d "$2" "$BASE$1"
}

field() {
  "$ORACLE_PY" -I -c 'import json, sys
try:
    print(json.load(open(sys.argv[1])).get(sys.argv[2]) or "-")
except ValueError:
    print("(non-JSON body)")' "$WORK/body.json" "$1"
}

readback() {
  "$ORACLE_PY" -I "$ROOT/scripts/readback.py" "$DB" "$@" | sed 's/^/  /'
}

new_log_lines() {
  local total
  total=$(wc -l <"$LOG")
  if [ "$total" -lt "$MARK" ]; then
    echo "  -- server log: no new lines"
    return
  fi
  echo "  -- server log lines $MARK..$total:"
  sed -n "${MARK},${total}p" "$LOG" | sed 's/^/  | /'
  MARK=$((total + 1))
}

create() {
  post /reservations "{\"companion_id\": $ALICE_ID, \"customer_id\": $CUSTOMER_ID, \"start_at\": \"${DAY}T$1:00Z\", \"end_at\": \"${DAY}T$2:00Z\", \"activity\": \"DINNER\"}" >/dev/null
  CREATED="$(field id)"
}

eval "$(PY="$PY" "$ROOT/scripts/sandbox.sh" "$REV" "$WORK" | grep '=')"
echo "instance: rev=$(git rev-parse --short "$REV^{commit}") DJANGO_DEBUG=$DJANGO_DEBUG db=$DB log=$LOG started=$(date -u +%FT%TZ)"
start_server
new_log_lines

echo "== S1 successful operation: create + confirm [10:00, 11:00) =="
create 10:00 11:00; S1="$CREATED"
code=$(post "/reservations/$S1/confirm" "{\"actor_user_id\": $CUSTOMER_ID}")
echo "  confirm -> HTTP $code status=$(field status)   (expected 200 CONFIRMED)"
readback --expect "$S1=CONFIRMED" --no-overlap
new_log_lines

echo "== S2 refused collision: create + confirm [10:30, 11:30) =="
create 10:30 11:30; S2="$CREATED"
code=$(post "/reservations/$S2/confirm" "{\"actor_user_id\": $CUSTOMER_ID}")
echo "  confirm -> HTTP $code error=$(field error)   (expected 409 OVERLAP)"
readback --expect "$S1=CONFIRMED" --expect "$S2=DRAFT" --no-overlap
new_log_lines

echo "== S3 technical failure: database file made unreadable, then restored =="
create 12:00 13:00; S3="$CREATED"
readback --expect "$S3=DRAFT"
new_log_lines
chmod 000 "$DB"
echo "  outage start $(date -u +%FT%TZ): chmod 000 $DB"
code=$(post "/reservations/$S3/confirm" "{\"actor_user_id\": $CUSTOMER_ID}")
echo "  confirm during outage -> HTTP $code body=$(field status)   (expected: a server error, no state change)"
new_log_lines
chmod 644 "$DB"
echo "  outage end $(date -u +%FT%TZ): chmod 644 $DB"
echo "  outcome unknown to the client -> read the stored state before any retry:"
readback --expect "$S3=DRAFT"
code=$(post "/reservations/$S3/confirm" "{\"actor_user_id\": $CUSTOMER_ID}")
echo "  confirm after recovery -> HTTP $code status=$(field status)   (expected 200 CONFIRMED)"
readback --expect "$S1=CONFIRMED" --expect "$S3=CONFIRMED" --no-overlap
new_log_lines

echo "== S4 restart: stop the server, start it again on the same database =="
stop_server
echo "  stopped $(date -u +%FT%TZ) (SIGTERM)"
new_log_lines
start_server
echo "  started $(date -u +%FT%TZ)"
readback --expect "$S1=CONFIRMED" --expect "$S3=CONFIRMED" --no-overlap
code=$(post "/reservations/$S3/cancel" "{\"actor_user_id\": $CUSTOMER_ID}")
echo "  next operation, cancel S3 -> HTTP $code status=$(field status)   (expected 200 CANCELLED)"
readback --expect "$S1=CONFIRMED" --expect "$S3=CANCELLED" --no-overlap
new_log_lines
stop_server
