#!/usr/bin/env bash
# test-exec-watch-truth.sh — exec.sh's post-exec watch line reads what the watcher DID.
#
# usage: bash tests/wave2/test-exec-watch-truth.sh [path-to-exec.sh]
#
# WHY (probe 2026-12-21, mxcli v0.33.1, one small app, `run --local --watch --detach`): a
# microflow created / dropped / dropped-and-recreated hot-applied in 3-5 s and served its NEW
# body, and an entity restarted the runtime by itself in 31-38 s — while exec.sh's static table
# said "restart needed" for both, i.e. a needless 44 s restart for the first and a second restart
# on top of the watcher's for the second. Now, with a live detached watcher recorded in
# .mxcli/run-state.json, exec.sh asks `mxcli run wait` and prints that. Advisory: never the exit code.
#
# Golden input: tests/wave2/fixtures/run-wait/ — verbatim captures of run-state.json and of
# `run wait` (reload, restart, failed, timeout). The stub mxcli below only replays them.
# Nothing here touches a real .mpr, mxcli, mxbuild or app.
set -uo pipefail
TOOLKIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUBJECT="${1:-$TOOLKIT/project-bin/exec.sh}"
case "$SUBJECT" in /*) ;; *) SUBJECT="$PWD/$SUBJECT" ;; esac
FX="$TOOLKIT/tests/wave2/fixtures/run-wait"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/watchtruth.XXXXXX")" || exit 2
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 — missing '$3' in: $(printf '%s' "$2" | tail -6)" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1 — unexpected '$3'" ;; *) ok "$1" ;; esac; }
echo "== subject: $SUBJECT"

P="$WORK/proj"
mkdir -p "$P/bin" "$P/mprcontents" "$P/mdlsource" "$P/.mxcli"
printf 'not a real model\n' > "$P/Fixture.mpr"; printf 'bson\n' > "$P/mprcontents/a.mxunit"
cp "$TOOLKIT/project-bin/_common.sh" "$TOOLKIT/project-bin/restore-mpr.sh" "$P/bin/"; cp "$SUBJECT" "$P/bin/exec.sh"
cat > "$P/bin/snapshot-mpr.sh" <<'SNAP'
#!/usr/bin/env bash
set -e
cd "$(dirname "$0")/.."
D=".mpr-snapshots/$(date +%Y%m%d-%H%M%S)-$$"; mkdir -p "$D"; cp Fixture.mpr "$D/"; cp -r mprcontents "$D/"
echo "Snapshot saved: $D"
SNAP
cat > "$P/mxcli" <<'MXCLI'
#!/usr/bin/env bash
[ -n "${MXCLI_LOG:-}" ] && echo "$*" >> "$MXCLI_LOG"
case "${1:-}" in
  check) exit 0 ;;
  exec) echo "fake mxcli exec"; exit 0 ;;
  run) [ "${2:-}" = wait ] && { cat "$WAIT_FIXTURE"; case "$WAIT_FIXTURE" in *failed*) exit 1 ;; *timeout*) exit 2 ;; esac; } ;;
esac
exit 0
MXCLI
chmod +x "$P/bin/"*.sh "$P/mxcli"
( cd "$P" && git init -q . && printf '.mpr-snapshots/\ndocs/\n.claude/\n.mxcli/\n' > .gitignore && git add -A \
  && git -c user.email=t@t -c user.name=t commit -qm fixture ) >/dev/null 2>&1
cat > "$WORK/mxbuild" <<'MXB'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in --write-errors=*) printf '{"problems":[]}' > "${a#--write-errors=}" ;; esac; done
exit 0
MXB
chmod +x "$WORK/mxbuild"
# The captured run-state.json, with a pid that is alive (this test's own).
sed -e "s/^  \"pid\": [0-9]*/  \"pid\": $$/" "$FX/run-state.json" > "$P/.mxcli/run-state.json"

MF='drop microflow M.F;\ncreate microflow M.F () returns string as $r begin declare $r string = '"'x'"'; return $r; end;\n'
printf "$MF" > "$P/mdlsource/mf.mdl"
printf 'create persistent entity M.E (Name: string(50));\n' > "$P/mdlsource/ent.mdl"
printf 'create or replace page M.P (Title: '"'t'"', Layout: M.L) { dynamictext t1 (Content: '"'x'"') };\n' > "$P/mdlsource/page.mdl"
printf 'grant M.R on M.E (create, delete);\n' > "$P/mdlsource/grant.mdl"
( cd "$P" && git add mdlsource && git -c user.email=t@t -c user.name=t commit -qm s ) >/dev/null 2>&1
run() {  # $1 = wait fixture, $2 = script, rest env
  local fx="$1" sc="$2"; shift 2
  ( cd "$P" && env "$@" WAIT_FIXTURE="$FX/$fx" SKIP_BASELINE=1 SP_RESTART=0 MXTK_NO_INSTALL=1 MXTK_NO_SCORE=1 \
      MXBUILD_PATH="$WORK/mxbuild" ./bin/exec.sh "$sc" ) 2>&1
}

echo "-- microflow-only change, watcher reloaded it"
OUT="$(run wait-reload.txt mdlsource/mf.mdl X=1)"
has "line carries the watcher's own words" "$OUT" "→ Watch: build #3 via reload in 4.5s — no restart needed for this microflow change"
hasnt "no restart advice" "$OUT" "→ Watch: restart needed"
hasnt "no app-restart.sh prompt" "$OUT" "app-restart.sh"

