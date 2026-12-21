#!/bin/sh
# End-to-end smoke test against a running Focusbloom server.
# Usage: bash scripts/smoke.sh [base-url]
set -eu
cd "$(dirname "$0")/.."

BASE="${1:-http://127.0.0.1:5000}"
JAR="$(mktemp)"
trap 'rm -f "$JAR"' EXIT

fail() { echo "FAIL: $*"; exit 1; }
ok() { echo "ok   $*"; }

code=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/health") || fail "server not reachable at $BASE"
[ "$code" = "200" ] && ok "health endpoint" || fail "health returned $code"

code=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/") || fail "landing page unreachable"
[ "$code" = "200" ] && ok "landing page" || fail "landing returned $code"

code=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/dashboard")
[ "$code" = "303" ] && ok "dashboard redirects anonymous visitors" || fail "dashboard returned $code"

login=$(curl -s -c "$JAR" -X POST -H 'Content-Type: application/json' \
  -d '{"email":"cenius@cenius.ai","password":"cenius"}' "$BASE/api/auth/login")
echo "$login" | grep -q 'cenius@cenius.ai' && ok "demo login" || fail "demo login failed: $login"

me=$(curl -s -b "$JAR" "$BASE/api/auth/me")
echo "$me" | grep -q 'cenius@cenius.ai' && ok "session cookie works" || fail "me failed: $me"

for page in /dashboard /sessions /projects; do
  code=$(curl -s -b "$JAR" -o /tmp/fb-smoke.html -w '%{http_code}' "$BASE$page")
  [ "$code" = "200" ] && ok "page $page" || fail "$page returned $code"
done

stats=$(curl -s -b "$JAR" "$BASE/api/stats/weekly")
echo "$stats" | grep -q '"days"' && ok "weekly chart data" || fail "stats failed: $stats"

project=$(curl -s -b "$JAR" -X POST -H 'Content-Type: application/json' \
  -d '{"name":"Smoke project","color":"#0072B2"}' "$BASE/api/projects")
echo "$project" | grep -q 'Smoke project' && ok "project create" || fail "project create failed: $project"
project_id=$(echo "$project" | sed -n 's/.*"id":\([0-9]*\).*/\1/p' | head -1)

timer=$(curl -s -b "$JAR" -X POST -H 'Content-Type: application/json' \
  -d "{\"mode\":\"25_5\",\"project_id\":$project_id}" "$BASE/api/timer/start")
echo "$timer" | grep -q '"phase":"focus"' && ok "focus block started" || fail "start failed: $timer"

curl -s -b "$JAR" -X POST -H 'Content-Type: application/json' -d '{}' "$BASE/api/timer/pause" >/dev/null
curl -s -b "$JAR" -X POST -H 'Content-Type: application/json' -d '{}' "$BASE/api/timer/interrupt" >/dev/null
complete=$(curl -s -b "$JAR" -X POST -H 'Content-Type: application/json' -d '{}' "$BASE/api/timer/complete")
echo "$complete" | grep -q 'break' && ok "block completed, break started" || fail "complete failed: $complete"

ledger=$(curl -s -b "$JAR" "$BASE/api/sessions?limit=1")
echo "$ledger" | grep -q '"status":"completed"' && ok "block is in the ledger" || fail "ledger failed: $ledger"

curl -s -b "$JAR" -X POST -H 'Content-Type: application/json' -d '{}' "$BASE/api/timer/advance" >/dev/null
curl -s -b "$JAR" -X DELETE "$BASE/api/projects/$project_id" >/dev/null
ok "cleanup"

echo ""
echo "smoke test passed against $BASE"
