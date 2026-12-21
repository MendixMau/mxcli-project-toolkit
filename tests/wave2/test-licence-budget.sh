#!/usr/bin/env bash
# usage: bash tests/wave2/test-licence-budget.sh [project-bin/licence-budget.py]
# Fixture for project-bin/licence-budget.py: gate before a long or parallel suite on a trial runtime.
# Golden input: tests/wave2/fixtures/licence-budget/ (README there says which files are verbatim captures
# of a real Mendix 11.8.0 runtime and which cases are synthesised). A tiny fake admin API replays the
# captured runtime_statistics replies on a free port; no real app is touched.
#   L1 trial, up 5 min, idle reply (strings "NaN"), 30 min batch -> GO, exit 0
#   L2 trial, up 110 min, 30 min batch                            -> NO-GO time, exit 1
#   L3 no run-local.json                                          -> exit 2
#   L4 trial, 5 seats held (synthesised reply) + 2 runs           -> NO-GO seats, exit 1
#   L5 licensed (capture with the restriction flag flipped)       -> GO, exit 0
#   L6 reply without a sessions key / without seat fields         -> exit 2, never 0 seats
#   L7 run-local.json bad JSON / no adminPass                     -> exit 2, no traceback
#   L8 runtime.log with no licence block                          -> exit 2
#   L9 captured reply after one session (integers, 0 seats)      -> GO
set -uo pipefail
TK="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUT="${1:-$TK/project-bin/licence-budget.py}"
FX="$TK/tests/wave2/fixtures/licence-budget"
PASS=0; FAIL=0
ok() { echo "  ok   $1"; PASS=$((PASS+1)); }; bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }
. "$TK/bin/lib/portable.sh"; require_py
T="$(mktemp -d)"; SRV=""; trap '[ -n "$SRV" ] && kill $SRV 2>/dev/null; rm -rf "$T"' EXIT
"$PY" - "$T" >/dev/null 2>&1 <<'PY' &
import sys, http.server
T = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(s):
        s.rfile.read(int(s.headers.get("Content-Length", 0)))
        b = open(T + "/reply.json", "rb").read()
        s.send_response(200); s.send_header("Content-Length", str(len(b))); s.end_headers(); s.wfile.write(b)
    def log_message(*a): pass
srv = http.server.HTTPServer(("127.0.0.1", 0), H)   # port 0: the OS picks a free one
open(T + "/port.tmp", "w").write(str(srv.server_address[1]))
import os; os.rename(T + "/port.tmp", T + "/port")
srv.serve_forever()
PY
SRV=$!
for _ in $(seq 1 50); do [ -s "$T/port" ] && break; sleep 0.1; done
PORT="$(cat "$T/port" 2>/dev/null)"; [ -n "$PORT" ] || { echo "no fake admin API port"; exit 1; }
reply() { cp "$1" "$T/reply.json"; }
mk() { # $1 = minutes up; $2 = "trial"|"licensed"
  rm -rf "$T/p"; mkdir -p "$T/p/.mxcli"
  echo "{\"adminPort\": $PORT, \"adminPass\": \"x\"}" > "$T/p/.mxcli/run-local.json"
  ts="$(date -v-"$1"M '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date -d "$1 minutes ago" '+%Y-%m-%d %H:%M:%S')"
  # captured log, only the "successfully started" timestamp is moved to now-N min
  sed -e "s/^[0-9-]* [0-9:]*\\.\\([0-9]*\\) INFO - Core: Mendix Runtime successfully started/$ts.\\1 INFO - Core: Mendix Runtime successfully started/" \
    "$FX/runtime-trial.log.txt" > "$T/p/.mxcli/runtime.log"
  [ "$2" = licensed ] && sed -i.bak 's/has concurrent user restrictions: true/has concurrent user restrictions: false/' "$T/p/.mxcli/runtime.log"
  return 0
}
run() { out="$("$PY" "$SUT" "$T/p" "$@" 2>&1)"; rc=$?; }
has() { case "$out" in *"$1"*) return 0;; esac; return 1; }

reply "$FX/runtime_statistics-idle.json"
mk 5 trial; run --runs 1 --minutes 30
[ $rc -eq 0 ] && has "licence TRIAL" && has "seats in use 0/6" && has "GO" && ok "L1 GO on captured idle reply (NaN = 0 seats)" || bad "L1 rc=$rc: $out"
mk 110 trial; run --runs 1 --minutes 30
[ $rc -eq 1 ] && has "NO-GO time" && ok "L2 NO-GO time" || bad "L2 rc=$rc: $out"
rm -rf "$T/p"; mkdir -p "$T/p/.mxcli"; run --runs 1
[ $rc -eq 2 ] && ok "L3 cannot measure is exit 2" || bad "L3 rc=$rc: $out"

printf '{"feedback":{"sessions":{"user_sessions":{},"named_users":5,"anonymous_sessions":0,"named_user_sessions":5}},"result":0}' > "$T/held.json"
reply "$T/held.json"; mk 5 trial; run --runs 2 --minutes 10
[ $rc -eq 1 ] && has "NO-GO seats" && has "5 in use" && has "Largest batch that fits now: 1" && ok "L4 NO-GO seats" || bad "L4 rc=$rc: $out"

reply "$FX/runtime_statistics-idle.json"; mk 200 licensed; run --runs 50 --minutes 600
[ $rc -eq 0 ] && has "GO: licensed runtime" && ok "L5 licensed GO regardless of seats/time" || bad "L5 rc=$rc: $out"

printf '{"feedback":{"memory":{}},"result":0}' > "$T/nosess.json"; reply "$T/nosess.json"; mk 5 trial; run --runs 1
[ $rc -eq 2 ] && has "CANNOT MEASURE" && ok "L6a missing sessions key is exit 2" || bad "L6a rc=$rc: $out"
printf '{"feedback":{"sessions":{"user_sessions":{}}},"result":0}' > "$T/nofields.json"; reply "$T/nofields.json"; mk 5 trial; run --runs 1
[ $rc -eq 2 ] && ok "L6b missing seat fields is exit 2" || bad "L6b rc=$rc: $out"
mk 5 licensed; run --runs 1
[ $rc -eq 2 ] && ok "L6c licensed with unreadable seats is still exit 2" || bad "L6c rc=$rc: $out"

reply "$FX/runtime_statistics-idle.json"
mk 5 trial; echo '{not json' > "$T/p/.mxcli/run-local.json"; run --runs 1
[ $rc -eq 2 ] && has "not valid JSON" && ! has Traceback && ok "L7a bad run-local.json is exit 2, no traceback" || bad "L7a rc=$rc: $out"
mk 5 trial; echo "{\"adminPort\": $PORT}" > "$T/p/.mxcli/run-local.json"; run --runs 1
[ $rc -eq 2 ] && has "adminPass" && ! has Traceback && ok "L7b missing adminPass is exit 2, no traceback" || bad "L7b rc=$rc: $out"

mk 5 trial; printf 'nothing useful\n' > "$T/p/.mxcli/runtime.log"; run --runs 1
[ $rc -eq 2 ] && has "no licence block" && ok "L8 no licence block is exit 2" || bad "L8 rc=$rc: $out"

reply "$FX/runtime_statistics-session.json"; mk 5 trial; run --runs 1 --minutes 30
[ $rc -eq 0 ] && has "seats in use 0/6" && ok "L9 captured reply with integer counters parses" || bad "L9 rc=$rc: $out"
echo "SCORE: $PASS/$((PASS+FAIL))"; [ "$FAIL" -eq 0 ]
