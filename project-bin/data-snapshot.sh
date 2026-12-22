#!/usr/bin/env bash
# data-snapshot.sh — save THIS project's local test data once, put it back before a journey run.
#
#   ./bin/data-snapshot.sh snapshot   after seeding: save the database and the uploaded files
#   ./bin/data-snapshot.sh restore    bring them back (journey-runner.js --restore-data runs this)
#   ./bin/data-snapshot.sh status     what is saved, and when
#
# Exit codes: 0 done · 2 refused or failed. Never a silent skip: no snapshot, an unknown database
# kind, a missing tool or a non-local server all exit 2 and name the reason.
#
# WHICH DATABASE: the one the app last connected to, read from the runtime's own line in
# .mxcli/runtime.log (`run --local`): "ConnectionBus: Database: PostgreSQL ..., name:
# 'host:port/db'" or "... HSQL Database Engine ..., name: 'db'". Nothing is guessed from settings.
# The log can be left over from an earlier run, so snapshot and restore also need a LIVE run --local
# record on the port under test (APP_PORT, else .claude/loop/stack.env): Studio Pro and Docker apps
# are refused.
#   PostgreSQL  pg_dump -Fc, then drop-and-reload of schema public in ONE transaction (a failure
#               leaves the database as it was). Login: the one the running app uses (bootConfig in
#               .mxcli/run-local.json), else your PGUSER / PGPASSWORD / PGPASSFILE / ~/.pgpass, else
#               refused.
#               Only localhost / 127.0.0.1 / [::1], or the host MXTK_DB_ALLOW_HOST names exactly.
#   HSQLDB      a cold copy of deployment/data/database/hsqldb/<db>/.
# Uploaded files (deployment/data/files) go with either, so a restored FileDocument has its content.
#
# THE APP IS STOPPED for restore (and for an HSQLDB snapshot) and started again, through
# app-restart.sh --between, so only the process run --local recorded for this project is touched.
# A restore under a live runtime is not safe: it holds reserved object-id blocks and cached objects,
# so ids get reissued after the next boot. A PostgreSQL restore also refuses while anything else is
# still connected to the database.
#
# The snapshot is <project>/.claude/loop/data-snapshot/ (self-gitignored: it is a copy of your data).
# Take it again after a model change that reshapes data. Bash 3.2 / Git Bash / macOS / Linux.
set -uo pipefail

. "$(dirname "$0")/_common.sh"

die() { echo "✗ data-snapshot: $1" >&2; shift; for l in "$@"; do echo "  $l" >&2; done; exit 2; }

CMD="${1:-}"
case "$CMD" in
  snapshot|restore|status|_take|_apply) ;;
  *) echo "usage: $0 snapshot | restore | status" >&2; exit 2 ;;
esac

PASSF=""; RTMP=""   # removed however this run ends
trap 'rm -f "$PASSF"; [ -z "$RTMP" ] || rm -rf "$RTMP"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
SNAP="$PROJECT_ROOT/.claude/loop/data-snapshot"
TAKE="  → seed the data, start the app, then: ./bin/data-snapshot.sh snapshot"
meta() { sed -n "s/^$1=//p" "$SNAP/meta" 2>/dev/null | head -1; }

if [ "$CMD" = status ]; then
  [ -f "$SNAP/meta" ] || die "no snapshot at ${SNAP#"$PROJECT_ROOT"/}" "$TAKE"
  echo "snapshot: $(meta kind) '$(meta name)', taken $(meta taken)"; exit 0
fi
# Before anything is stopped: a restore with nothing to restore touches nothing.
case "$CMD" in restore|_apply) [ -f "$SNAP/meta" ] || die "no snapshot at ${SNAP#"$PROJECT_ROOT"/}" "$TAKE" ;; esac

MPR="$(find_mpr)" || exit 2
MPR_DIR="$(cd "$(dirname "$MPR")" && pwd)"
if [ -L "$MPR" ]; then   # two-tree checkout: a root symlink to app/X.mpr; mxcli writes beside the target
  _t="$(readlink "$MPR")"; case "$_t" in /*) ;; *) _t="$MPR_DIR/$_t" ;; esac
  _td="$(cd "$(dirname "$_t")" && pwd)"
  [ -f "$_td/.mxcli/runtime.log" ] && MPR_DIR="$_td"
fi

# ── Which database ───────────────────────────────────────────────────────────
LOG="$MPR_DIR/.mxcli/runtime.log"
[ -f "$LOG" ] || die "no $LOG — the database is read from the run --local runtime log." \
  "→ Start the app with: ./mxcli run --local -p $(basename "$MPR")   (Studio Pro / Docker are not supported)"
LINE="$(grep 'ConnectionBus: Database: ' "$LOG" | tail -1 | tr -d '\r')"
NAME="$(sed -n "s/.*, name: '\([^']*\)'.*/\1/p" <<<"$LINE")"
case "$LINE" in
  *"ConnectionBus: Database: PostgreSQL "*) KIND=postgresql ;;
  *"ConnectionBus: Database: HSQL Database Engine "*) KIND=hsqldb ;;
  "") die "$LOG has no 'ConnectionBus: Database:' line — has the app booted with this log?" ;;
  *) die "unsupported database: ${LINE#*ConnectionBus: Database: }" "Only PostgreSQL and HSQLDB are handled." ;;
