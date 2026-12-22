#!/usr/bin/env bash
# usage: bash tests/wave2/test-data-snapshot.sh [project-bin/data-snapshot.sh]
#
# data-snapshot.sh and journey-runner.js --restore-data: the decisions, not the database. pg_dump,
# pg_restore and psql are stand-ins on PATH that log their argv, so this proves what is run and when
# it refuses; that the SQL restores a real Mendix database is owed to a field run. The runtime-log
# lines that name the database are captured from real `mxcli run --local` boots (one per kind,
# fixtures/data-snapshot/). app-restart.sh is a stand-in here (its --between is in test-app-restart.sh).

set -uo pipefail

TOOLKIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUT="${1:-$TOOLKIT/project-bin/data-snapshot.sh}"
case "$SUT" in /*) ;; *) SUT="$PWD/$SUT" ;; esac
[ -f "$SUT" ] || { echo "SKIP: subject not found at $SUT"; echo "SCORE: 0/0"; exit 0; }
GOLD="$TOOLKIT/tests/wave2/fixtures/data-snapshot"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; [ -n "${2:-}" ] && echo "         got: $2"; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "$(tail -4 <<<"$2" | tr '\n' ' ')" ;; esac; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/data-snapshot-t.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
FAKE="$WORK/fake"; mkdir -p "$FAKE"; CALLS="$WORK/calls"
cat > "$FAKE/pg_dump" <<'SH'
#!/usr/bin/env bash
echo "pg_dump $* user=$PGUSER" >> "$CALLS"
[ -z "${FAIL_DUMP:-}" ] || exit 1
while [ $# -gt 0 ]; do [ "$1" = -f ] && { echo "DUMP ${DUMP_TAG:-one}" > "$2"; }; shift; done
SH
cat > "$FAKE/pg_restore" <<'SH'
#!/usr/bin/env bash
echo "pg_restore $*" >> "$CALLS"
[ -z "${FAIL_PGRESTORE:-}" ] || exit 1
out=""; src=""
while [ $# -gt 0 ]; do case "$1" in -f) out="$2"; shift ;; -*) ;; *) src="$1" ;; esac; shift; done
cp "$src" "$out"
SH
cat > "$FAKE/psql" <<'SH'
#!/usr/bin/env bash
case "$*" in
  *pg_stat_activity*) echo "psql count" >> "$CALLS"; echo "${OTHER_CONNS:-0}"; exit 0 ;;
esac
echo "psql $*" >> "$CALLS"
while [ $# -gt 0 ]; do [ "$1" = -f ] && cat "$2" >> "$CALLS"; shift; done
[ -z "${FAIL_PSQL:-}" ] || exit 3
SH
chmod +x "$FAKE"/*

mk() {  # $1 = project dir, $2 = kind (golden log), $3 = model dir relative to the project ('' = root)
  local P="$1" M="$1${3:+/$3}"
  mkdir -p "$P/bin" "$M/.mxcli" "$M/deployment/data/files"
  printf 'not a real model\n' > "$M/Fixture.mpr"
  cp "$TOOLKIT/project-bin/_common.sh" "$P/bin/"; cp "$SUT" "$P/bin/data-snapshot.sh"
  cp "$GOLD/runtime-log-$2.txt" "$M/.mxcli/runtime.log"
  echo seeded > "$M/deployment/data/files/a.bin"
}
ds() { local P="$1"; shift; : > "$CALLS"; (cd "$P" && CALLS="$CALLS" PATH="$FAKE:$PATH" bash bin/data-snapshot.sh "$@" 2>&1); }
calls() { cat "$CALLS"; }

echo "-- PostgreSQL: snapshot"
P="$WORK/pg it's"; mk "$P" postgresql
OUT="$(ds "$P" restore)"; RC=$?
[ "$RC" = 2 ] && ok "no snapshot: restore exits 2" || bad "no snapshot exit" "$RC"
has "no snapshot: says so" "$OUT" "no snapshot at .claude/loop/data-snapshot"
has "no snapshot: names the command that creates one" "$OUT" "./bin/data-snapshot.sh snapshot"
[ -s "$CALLS" ] && bad "no snapshot: ran a database tool" "$(calls)" || ok "no snapshot: no database tool ran"
OUT="$(ds "$P" snapshot)"; RC=$?
[ "$RC" = 0 ] && ok "snapshot exits 0" || bad "snapshot" "$OUT"
has "dumps the database the runtime log names, custom format" "$(calls)" "pg_dump -h 127.0.0.1 -p 5432 -d jreset_probe -Fc"
has "logs in as mxcli's default user" "$(calls)" "user=mendix"
S="$P/.claude/loop/data-snapshot"
[ -f "$S/db.dump" ] && [ -f "$S/files/a.bin" ] && grep -qx '\*' "$S/.gitignore" && ok "dump, uploaded files and a self-gitignore saved" || bad "snapshot contents" "$(ls -A "$S" 2>&1)"
has "status says kind, database and time" "$(ds "$P" status)" "postgresql '127.0.0.1:5432/jreset_probe', taken 2"
OUT="$(cd "$P" && CALLS="$CALLS" FAIL_DUMP=1 DUMP_TAG=two PATH="$FAKE:$PATH" bash bin/data-snapshot.sh snapshot 2>&1)"; RC=$?
[ "$RC" = 2 ] && grep -q 'DUMP one' "$S/db.dump" && ok "a failed dump exits 2 and keeps the previous snapshot" || bad "failed dump" "$RC $(cat "$S/db.dump" 2>&1)"

echo "-- PostgreSQL: restore (app not running)"
D="$P/deployment/data/files"
echo changed > "$D/a.bin"; echo leftover > "$D/b.bin"
OUT="$(ds "$P" restore)"; RC=$?
[ "$RC" = 0 ] && ok "restore exits 0" || bad "restore" "$OUT"
[ "$(cat "$D/a.bin")" = seeded ] && [ ! -e "$D/b.bin" ] && ok "uploaded files are back, leftovers gone" || bad "files" "$(ls "$D")"
has "one transaction, stop on first error, drop before reload" "$(calls)" "--single-transaction -f"
has "stop on error" "$(calls)" "-v ON_ERROR_STOP=1"
has "drops sequences after tables (a live run failed the other way round)" "$(calls)" "ORDER BY (c.relkind = 'S')"
[ "$(grep -n 'DROP %s' "$CALLS" | head -1 | cut -d: -f1)" -lt "$(grep -n '^DUMP one' "$CALLS" | cut -d: -f1)" ] && ok "the dump's SQL follows the drop" || bad "order" "$(calls)"

echo "-- PostgreSQL: refusals change nothing"
refused() {  # $1 = label, $2 = expected text, rest = env assignments
  local label="$1" want="$2" out rc; shift 2
  echo changed > "$D/a.bin"; : > "$CALLS"
  out="$(cd "$P" && env CALLS="$CALLS" PATH="$FAKE:$PATH" "$@" bash bin/data-snapshot.sh restore 2>&1)"; rc=$?
  [ "$rc" = 2 ] && [ "$(cat "$D/a.bin")" = changed ] && ok "$label: exit 2, files untouched" || bad "$label" "rc=$rc $out"
  has "$label: says why" "$out" "$want"
}
refused "another connection is open" "other connection" OTHER_CONNS=2
grep -q '^pg_restore' "$CALLS" && bad "restored despite an open connection" || ok "another connection: nothing was restored"
refused "the reload fails" "rolled back" FAIL_PSQL=1
refused "the dump cannot be read" "nothing was changed" FAIL_PGRESTORE=1
grep -q 'single-transaction' "$CALLS" && bad "ran the reload after pg_restore failed" || ok "unreadable dump: the database is never touched"
sed 's/127.0.0.1:5432/db.example.test:5432/' "$GOLD/runtime-log-postgresql.txt" > "$P/.mxcli/runtime.log"
refused "a remote server" "local test data only"
sed 's/jreset_probe/other_db/' "$GOLD/runtime-log-postgresql.txt" > "$P/.mxcli/runtime.log"
refused "the app now uses another database" "not restoring"
cp "$GOLD/runtime-log-hsqldb.txt" "$P/.mxcli/runtime.log"
refused "the app now uses another database kind" "not restoring"
rm "$P/.mxcli/runtime.log"
refused "no runtime log" "Studio Pro"
cp "$GOLD/runtime-log-postgresql.txt" "$P/.mxcli/runtime.log"

# A PATH holding only the basic tools: the PostgreSQL client tools are absent.
BARE="$WORK/bare"; mkdir -p "$BARE"
for t in bash sh env dirname basename sed grep tail head tr cat mkdir rm mv cp date readlink ls awk find uname sort cut wc pwd; do
  w="$(command -v "$t" 2>/dev/null)" && ln -s "$w" "$BARE/$t" 2>/dev/null
done
OUT="$(cd "$P" && PATH="$BARE" bash bin/data-snapshot.sh restore 2>&1)"; RC=$?
if [ "$RC" = 2 ]; then has "missing client tools: exit 2, names the tool" "$OUT" "pg_dump not found"; else bad "missing tools" "rc=$RC $OUT"; fi

echo "-- a running app goes through app-restart.sh --between"
printf '{}\n' > "$P/.mxcli/run-local.json"
cat > "$P/bin/app-restart.sh" <<'SH'
#!/usr/bin/env bash
case "${1:-}" in
  --between) echo "app-restart between" >> "$CALLS"; rc=0; bash -c "$2" || rc=7; exit "$rc" ;;
esac
exit 2
SH
echo changed > "$D/a.bin"
OUT="$(ds "$P" restore)"; RC=$?
[ "$RC" = 0 ] && [ "$(cat "$D/a.bin")" = seeded ] && [ "$(head -1 "$CALLS")" = "app-restart between" ] && ok "restore runs inside the restart" || bad "through restart" "rc=$RC $OUT $(calls)"
echo changed > "$D/a.bin"; : > "$CALLS"
OUT="$(cd "$P" && CALLS="$CALLS" FAIL_PSQL=1 PATH="$FAKE:$PATH" bash bin/data-snapshot.sh restore 2>&1)"; RC=$?
[ "$RC" = 2 ] && ok "a failure inside the restart exits 2" || bad "restart failure" "$RC"
: > "$CALLS"; OUT="$(ds "$P" snapshot)"
grep -q 'app-restart' "$CALLS" && bad "a PostgreSQL snapshot restarted the app" || ok "a PostgreSQL snapshot leaves the app running"
echo '#!/usr/bin/env bash' > "$P/bin/app-restart.sh"
has "an app-restart.sh without --between is refused" "$(ds "$P" restore)" "too old"
rm "$P/.mxcli/run-local.json"

echo "-- HSQLDB"
H="$WORK/hs"; mk "$H" hsqldb
DB="$H/deployment/data/database/hsqldb/themeprobe"; mkdir -p "$DB"; echo seeded > "$DB/themeprobe.script"
OUT="$(ds "$H" snapshot)"; RC=$?
[ "$RC" = 0 ] && ok "snapshot exits 0" || bad "hsqldb snapshot" "$OUT"
echo changed > "$DB/themeprobe.script"; echo x > "$DB/themeprobe.log"
OUT="$(ds "$H" restore)"; RC=$?
[ "$RC" = 0 ] && [ "$(cat "$DB/themeprobe.script")" = seeded ] && [ ! -e "$DB/themeprobe.log" ] && [ ! -e "$DB.mxtk-old" ] \
  && ok "restore brings the files back, later log gone" || bad "hsqldb restore" "$OUT"
[ -s "$CALLS" ] && bad "hsqldb ran a PostgreSQL tool" "$(calls)" || ok "no PostgreSQL tool involved"
echo changed > "$DB/themeprobe.script"; : > "$DB/themeprobe.lck"
OUT="$(ds "$H" restore)"; RC=$?
[ "$RC" = 2 ] && [ "$(cat "$DB/themeprobe.script")" = changed ] && ok "an open database (lock file) is refused" || bad "lock" "rc=$RC $OUT"
rm "$DB/themeprobe.lck"
printf '{}\n' > "$H/.mxcli/run-local.json"
printf '#!/usr/bin/env bash\n# --between) stand-in\necho "app-restart between" >> "$CALLS"; bash -c "$2"\n' > "$H/bin/app-restart.sh"
: > "$CALLS"; OUT="$(ds "$H" snapshot)"; RC=$?
[ "$RC" = 0 ] && grep -q 'app-restart' "$CALLS" && ok "a running HSQLDB app is stopped for the snapshot too" || bad "hsqldb snapshot restart" "$OUT"

echo "-- two-tree layout (model under app/)"
T="$WORK/two"; mk "$T" postgresql app
OUT="$(ds "$T" snapshot)"; RC=$?
[ "$RC" = 0 ] && [ -f "$T/.claude/loop/data-snapshot/files/a.bin" ] && ok "finds the model, log and files under app/" || bad "two-tree" "rc=$RC $OUT"

echo "-- journey-runner --restore-data refusals (no browser needed)"
E="$TOOLKIT/project-tests/e2e"
if command -v node >/dev/null 2>&1; then
  R="$WORK/run"; mkdir -p "$R/tests/e2e" "$R/bin"; : > "$R/Fixture.mpr"
  for f in journey-runner.js helpers.js settle.js otel.js config.js page-audit-rules.js; do cp "$E/$f" "$R/tests/e2e/"; done
  cp "$E/project.config.template.js" "$R/tests/e2e/project.config.js"
  printf '{"id":"J1","steps":[{"name":"s","actions":[]}]}' > "$R/J1.journey.json"
  jr() { (cd "$R" && APP_PORT=1 TEST_USER=demo TEST_PASS=demo APP_PROBE=0 timeout 60 node tests/e2e/journey-runner.js J1.journey.json "$@" 2>&1); }
  F="$R/tests/e2e/artifacts/journey-findings.json"
  OUT="$(jr --restore-data --protect-state)"; RC=$?
  [ "$RC" = 2 ] && [ ! -e "$F" ] && ok "--restore-data with --protect-state: exit 2 before anything" || bad "combination" "rc=$RC"
  has "the combination is named" "$OUT" "--restore-data with --protect-state"
  printf '#!/usr/bin/env bash\necho called >> ran; echo "no snapshot here" >&2; exit 2\n' > "$R/bin/data-snapshot.sh"
  OUT="$(jr --restore-data)"; RC=$?
  [ "$RC" = 2 ] && [ -f "$R/ran" ] && ok "a restore that exits 2 aborts the run" || bad "failed restore" "rc=$RC $(tail -3 <<<"$OUT")"
  has "names the command that creates a snapshot" "$OUT" "./bin/data-snapshot.sh snapshot"
  node -e 'const f=require(process.argv[1]);process.exit(f.aborted==="data restore"&&f.dataRestore.restored===false&&f.results.some(r=>r.name==="preflight: restore-data"&&r.verdict==="INVALID")&&!f.walks.length?0:1)' "$F" \
    && ok "findings: aborted, INVALID, restored false, nothing walked" || bad "aborted findings" "$(cat "$F" 2>&1 | head -c 300)"
  rm "$R/bin/data-snapshot.sh"
  has "no instrument installed is refused, not skipped" "$(jr --restore-data)" "not installed"
else
  echo "  skip — node not installed"
fi

echo "SCORE: $PASS/$((PASS+FAIL))"
[ "$FAIL" -eq 0 ]