echo "-- microflow create through exec.sh, captured right after it"
OUT="$(run wait-reload-microflow-create.txt mdlsource/mf.mdl X=1)"
has "the captured line drives the verdict" "$OUT" "→ Watch: build #2 via reload in 4.1s — no restart needed for this microflow change"

echo "-- entity change, watcher restarted the runtime itself"
OUT="$(run wait-restart.txt mdlsource/ent.mdl X=1)"
has "says the watcher already restarted" "$OUT" "→ Watch: the watcher already restarted the runtime for this: build #7 via restart in 31.2s"
has "forbids a second restart" "$OUT" "Do not run app-restart.sh on top of it"
hasnt "no 'restart needed'" "$OUT" "restart needed"

echo "-- a class the table keeps (grant): reload reported, advice stays, with the watcher's words"
OUT="$(run wait-reload.txt mdlsource/grant.mdl X=1)"
has "restart still advised" "$OUT" "→ Watch: restart needed:"
has "watcher's report appended" "$OUT" "[watcher reports build #3 via reload in 4.5s;"

echo "-- page edit: the classic line, plus what the watcher did"
OUT="$(run wait-reload.txt mdlsource/page.mdl X=1)"
has "keeps the contract string" "$OUT" "→ Watch: watch can apply this — build #3 via reload in 4.5s"

echo "-- the watcher failed to build"
OUT="$(run wait-failed.txt mdlsource/page.mdl X=1)"; RC=$?
has "says it could not apply, names the CE" "$OUT" "the watcher could NOT apply this"
has "  with the verbatim error" "$OUT" "[CE0570] The URL 'hotpg'"
has "  gate result untouched (verdict applied)" "$OUT" "MXTK-RESULT exec verdict=applied"

echo "-- timeout, no record, dead pid, opt-out: the static table speaks"
OUT="$(run wait-timeout.txt mdlsource/mf.mdl X=1)"
has "timeout → static restart advice" "$OUT" "→ Watch: restart needed: microflow dropped"
OUT="$(run wait-reload.txt mdlsource/mf.mdl MXTK_WATCH_WAIT=0)"
has "MXTK_WATCH_WAIT=0 → static table, wait never asked" "$OUT" "→ Watch: restart needed: microflow dropped"
sed -i 's/"pid": [0-9]*/"pid": 999999/' "$P/.mxcli/run-state.json"
OUT="$(run wait-reload.txt mdlsource/mf.mdl X=1)"
has "dead watcher pid → static table" "$OUT" "→ Watch: restart needed: microflow dropped"
rm -f "$P/.mxcli/run-state.json"
OUT="$(run wait-reload.txt mdlsource/mf.mdl X=1)"
has "no run-state.json → static table" "$OUT" "→ Watch: restart needed: microflow dropped"

echo "-- #1004: wait is bounded by timeout(1) at N+5 and defaults to 45 s"
mkdir -p "$WORK/fb"
cat > "$WORK/fb/timeout" <<'TO'
#!/usr/bin/env bash
echo "timeout $*" >> "$TO_LOG"; shift; exec "$@"
TO
chmod +x "$WORK/fb/timeout"
# the earlier cases removed the record and killed its pid: restore the captured live one
sed -e "s/^  \"pid\": [0-9]*/  \"pid\": $$/" "$FX/run-state.json" > "$P/.mxcli/run-state.json"
: > "$WORK/to.log"
OUT="$(run wait-reload.txt mdlsource/mf.mdl TO_LOG="$WORK/to.log" PATH="$WORK/fb:$PATH")"
has "default bound is 45 s inside a 50 s timeout wrapper" "$(cat "$WORK/to.log")" "timeout 50 "
has "  and mxcli's own --timeout 45s is still passed" "$(cat "$WORK/to.log")" "--timeout 45s"
: > "$WORK/to.log"
OUT="$(run wait-reload.txt mdlsource/mf.mdl TO_LOG="$WORK/to.log" PATH="$WORK/fb:$PATH" MXTK_WATCH_WAIT=20)"
has "MXTK_WATCH_WAIT=20 → timeout 25 and --timeout 20s" "$(cat "$WORK/to.log")" "timeout 25 "

echo "-- #1004: an unverified gate never waits for the watcher"
: > "$WORK/mx.log"
OUT="$( cd "$P" && env MXCLI_LOG="$WORK/mx.log" WAIT_FIXTURE="$FX/wait-reload.txt" ALLOW_UNVERIFIED=1 SKIP_BASELINE=1 SP_RESTART=0 MXTK_NO_INSTALL=1 MXTK_NO_SCORE=1 MXBUILD_PATH="$WORK/no-such-mxbuild" ./bin/exec.sh mdlsource/mf.mdl 2>&1 )"
has "[setup] the run reached the unverified verdict" "$OUT" "verdict=applied-unverified"
hasnt "no run wait on the unverified path" "$(cat "$WORK/mx.log")" "run wait"
OUT="$(run wait-reload.txt mdlsource/mf.mdl MXCLI_LOG="$WORK/mx.log")"
has "[control] a passing gate does ask" "$(cat "$WORK/mx.log")" "run wait"

echo ""
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