esac
[ -n "$NAME" ] || die "cannot read the database name from: $LINE"
FILES="$MPR_DIR/deployment/data/files"

case "$KIND" in
  postgresql)
    HOSTPORT="${NAME%%/*}"; DB="${NAME#*/}"; HOST="${HOSTPORT%:*}"; PORT="${HOSTPORT##*:}"
    case "$NAME" in */*) ;; *) die "expected host:port/database, got '$NAME'" ;; esac
    case "$PORT" in ''|*[!0-9]*) die "expected host:port/database, got '$NAME'" ;; esac
    HOST="${HOST#[}"; HOST="${HOST%]}"
    # libpq would fill an empty host or database from its own defaults, and reads a -d holding "=" or
    # "://" as a connection string that overrides -h: either way another database than the one checked.
    [ -n "$HOST" ] || die "no host in '$NAME' — not guessing one."
    [ -n "$DB" ] || die "no database name in '$NAME' — not guessing one."
    case "$DB" in *=*|*://*) die "database name '$DB' reads as a connection string — refused." ;; esac
    case "$HOST" in
      localhost|127.0.0.1|::1) ;;
      *) [ "${MXTK_DB_ALLOW_HOST:-}" = "$HOST" ] || die "refusing database server '$HOST': local test data only." \
           "→ MXTK_DB_ALLOW_HOST=$HOST names it, if it really is a throwaway database." ;;
    esac
    for t in pg_dump pg_restore psql; do
      command -v "$t" >/dev/null 2>&1 || die "$t not found on PATH (PostgreSQL client tools)."
    done
    unset PGHOST PGHOSTADDR PGPORT PGDATABASE PGSERVICE   # only the checked -h -p -d decide
    export PGCONNECT_TIMEOUT=10
    CONN=(-w -h "$HOST" -p "$PORT" -d "$DB")
    ;;
  hsqldb)
    case "$NAME" in *[/\\]*|.|..) die "unexpected HSQLDB database name '$NAME'" ;; esac
    HDIR="$MPR_DIR/deployment/data/database/hsqldb/$NAME"
    ;;
esac

if [ "$CMD" = restore ] || [ "$CMD" = _apply ]; then
  [ "$(meta kind) $(meta name)" = "$KIND $NAME" ] || die \
    "the snapshot is of $(meta kind) '$(meta name)', the app now uses $KIND '$NAME' — not restoring." "$TAKE"
fi

# The runtime log outlives the run that wrote it: without a live run --local app it may name the
# database of an app nobody is testing (Docker, Studio Pro). Required before anything is read or
# written; _take / _apply skip it, they run while app-restart.sh has that app stopped.
require_tested_app() {
  local rec="$MPR_DIR/.mxcli/run-local.json" pid port want
  local start="→ Start the app under test with: ./mxcli run --local -p $(basename "$MPR")   (Studio Pro / Docker are not supported)"
  [ -f "$rec" ] || die "no run --local record ($rec) — the app is not running under run --local." "$start"
  pid="$(sed -n 's/.*"pid": *\([0-9][0-9]*\).*/\1/p' "$rec" | head -1)"
  port="$(sed -n 's/.*"appPort": *\([0-9][0-9]*\).*/\1/p' "$rec" | head -1)"
  command -v mxtk_pid_is_mxcli_run >/dev/null 2>&1 || die "bin/_common.sh is too old (no mxtk_pid_is_mxcli_run)." \
    "→ <toolkit>/bin/sync-project.sh $PROJECT_ROOT"
  [ -n "$pid" ] && mxtk_pid_is_mxcli_run "$pid" || die "the run --local record is stale: pid ${pid:-?} is not a running mxcli run." "$start"
  want="${MXTK_APP_PORT_UNDER_TEST:-${APP_PORT:-}}"
  [ -n "$want" ] || want="$(sed -n 's/^APP_PORT=//p' "$PROJECT_ROOT/.claude/loop/stack.env" 2>/dev/null | head -1 | tr -d '\r"')"
  [ -z "$want" ] || [ "$port" = "$want" ] || die \
    "the run --local app is on port ${port:-?}, but the app under test is on port $want — not touching its data." "$start"
}
through_restart() {  # $1 = _take | _apply
  local ar; ar="$(dirname "$SELF")/app-restart.sh"
  [ -f "$ar" ] && grep -q -- '--between)' "$ar" || die "bin/app-restart.sh is missing or too old (no --between)." \
    "→ <toolkit>/bin/sync-project.sh $PROJECT_ROOT"
  MXTK_SNAPSHOT_SELF="$SELF" bash "$ar" --between "bash \"\$MXTK_SNAPSHOT_SELF\" $1"   # any path, no quoting
  local rc=$?
  [ "$rc" = 0 ] && return 0
  die "app-restart.sh exited $rc (7 = the data step itself failed; see the lines above)."
}
hsqldb_closed() {
  local f; for f in "$HDIR"/*.lck; do
    [ -e "$f" ] && die "HSQLDB '$NAME' is open ($f exists) — stop the app that holds it (Studio Pro?) first."
  done
  return 0
}

# PostgreSQL login, read while the app still runs (mxcli removes the record when it stops): what
# the running app connects with, else the caller's own PGPASSWORD, PGPASSFILE or ~/.pgpass.
# A password taken from the record goes to the pg tools in a private password file (mode 600,
# removed when this script ends), never in an environment variable: app-restart starts mxcli from
# this environment, and every child of it would see the password.
boot_config() {  # $1 = key under bootConfig in the run record; empty when absent or no node
  command -v node >/dev/null 2>&1 || return 0
  node -e 'try { const r = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    process.stdout.write(String((r.bootConfig || {})[process.argv[2]] || "")); } catch (e) {}' \
    "$MPR_DIR/.mxcli/run-local.json" "$1"
}
pgpass_field() { local v="${1//\\/\\\\}"; printf '%s' "${v//:/\\:}"; }   # pgpass escapes \ and :
resolve_login() {
  local u pw file="${PGPASSFILE:-$HOME/.pgpass}"
  [ -n "${PGPASSFILE:-}" ] || [ -z "${APPDATA:-}" ] || [ -f "$file" ] || file="$APPDATA/postgresql/pgpass.conf"
  u="$(boot_config DatabaseUserName)"; pw="$(boot_config DatabasePassword)"
  u="${u:-${PGUSER:-}}"
  unset MXTK_SNAPSHOT_PASSFILE
  export MXTK_SNAPSHOT_DBUSER="$u"
  if [ -z "$pw" ]; then   # the caller's own login: libpq reads it as it always does
    [ -n "${PGPASSWORD:-}" ] || [ -f "$file" ] || die "no database password: none in the run record, PGPASSWORD is unset and there is no $file." \
      "→ Export PGPASSWORD (and PGUSER), or add a line host:port:database:user:password to ~/.pgpass (mode 600)."
    return 0
  fi
  PASSF="$(mktemp "${TMPDIR:-/tmp}/data-snapshot-pass.XXXXXX")" || die "mktemp failed"
  chmod 600 "$PASSF" || die "cannot restrict $PASSF"
  printf '%s:%s:%s:%s:%s\n' "$(pgpass_field "$HOST")" "$PORT" "$(pgpass_field "$DB")" \
    "$(pgpass_field "${u:-*}")" "$(pgpass_field "$pw")" > "$PASSF" || die "cannot write $PASSF"
  export MXTK_SNAPSHOT_PASSFILE="$PASSF"   # the path only, for the _take / _apply run
}
use_login() {
  [ -z "${MXTK_SNAPSHOT_DBUSER:-}" ] || export PGUSER="$MXTK_SNAPSHOT_DBUSER"
  if [ -n "${MXTK_SNAPSHOT_PASSFILE:-}" ]; then
    export PGPASSFILE="$MXTK_SNAPSHOT_PASSFILE"
    unset PGPASSWORD   # libpq would prefer it over the file
  fi
}

take() {
  [ "$KIND" != postgresql ] || use_login
  local tmp="$SNAP.new"
  rm -rf "$tmp"; mkdir -p "$tmp" || die "cannot create $tmp"
  printf '*\n' > "$tmp/.gitignore"
  if [ "$KIND" = postgresql ]; then
    pg_dump "${CONN[@]}" -Fc -f "$tmp/db.dump" || { rm -rf "$tmp"; die "pg_dump failed — the previous snapshot, if any, is kept." \
      "→ Login refused? It comes from the run record, else PGUSER / PGPASSWORD, else ~/.pgpass."; }
  else
    hsqldb_closed
    [ -d "$HDIR" ] || { rm -rf "$tmp"; die "no HSQLDB data at $HDIR"; }
    cp -Rp "$HDIR" "$tmp/hsqldb" || { rm -rf "$tmp"; die "could not copy $HDIR"; }
  fi
  if [ -d "$FILES" ]; then cp -Rp "$FILES" "$tmp/files" || { rm -rf "$tmp"; die "could not copy $FILES"; }; fi
  printf 'kind=%s\nname=%s\ntaken=%s\n' "$KIND" "$NAME" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$tmp/meta"
  rm -rf "$SNAP"; mv "$tmp" "$SNAP" || die "could not move the snapshot into $SNAP"
  echo "✓ data-snapshot: saved $KIND '$NAME' to ${SNAP#"$PROJECT_ROOT"/}"
}

# swap <saved dir> <live dir> — the live dir is moved aside first and put back if the copy fails.
swap() {
  local old="$2.mxtk-old"
  rm -rf "$old"; mkdir -p "$(dirname "$2")"
  [ ! -e "$2" ] || mv "$2" "$old" || return 1
  if cp -Rp "$1" "$2"; then rm -rf "$old"; return 0; fi
  rm -rf "$2"; [ ! -e "$old" ] || mv "$old" "$2"; return 1
}

apply() {
  [ "$KIND" != postgresql ] || use_login
  if [ "$KIND" = postgresql ]; then
    local n="" i
    for i in 1 2 3 4 5 6 7 8 9 10; do
      n="$(psql "${CONN[@]}" -X -q -At -c "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND backend_type = 'client backend' AND pid <> pg_backend_pid()")" \
        || die "cannot query the database (psql) — nothing was changed." \
          "→ Login refused? It comes from the run record, else PGUSER / PGPASSWORD, else ~/.pgpass."
      [ "$n" = 0 ] && break; sleep 1
    done
    [ "$n" = 0 ] || die "$n other connection(s) to '$DB' — an app is still using it (Studio Pro? another run?). Nothing was changed."
    RTMP="$(mktemp -d "${TMPDIR:-/tmp}/data-snapshot.XXXXXX")" || die "mktemp failed"
    cat > "$RTMP/drop.sql" <<'SQL'
SET client_min_messages = warning;
DO $$ DECLARE r record; BEGIN
  FOR r IN SELECT c.relname, c.relkind FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE n.nspname = 'public' AND c.relkind IN ('r','p','v','m','S')
           ORDER BY (c.relkind = 'S') LOOP   -- sequences last: a table's own (identity) one cannot go first
    EXECUTE format('DROP %s IF EXISTS public.%I CASCADE', CASE r.relkind WHEN 'v' THEN 'VIEW'
      WHEN 'm' THEN 'MATERIALIZED VIEW' WHEN 'S' THEN 'SEQUENCE' ELSE 'TABLE' END, r.relname);
  END LOOP;
END $$;
SQL
    # Written to a file first: a half-read dump must not be piped into a transaction that commits.
    pg_restore --no-owner --no-privileges --no-comments -f "$RTMP/restore.sql" "$SNAP/db.dump" \
      || die "pg_restore could not read the snapshot — nothing was changed."
    if ! psql "${CONN[@]}" -X -q -o /dev/null -v ON_ERROR_STOP=1 --single-transaction -f "$RTMP/drop.sql" -f "$RTMP/restore.sql" 2>"$RTMP/err"; then
      cat "$RTMP/err" >&2
      if grep -q 'out of shared memory' "$RTMP/err"; then
        die "the restore failed and was rolled back — the database is unchanged." \
          "→ Too many tables for one transaction: raise max_locks_per_transaction (postgresql.conf," \
          "  default 64; try 256), restart PostgreSQL, and restore again."
      fi
      die "the restore failed and was rolled back — the database is unchanged."
    fi
  else
    hsqldb_closed
    [ -d "$SNAP/hsqldb" ] || die "the snapshot holds no hsqldb directory."
    swap "$SNAP/hsqldb" "$HDIR" || die "could not copy the HSQLDB files — the previous data was put back."
  fi
  if [ -d "$SNAP/files" ]; then swap "$SNAP/files" "$FILES" || die "database restored, but the uploaded files could not be copied."; fi
  echo "✓ data-snapshot: restored $KIND '$NAME' (taken $(meta taken))"
}

case "$CMD" in
  snapshot) require_tested_app; [ "$KIND" != postgresql ] || resolve_login; if [ "$KIND" = hsqldb ]; then through_restart _take; else take; fi ;;
  restore)  require_tested_app; [ "$KIND" != postgresql ] || resolve_login; through_restart _apply ;;
  _take)    take ;;
  _apply)   apply ;;
esac
