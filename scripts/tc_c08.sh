#!/usr/bin/env bash
set -uo pipefail

REV="${1:?usage: PY=/path/to/python scripts/tc_c08.sh REV [PORT]  (TC-C08-01 and TC-C08-02 over real HTTP against a fresh isolated instance of REV, oracle = scripts/readback.py on the SQLite file)}"
PORT="${2:-8765}"
PY="${PY:-python3}"
ORACLE_PY="${ORACLE_PY:-$PY}"
ROOT="$PWD"
BASE="http://127.0.0.1:$PORT"
FAILED=0
SERVER=""

stop_instance() {
  if [ -n "$SERVER" ]; then
    kill "$SERVER" 2>/dev/null
    wait "$SERVER" 2>/dev/null
    SERVER=""
  fi
}
trap stop_instance EXIT

start_instance() {
  WORK="$(mktemp -d)"
  eval "$(PY="$PY" "$ROOT/scripts/sandbox.sh" "$REV" "$WORK" | grep '=')"
  (cd "$WORK/src" && exec "$PY" manage.py runserver "127.0.0.1:$PORT" --noreload >"$WORK/server.log" 2>&1) &
  SERVER=$!
  for _ in $(seq 100); do
    curl -s -o /dev/null "$BASE/admin/login/" && break
    sleep 0.1
  done
  echo "instance: rev=$(git rev-parse --short "$REV^{commit}") dir=$WORK db=$DB server_log=$WORK/server.log"
}

post() {
  curl -s -o "$WORK/body.json" -w '%{http_code}' -H 'Content-Type: application/json' -d "$2" "$BASE$1"
}

field() {
  "$ORACLE_PY" -I -c 'import json, sys; print(json.load(open(sys.argv[1])).get(sys.argv[2]) or "-")' "$WORK/body.json" "$1"
}

check() {
  if [ "$2" = "$3" ]; then
    echo "  $1: expected [$2] actual [$3] -> ok"
  else
    echo "  $1: expected [$2] actual [$3] -> MISMATCH"
    FAILED=1
  fi
}

readback() {
  "$ORACLE_PY" -I "$ROOT/scripts/readback.py" "$DB" "$@" | sed 's/^/  /'
  local status=${PIPESTATUS[0]}
  if [ "$status" -ne 0 ]; then FAILED=1; fi
}

create() {
  local code
  code=$(post /reservations "{\"companion_id\": $ALICE_ID, \"customer_id\": $CUSTOMER_ID, \"start_at\": \"${DAY}T$1:00Z\", \"end_at\": \"${DAY}T$2:00Z\", \"activity\": \"DINNER\"}")
  check "create [$1, $2)" "201 DRAFT" "$code $(field status)"
  CREATED="$(field id)"
}

confirm() {
  post "/reservations/$1/confirm" "{\"actor_user_id\": $CUSTOMER_ID}"
}

echo "== TC-C08-01 adjacent intervals: the second confirmation succeeds =="
start_instance
echo "step 1: prepare B1 CONFIRMED [10:00, 11:00) and B2 DRAFT [11:00, 12:00) for companion Alice on $DAY"
create 10:00 11:00; B1="$CREATED"
code=$(confirm "$B1"); check "confirm B1 (setup)" "200 CONFIRMED" "$code $(field status)"
create 11:00 12:00; B2="$CREATED"
echo "step 2: independent read of the stored state"
readback --expect "$B1=CONFIRMED" --expect "$B2=DRAFT" --no-overlap
echo "step 3: POST /reservations/B2/confirm"
code=$(confirm "$B2"); check "confirm B2" "200 CONFIRMED" "$code $(field status)"
echo "step 4: independent read of the committed state"
readback --expect "$B1=CONFIRMED" --expect "$B2=CONFIRMED" --no-overlap
stop_instance

echo "== TC-C08-02 overlapping interval: the confirmation is refused =="
start_instance
echo "step 1: prepare B1 CONFIRMED [10:00, 11:00) and B2 DRAFT [10:30, 11:30) for companion Alice on $DAY"
create 10:00 11:00; B1="$CREATED"
code=$(confirm "$B1"); check "confirm B1 (setup)" "200 CONFIRMED" "$code $(field status)"
create 10:30 11:30; B2="$CREATED"
echo "step 2: independent read of the stored state"
readback --expect "$B1=CONFIRMED" --expect "$B2=DRAFT" --no-overlap
echo "step 3: POST /reservations/B2/confirm"
code=$(confirm "$B2"); check "confirm B2" "409 OVERLAP" "$code $(field error)"
echo "step 4: independent read after the refusal"
readback --expect "$B1=CONFIRMED" --expect "$B2=DRAFT" --no-overlap
stop_instance

if [ "$FAILED" -eq 0 ]; then echo "VERDICT PASS"; else echo "VERDICT FAIL"; fi
exit "$FAILED"
