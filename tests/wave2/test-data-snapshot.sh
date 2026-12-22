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
echo "pg_dump $* user=${PGUSER-unset} pw=${PGPASSWORD-unset}" >> "$CALLS"
[ -z "${PGPASSFILE:-}" ] || { echo "passfile $PGPASSFILE $(ls -l "$PGPASSFILE" | cut -c1-10)"; cat "$PGPASSFILE"; } >> "$CALLS"
[ -z "${SLOW_DUMP:-}" ] || { : > "$CALLS.slow"; sleep 3; }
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
  *pg_stat_activity*) echo "psql count user=${PGUSER-unset} pw=${PGPASSWORD-unset}" >> "$CALLS"
    [ -z "${PGPASSFILE:-}" ] || { echo "passfile $PGPASSFILE $(ls -l "$PGPASSFILE" | cut -c1-10)"; cat "$PGPASSFILE"; } >> "$CALLS"; echo "${OTHER_CONNS:-0}"; exit 0 ;;
esac
echo "psql $*" >> "$CALLS"
while [ $# -gt 0 ]; do [ "$1" = -f ] && cat "$2" >> "$CALLS"; shift; done
[ -z "${FAIL_PSQL:-}" ] || { echo "${PSQL_ERR:-ERROR: stand-in}" >&2; exit 3; }
SH
chmod +x "$FAKE"/*

# Stand-ins for a live `mxcli run --local` (its argv is what the script checks) and for
# app-restart.sh (--between only; the real one is covered by test-app-restart.sh).
printf '#!/usr/bin/env bash\nwhile :; do sleep 1; done\n' > "$WORK/mxcli"
bash "$WORK/mxcli" run --local & APP_PID=$!
trap 'kill "$APP_PID" 2>/dev/null; rm -rf "$WORK"' EXIT
# The record is the captured handshake (fixtures/run-local/run-local.json) with pid, port and the
# database login put in; the login is made up per run, with characters sed would mangle.
DBU="u$RANDOM"; PW="$RANDOM&<\$ x\"$RANDOM"
record() {  # $1 = model dir, $2 = pid, $3 = app port; REC_U / REC_PW override the login ('' = none)
  node -e 'const fs=require("fs"); const [g,o,pid,port,u,pw]=process.argv.slice(1);
    const r=JSON.parse(fs.readFileSync(g,"utf8")); r.pid=+pid; r.appPort=+port;
    r.bootConfig.DatabaseUserName=u; r.bootConfig.DatabasePassword=pw; fs.writeFileSync(o, JSON.stringify(r,null,2));' \
    "$TOOLKIT/tests/wave2/fixtures/run-local/run-local.json" "$1/.mxcli/run-local.json" \
    "${2:-$APP_PID}" "${3:-8080}" "${REC_U-$DBU}" "${REC_PW-$PW}"
}
# No login or password file of this machine's may answer for the script.
unset PGUSER PGPASSWORD PGPASSFILE APPDATA; export HOME="$WORK/home"; mkdir -p "$HOME"
unset APP_PORT MXTK_APP_PORT_UNDER_TEST
mk() {  # $1 = project dir, $2 = kind (golden log), $3 = model dir relative to the project ('' = root)
  local P="$1" M="$1${3:+/$3}"
  mkdir -p "$P/bin" "$M/.mxcli" "$M/deployment/data/files"
  printf 'not a real model\n' > "$M/Fixture.mpr"
  cp "$TOOLKIT/project-bin/_common.sh" "$P/bin/"; cp "$SUT" "$P/bin/data-snapshot.sh"
  cp "$GOLD/runtime-log-$2.txt" "$M/.mxcli/runtime.log"
  echo seeded > "$M/deployment/data/files/a.bin"
  cat > "$P/bin/app-restart.sh" <<'SH'
#!/usr/bin/env bash
case "${1:-}" in
  --between) echo "app-restart between" >> "$CALLS"; rc=0; bash -c "$2" || rc=7
             env > "$CALLS.env"   # what the app would be started with
             exit "$rc" ;;
esac
exit 2
SH
  record "$M"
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
has "dumps the database the runtime log names, custom format" "$(calls)" "pg_dump -w -h 127.0.0.1 -p 5432 -d jreset_probe -Fc"
has "logs in as the run record says, with no PGPASSWORD" "$(calls)" "user=$DBU pw=unset"
S="$P/.claude/loop/data-snapshot"
[ -f "$S/db.dump" ] && [ -f "$S/files/a.bin" ] && grep -qx '\*' "$S/.gitignore" && ok "dump, uploaded files and a self-gitignore saved" || bad "snapshot contents" "$(ls -A "$S" 2>&1)"
has "status says kind, database and time" "$(ds "$P" status)" "postgresql '127.0.0.1:5432/jreset_probe', taken 2"
OUT="$(cd "$P" && CALLS="$CALLS" FAIL_DUMP=1 DUMP_TAG=two PATH="$FAKE:$PATH" bash bin/data-snapshot.sh snapshot 2>&1)"; RC=$?
[ "$RC" = 2 ] && grep -q 'DUMP one' "$S/db.dump" && ok "a failed dump exits 2 and keeps the previous snapshot" || bad "failed dump" "$RC $(cat "$S/db.dump" 2>&1)"

echo "-- PostgreSQL: restore"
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

echo "-- names libpq would read as another server or database"
odd() {  # $1 = label, $2 = name in the log line, $3 = expected text
  sed "s#name: '[^']*'#name: '$2'#" "$GOLD/runtime-log-postgresql.txt" > "$P/.mxcli/runtime.log"
  local out rc; out="$(ds "$P" snapshot)"; rc=$?
  [ "$rc" = 2 ] && [ ! -s "$CALLS" ] && ok "$1: exit 2, no database tool" || bad "$1" "rc=$rc $(calls)"
  has "$1: says why" "$out" "$3"
}
odd "empty host" ':5432/jreset_probe' "no host"
odd "empty database name" '127.0.0.1:5432/' "no database name"
odd "database name with =" '127.0.0.1:5432/host=db.example.invalid' "connection string"
odd "database name with ://" '127.0.0.1:5432/postgresql://db.example.invalid/x' "connection string"
cp "$GOLD/runtime-log-postgresql.txt" "$P/.mxcli/runtime.log"
printf '#!/usr/bin/env bash\necho "env=[${PGHOST:-}${PGHOSTADDR:-}${PGPORT:-}${PGDATABASE:-}${PGSERVICE:-}]" >> "$CALLS"\n' > "$WORK/envdump"
cp "$FAKE/pg_dump" "$WORK/pg_dump.keep"; sed -i.bak "2i bash '$WORK/envdump'" "$FAKE/pg_dump"; rm -f "$FAKE/pg_dump.bak"
echo seeded > "$D/a.bin"; : > "$CALLS"; (cd "$P" && CALLS="$CALLS" PGHOST=x PGHOSTADDR=x PGPORT=1 PGDATABASE=x PGSERVICE=x PATH="$FAKE:$PATH" bash bin/data-snapshot.sh snapshot >/dev/null 2>&1)
has "libpq's PG* location variables never reach the tools" "$(calls)" "env=[]"
cp "$WORK/pg_dump.keep" "$FAKE/pg_dump"

echo "-- the log alone is not enough: a live run --local app on the port under test"
untested() {  # $1 = label, $2 = expected text, rest = env assignments
  local label="$1" want="$2" out rc c; shift 2
  for c in snapshot restore; do
    echo changed > "$D/a.bin"; : > "$CALLS"
    out="$(cd "$P" && env CALLS="$CALLS" PATH="$FAKE:$PATH" "$@" bash bin/data-snapshot.sh $c 2>&1)"; rc=$?
    [ "$rc" = 2 ] && [ ! -s "$CALLS" ] && [ "$(cat "$D/a.bin")" = changed ] && ok "$label: $c exits 2, touches nothing" || bad "$label $c" "rc=$rc $out"
  done
  has "$label: says why" "$out" "$want"
}
rm "$P/.mxcli/run-local.json"
untested "no record (stale log)" "no run --local record"
record "$P" $$
untested "record whose pid is not a run" "stale"
record "$P" "" 8081
untested "record on another port (runner)" "under test is on port 8080" MXTK_APP_PORT_UNDER_TEST=8080
untested "record on another port (APP_PORT)" "under test is on port 8080" APP_PORT=8080
mkdir -p "$P/.claude/loop"; echo 'APP_PORT=8080' > "$P/.claude/loop/stack.env"
untested "record on another port (stack.env)" "under test is on port 8080"
record "$P"
OUT="$(ds "$P" restore)"; [ "$?" = 0 ] && ok "record on the port under test: restores" || bad "matching port" "$OUT"
rm "$P/.claude/loop/stack.env"

echo "-- where the PostgreSQL login comes from"
login() {  # $1 = label, $2 = expected "user=.. pw=..", rest = env assignments; runs snapshot and restore
  local label="$1" want="$2" out rc c; shift 2
  for c in snapshot restore; do
    echo seeded > "$D/a.bin"; : > "$CALLS"
    out="$(cd "$P" && env CALLS="$CALLS" PATH="$FAKE:$PATH" "$@" bash bin/data-snapshot.sh $c 2>&1)"; rc=$?
    [ "$rc" = 0 ] && grep -qF -- "$want" "$CALLS" && ok "$label: $c" || bad "$label: $c" "rc=$rc $(grep -o 'user=.*' "$CALLS" | head -1) $out"
  done
}
record "$P"
export TMPDIR="$WORK/tmp"; mkdir -p "$TMPDIR"
# pgpass escapes \ and : ; the expected line is built here with sed, apart from the script's way.
esc() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/:/\\:/g'; }
DBU="u:$RANDOM\\x"; PW="$PW:a\\b:\\"; record "$P"
LINE="127.0.0.1:5432:jreset_probe:$(esc "$DBU"):$(esc "$PW")"
login "the run record wins over the caller's" "user=$DBU pw=unset" PGUSER=other PGPASSWORD="x$PW" PGPASSFILE="$WORK/nope"
grep -qxF -- "$LINE" "$CALLS" && ok "the password file line, with \\ and : escaped" || bad "passfile line" "$(grep -A1 '^passfile' "$CALLS" | head -2)"
grep -q '^passfile .* -rw-------$' "$CALLS" && ok "the password file has mode 600" || bad "mode" "$(grep '^passfile' "$CALLS" | head -1)"
left() { ls -A "$TMPDIR" | grep -c 'data-snapshot' ; }
passpath() { sed -n 's/^passfile \(.*\) ..........$/\1/p' "$CALLS" | head -1; }
gone() {  # $1 = label, rest = env assignments; runs snapshot and restore
  local label="$1" c f; shift
  for c in snapshot restore; do
    : > "$CALLS"; (cd "$P" && env CALLS="$CALLS" PATH="$FAKE:$PATH" "$@" bash bin/data-snapshot.sh $c >/dev/null 2>&1)
    f="$(passpath)"
    if [ -z "$f" ] && [ "$c $label" = "restore after a failed dump" ]; then continue; fi
    [ -n "$f" ] && [ ! -e "$f" ] && [ "$(left)" = 0 ] && ok "password file removed $label: $c" || bad "password file $label: $c" "path=$f left=$(left)"
  done
}
gone "after success"
gone "after a failed reload" FAIL_PSQL=1
gone "after a refusal (open connection)" OTHER_CONNS=1
: > "$CALLS"; (cd "$P" && env CALLS="$CALLS" PATH="$FAKE:$PATH" FAIL_DUMP=1 bash bin/data-snapshot.sh snapshot >/dev/null 2>&1)
[ "$(left)" = 0 ] && ok "password file removed after a failed dump" || bad "failed dump left it" "$(ls "$TMPDIR")"
for sig in TERM INT; do
  : > "$CALLS"; rm -f "$CALLS.slow"; set -m
  (cd "$P" && CALLS="$CALLS" SLOW_DUMP=1 PATH="$FAKE:$PATH" exec bash bin/data-snapshot.sh snapshot >/dev/null 2>&1) & S_PID=$!
  set +m
  for _ in $(seq 1 100); do [ -f "$CALLS.slow" ] && break; sleep 0.1; done
  f="$(passpath)"; [ -n "$f" ] && [ -f "$f" ]; had=$?
  kill -$sig "$S_PID"; wait "$S_PID" 2>/dev/null
  [ "$had" = 0 ] && [ ! -e "$f" ] && ok "password file removed on $sig" || bad "password file on $sig" "had=$had path=$f"
done
: > "$CALLS"; rm -f "$CALLS.env"; ds "$P" restore >/dev/null
[ -s "$CALLS.env" ] && ! grep -qF -- "$PW" "$CALLS.env" && ! grep -qE '^(PGPASSWORD|PGPASSFILE)=' "$CALLS.env" \
  && ok "the app is restarted with no password in its environment" || bad "password in the restart environment" "$(grep -E '^(PG|MXTK)' "$CALLS.env")"
REC_U="" REC_PW="" record "$P"
login "nothing in the record: the caller's PGPASSWORD" "user=caller pw=$PW" PGUSER=caller PGPASSWORD="$PW"
: > "$HOME/.pgpass"
login "nothing else: left to ~/.pgpass" "user=unset pw=unset"
rm "$HOME/.pgpass"; : > "$WORK/passfile"
login "nothing else: left to PGPASSFILE" "user=unset pw=unset" PGPASSFILE="$WORK/passfile"
for c in snapshot restore; do
  : > "$CALLS"; OUT="$(ds "$P" $c)"; RC=$?
  [ "$RC" = 2 ] && [ ! -s "$CALLS" ] && ok "no password anywhere: $c exits 2, no tool, no restart" || bad "no password $c" "rc=$RC $(calls)"
done
has "no password: says so" "$OUT" "no database password"
has "no password: names where to set it" "$OUT" "PGPASSWORD"
has "no password: names the password file" "$OUT" ".pgpass"
record "$P"

echo "-- out of shared memory names the setting"
refused "too many tables for one transaction" "max_locks_per_transaction" FAIL_PSQL=1 PSQL_ERR="psql: ERROR:  out of shared memory"
has "the server's own error is still shown" "$(cd "$P" && CALLS="$CALLS" FAIL_PSQL=1 PSQL_ERR="ERROR:  out of shared memory" PATH="$FAKE:$PATH" bash bin/data-snapshot.sh restore 2>&1)" "ERROR:  out of shared memory"
: > "$CALLS"
case "$(cd "$P" && CALLS="$CALLS" FAIL_PSQL=1 PSQL_ERR="ERROR:  other" PATH="$FAKE:$PATH" bash bin/data-snapshot.sh restore 2>&1)" in
  *max_locks*) bad "another failure names max_locks_per_transaction" ;; *) ok "another failure does not mention it" ;; esac

# A PATH holding only the basic tools: the PostgreSQL client tools are absent.
BARE="$WORK/bare"; mkdir -p "$BARE"
for t in bash sh env dirname basename sed grep tail head tr cat mkdir rm mv cp date readlink ls awk find uname sort cut wc pwd; do
  w="$(command -v "$t" 2>/dev/null)" && ln -s "$w" "$BARE/$t" 2>/dev/null
done
OUT="$(cd "$P" && PATH="$BARE" bash bin/data-snapshot.sh restore 2>&1)"; RC=$?
if [ "$RC" = 2 ]; then has "missing client tools: exit 2, names the tool" "$OUT" "pg_dump not found"; else bad "missing tools" "rc=$RC $OUT"; fi

echo "-- restore goes through app-restart.sh --between"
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

echo "-- HSQLDB"
H="$WORK/hs"; mk "$H" hsqldb
DB="$H/deployment/data/database/hsqldb/themeprobe"; mkdir -p "$DB"; echo seeded > "$DB/themeprobe.script"
OUT="$(ds "$H" snapshot)"; RC=$?
[ "$RC" = 0 ] && ok "snapshot exits 0" || bad "hsqldb snapshot" "$OUT"
echo changed > "$DB/themeprobe.script"; echo x > "$DB/themeprobe.log"
OUT="$(ds "$H" restore)"; RC=$?
[ "$RC" = 0 ] && [ "$(cat "$DB/themeprobe.script")" = seeded ] && [ ! -e "$DB/themeprobe.log" ] && [ ! -e "$DB.mxtk-old" ] \
  && ok "restore brings the files back, later log gone" || bad "hsqldb restore" "$OUT"
grep -qE '^(pg_|psql)' "$CALLS" && bad "hsqldb ran a PostgreSQL tool" "$(calls)" || ok "no PostgreSQL tool involved"
echo changed > "$DB/themeprobe.script"; : > "$DB/themeprobe.lck"
OUT="$(ds "$H" restore)"; RC=$?
[ "$RC" = 2 ] && [ "$(cat "$DB/themeprobe.script")" = changed ] && ok "an open database (lock file) is refused" || bad "lock" "rc=$RC $OUT"
rm "$DB/themeprobe.lck"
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
  printf '#!/usr/bin/env bash\necho "$MXTK_APP_PORT_UNDER_TEST" > port; exit 2\n' > "$R/bin/data-snapshot.sh"
  jr --restore-data >/dev/null
  [ "$(cat "$R/port" 2>/dev/null)" = 1 ] && ok "the runner passes the port under test to the script" || bad "port passed" "$(cat "$R/port" 2>&1)"
  rm "$R/port"; OUT="$(cd "$R" && APP_URL=http://app.example.test APP_PORT=1 TEST_USER=demo TEST_PASS=demo APP_PROBE=0 timeout 60 node tests/e2e/journey-runner.js J1.journey.json --restore-data 2>&1)"; RC=$?
  [ "$RC" = 2 ] && [ ! -e "$R/port" ] && ok "an app under test on another host: nothing restored" || bad "remote app" "rc=$RC $(tail -3 <<<"$OUT")"
  rm "$R/bin/data-snapshot.sh"
  has "no instrument installed is refused, not skipped" "$(jr --restore-data)" "not installed"
else
  echo "  skip — node not installed"
fi

echo "SCORE: $PASS/$((PASS+FAIL))"
[ "$FAIL" -eq 0 ]
