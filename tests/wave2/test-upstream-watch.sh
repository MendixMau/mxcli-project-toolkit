#!/usr/bin/env bash
# usage: bash tests/wave2/test-upstream-watch.sh [path-to-bin/upstream-watch.sh]
#
# Fixture for bin/upstream-watch.sh (+ bin/lib/upstream-watch.py): no change -> no write; new
# release -> update; a closed watch row -> listed as NEW; a probe found in release notes ->
# listed; unreadable release list -> exit 2 and no write; closed tracker -> reopened by PATCH.
#
# GOLDEN INPUT, honestly labelled (CLAUDE.md "Shipping an instrument", rule 1): the release
# fixtures under fixtures/upstream-watch/releases-*.json carry REAL release-note text taken from
# upstream's CHANGELOG.md (v0.38.0, v0.37.0 verbatim; v0.32.0 cut to its headline and the
# --reuse-build bullet), wrapped in the documented shape of `gh api repos/mendixlabs/mxcli/releases`.
# The builder's session could not reach api.github.com for that repo, so the wrapper keys
# (tag_name, body, draft, html_url, ...) and issue-*.json are hand-shaped, NOT captured. PENDING:
# PENDING capture from the first PR CI run (the workflow's `capture` job prints the raw JSON between BEGIN/END markers): replace the hand-shaped files with it.

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUT="${1:-$HERE/../../bin/upstream-watch.sh}"
[ -f "$SUT" ] || { echo "SKIP: subject not found at $SUT"; echo "SCORE: 0/0 — nothing to test"; exit 0; }
SUT="$(cd "$(dirname "$SUT")" && pwd)/$(basename "$SUT")"
. "$(cd "$(dirname "$SUT")" && pwd)/lib/portable.sh"
require_py

FX="$HERE/fixtures/upstream-watch"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
has() { grep -qF -- "$2" <<<"$1"; }   # here-string, never a pipe into grep -q

export FX MXTK_GH="$FX/gh-stub.sh" GH_LOG="$T/log"
TITLE="mxcli upstream watch: awaited items and new releases"

# tracker JSON holding $1 (body file) with state $2; a PR with the same title must be ignored
mk_tracker() {
  "$PY" -I -c '
import json,sys
b=open(sys.argv[1]).read() if sys.argv[1] != "-" else ""
print(json.dumps([{"number":7,"title":sys.argv[3],"state":"open","body":"pr","pull_request":{}},
                  {"number":5,"title":sys.argv[3],"state":sys.argv[2],"body":b}]))' "$1" "$2" "$TITLE" > "$T/tracker.json"
}
run() {  # run <releases-file> <closed-numbers>; sets OUT, RC; clears the write log
  : > "$GH_LOG"; rm -f "$GH_LOG.body"
  OUT="$(FX_RELEASES="$FX/$1" FX_TRACKER="$T/tracker.json" FX_CLOSED="$2" "$SUT" --repo MendixMau/example --watch "$FX/watch.tsv" 2>&1)"; RC=$?
}
wrote() { grep -q "^WRITE" "$GH_LOG"; }

echo "case 1: no tracking issue yet -> opens one with the baseline"
echo '[]' > "$T/tracker.json"
run releases-v0.38.0.json "9001"
BODY1="$T/body1"; cp "$GH_LOG.body" "$BODY1" 2>/dev/null
if [ "$RC" = 0 ] && wrote && grep -q "issues -f title\|/issues " "$GH_LOG"; then ok "created"; else bad "created (rc=$RC) $(cat "$GH_LOG")"; fi
B="$(cat "$BODY1" 2>/dev/null)"
if has "$B" "release=v0.38.0 actionable=1783,9001,probe:mx%20check"; then ok "marker names release and all actionable rows"; else bad "marker: $(tail -1 "$BODY1")"; fi
if has "$B" "release v0.32.0 notes mention \`--reuse-build\`" && has "$B" "release v0.37.0 notes mention \`mx check\`"; then ok "probe evidence names the oldest release that mentions it"; else bad "probe evidence"; fi
if has "$B" "closed 2026-12-16"; then ok "closed row listed"; else bad "closed row"; fi
if ! has "$B" "9002**" && ! has "$B" "no-such-flag-xyz**"; then ok "open row and unshipped probe not listed"; else bad "listed a row that is not actionable"; fi

echo "case 2: nothing changed -> no write"
mk_tracker "$BODY1" open
run releases-v0.38.0.json "9001"
if [ "$RC" = 0 ] && ! wrote && has "$OUT" "nothing changed"; then ok "no write"; else bad "no write (rc=$RC) $OUT"; fi

echo "case 3: new release -> updates the same issue in place"
B3="$T/body3"; sed 's/release=v0.38.0/release=v0.37.0/' "$BODY1" > "$B3"
mk_tracker "$B3" open
run releases-v0.38.0.json "9001"
if [ "$RC" = 0 ] && grep -q "WRITE.*PATCH.*issues/5" "$GH_LOG"; then ok "PATCH of tracking issue #5, no second issue"; else bad "patch (rc=$RC) $(cat "$GH_LOG")"; fi
if has "$(cat "$GH_LOG.body" 2>/dev/null)" "[v0.38.0]"; then ok "new release listed"; else bad "new release not listed"; fi

echo "case 4: a watch row closed since last run -> listed as NEW, release unchanged"
B4="$T/body4"; sed 's/actionable=1783,9001/actionable=1783/' "$BODY1" > "$B4"
mk_tracker "$B4" open
run releases-v0.38.0.json "9001"
NB="$(cat "$GH_LOG.body" 2>/dev/null)"
if [ "$RC" = 0 ] && wrote && has "$NB" "NEW **9001**" && ! has "$NB" "NEW **1783**"; then ok "only the newly closed row flagged NEW"; else bad "new row flag (rc=$RC)"; fi

echo "case 5: row reopened -> actionable set shrank -> also an update"
mk_tracker "$BODY1" open
run releases-v0.38.0.json ""
if [ "$RC" = 0 ] && wrote; then ok "update when a row drops out"; else bad "shrink (rc=$RC)"; fi

echo "case 6: closed tracking issue is reopened, not duplicated"
B6="$T/body6"; sed 's/release=v0.38.0/release=v0.37.0/' "$BODY1" > "$B6"
mk_tracker "$B6" closed
run releases-v0.38.0.json "9001"
if grep -q "WRITE.*PATCH.*issues/5.*state=open" "$GH_LOG"; then ok "reopened via PATCH"; else bad "reopen $(cat "$GH_LOG")"; fi

echo "case 7: release list unreadable -> exit 2, no write"
mk_tracker "$BODY1" open
: > "$GH_LOG"; OUT="$(FX_FAIL_RELEASES=1 FX_RELEASES="$FX/releases-v0.38.0.json" FX_TRACKER="$T/tracker.json" "$SUT" --repo MendixMau/example --watch "$FX/watch.tsv" 2>&1)"; RC=$?
if [ "$RC" = 2 ] && ! wrote; then ok "fails loud, writes nothing"; else bad "fail path (rc=$RC)"; fi

echo "case 8: the shipped watch list parses and every row has a check"
n="$("$PY" -I "$(dirname "$SUT")/lib/upstream-watch.py" numbers --watch "$(dirname "$SUT")/../docs/upstream-watch.tsv" | wc -l | tr -d ' ')"
if [ "$n" -ge 1 ]; then ok "docs/upstream-watch.tsv yields $n upstream numbers"; else bad "watch list empty"; fi

echo "case 9: --capture prints markers and touches only upstream"
: > "$GH_LOG"
OUT="$(FX_RELEASES="$FX/releases-v0.38.0.json" "$SUT" --capture --watch "$FX/watch.tsv" 2>&1)"; RC=$?
if [ "$RC" = 0 ] && has "$OUT" "=== BEGIN releases?per_page=3 ===" && has "$OUT" "=== END issues/9001 ===" && ! wrote; then ok "capture markers, no write"; else bad "capture (rc=$RC)"; fi

echo "SCORE: $PASS/$((PASS+FAIL))"
[ "$FAIL" = 0 ]
