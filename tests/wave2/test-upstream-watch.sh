#!/usr/bin/env bash
# usage: bash tests/wave2/test-upstream-watch.sh [path-to-bin/upstream-watch.sh]
#
# Fixture for bin/upstream-watch.sh (+ bin/lib/upstream-watch.py): no change -> no write; new
# stable release -> update; a closed watch row -> listed as NEW; a probe found in stable release
# notes -> listed; nightly prereleases ignored; unreadable release list -> exit 2 and no write;
# closed tracker -> reopened by PATCH; --capture touches only upstream.
#
# GOLDEN INPUT (see fixtures/upstream-watch/CAPTURES.txt): the four issue JSONs and the
# nightly-only release list are VERBATIM captures from upstream (PR #1001 capture job, 2026-12-21).
# releases-stable.json is a verbatim subset (whole objects) of the per_page=30 capture of the same job.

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

# what the real list looks like: newest first, nightlies on top of the stable releases
"$PY" -I -c '
import json,sys
fx=sys.argv[1]
n=json.load(open(fx+"/releases-nightly-only.json")); s=json.load(open(fx+"/releases-stable.json"))
json.dump(n+s,open(sys.argv[2],"w"))' "$FX" "$T/releases-mixed.json"
# a later nightly on top of the nightly-only list (a different nightly, same stable state)
"$PY" -I -c '
import json,sys
a=json.load(open(sys.argv[1])); n=dict(a[0]); n["tag_name"]="nightly-20261221-abcdef123"; n["id"]=1
json.dump([n]+a,open(sys.argv[2],"w"))' "$FX/releases-nightly-only.json" "$T/releases-nightly-plus.json"

# tracker JSON holding $1 (body file) with state $2; a PR with the same title must be ignored
mk_tracker() {
  "$PY" -I -c '
import json,sys
b=open(sys.argv[1]).read() if sys.argv[1] != "-" else ""
print(json.dumps([{"number":7,"title":sys.argv[3],"state":"open","body":"pr","pull_request":{"url":"x"}},
                  {"number":5,"title":sys.argv[3],"state":sys.argv[2],"body":b}]))' "$1" "$2" "$TITLE" > "$T/tracker.json"
}
run() {  # run <releases-file> <numbers read as open> [numbers unreadable]; sets OUT, RC; clears the write log
  : > "$GH_LOG"; rm -f "$GH_LOG.body"
  OUT="$(FX_RELEASES="$1" FX_TRACKER="$T/tracker.json" FX_OPEN="$2" FX_UNREADABLE="${3:-}" FX_FAIL_TRACKER="${FAIL_TRACKER:-0}" "$SUT" --repo MendixMau/example --watch "$FX/watch.tsv" 2>&1)"; RC=$?
}
wrote() { grep -q "^WRITE" "$GH_LOG"; }
ACT="1061,1224,1227,1229,probe:--reuse-build,probe:mx%20check"

echo "case 1: no tracking issue yet -> opens one with the baseline"
echo '[]' > "$T/tracker.json"
run "$T/releases-mixed.json" ""
BODY1="$T/body1"; cp "$GH_LOG.body" "$BODY1" 2>/dev/null
if [ "$RC" = 0 ] && wrote && grep -q "/issues -f title\|/issues " "$GH_LOG"; then ok "created"; else bad "created (rc=$RC) $(cat "$GH_LOG")"; fi
B="$(cat "$BODY1" 2>/dev/null)"
if has "$B" "release=v0.38.0 actionable=$ACT"; then ok "marker: latest STABLE release (not a nightly) and all actionable rows"; else bad "marker: $(tail -1 "$BODY1")"; fi
if has "$B" "release v0.32.0 notes mention \`--reuse-build\`" && has "$B" "release v0.31.0 notes mention \`mx check\`"; then ok "probe evidence names the oldest stable release mentioning it"; else bad "probe evidence"; fi
if has "$B" "closed 2026-12-17" && has "$B" "PR closed 2026-10-20"; then ok "captured closed issue and PR listed with their dates"; else bad "closed rows"; fi
if ! has "$B" "9002**" && ! has "$B" "no-such-flag-xyz**"; then ok "open row and unshipped probe not listed"; else bad "listed a row that is not actionable"; fi
if ! has "$B" "nightly-2026"; then ok "no nightly listed as a release"; else bad "nightly leaked into the body"; fi

echo "case 2: nothing changed -> no write"
mk_tracker "$BODY1" open
run "$T/releases-mixed.json" ""
if [ "$RC" = 0 ] && ! wrote && has "$OUT" "nothing changed"; then ok "no write"; else bad "no write (rc=$RC) $OUT"; fi

echo "case 3: new stable release -> updates the same issue in place"
B3="$T/body3"; sed 's/release=v0.38.0/release=v0.37.0/' "$BODY1" > "$B3"
mk_tracker "$B3" open
run "$T/releases-mixed.json" ""
if [ "$RC" = 0 ] && grep -q "WRITE.*PATCH.*issues/5" "$GH_LOG"; then ok "PATCH of tracking issue #5, no second issue"; else bad "patch (rc=$RC) $(cat "$GH_LOG")"; fi
NB="$(cat "$GH_LOG.body" 2>/dev/null)"
if has "$NB" "[v0.38.0]" && ! has "$NB" "nightly-2026"; then ok "new stable release listed, nightlies not"; else bad "new release listing"; fi

echo "case 4: a watch row closed since last run -> listed as NEW, release unchanged"
B4="$T/body4"; sed 's/actionable=1061,/actionable=/' "$BODY1" > "$B4"
mk_tracker "$B4" open
run "$T/releases-mixed.json" ""
NB="$(cat "$GH_LOG.body" 2>/dev/null)"
if [ "$RC" = 0 ] && wrote && has "$NB" "NEW **1061**" && ! has "$NB" "NEW **1224**"; then ok "only the newly closed row flagged NEW"; else bad "new row flag (rc=$RC)"; fi

echo "case 5: a row drops out of the actionable set -> also an update"
mk_tracker "$BODY1" open
run "$T/releases-mixed.json" "1061"
if [ "$RC" = 0 ] && wrote; then ok "update when a row drops out"; else bad "shrink (rc=$RC)"; fi

echo "case 6: a tracking issue a maintainer closed stays closed for a release alone; reopens only for a NEW actionable row"
mk_tracker "$B3" closed
run "$T/releases-mixed.json" ""
if [ "$RC" = 0 ] && ! wrote; then ok "closed tracker + new release only: no write"; else bad "closed+release wrote (rc=$RC) $(cat "$GH_LOG")"; fi
mk_tracker "$B4" closed
run "$T/releases-mixed.json" ""
if grep -q "WRITE.*PATCH.*issues/5.*state=open" "$GH_LOG" && has "$(cat "$GH_LOG.body")" "Reopened by the weekly check: newly actionable: 1061"; then ok "closed tracker + newly actionable row: reopened by PATCH, text says why"; else bad "reopen $(cat "$GH_LOG")"; fi
mk_tracker "$BODY1" closed
run "$T/releases-mixed.json" "1061"
if [ "$RC" = 0 ] && ! wrote; then ok "closed tracker + a row dropping out: no write"; else bad "closed+shrink wrote"; fi

echo "case 7: release list unreadable -> exit 2, no write"
mk_tracker "$BODY1" open
: > "$GH_LOG"; OUT="$(FX_FAIL_RELEASES=1 FX_RELEASES="$T/releases-mixed.json" FX_TRACKER="$T/tracker.json" "$SUT" --repo MendixMau/example --watch "$FX/watch.tsv" 2>&1)"; RC=$?
if [ "$RC" = 2 ] && ! wrote; then ok "fails loud, writes nothing"; else bad "fail path (rc=$RC)"; fi

echo "case 8: the shipped watch list parses and every row has a check"
n="$("$PY" -I "$(dirname "$SUT")/lib/upstream-watch.py" numbers --watch "$(dirname "$SUT")/../docs/upstream-watch.tsv" | wc -l | tr -d ' ')"
if [ "$n" -ge 1 ]; then ok "docs/upstream-watch.tsv yields $n upstream numbers"; else bad "watch list empty"; fi

echo "case 9: --capture prints markers and touches only upstream"
: > "$GH_LOG"
OUT="$(FX_RELEASES="$T/releases-mixed.json" "$SUT" --capture --watch "$FX/watch.tsv" 2>&1)"; RC=$?
if [ "$RC" = 0 ] && has "$OUT" "=== BEGIN releases?per_page=30 ===" && has "$OUT" "=== END issues/1229 ===" && ! wrote; then ok "capture markers, no write"; else bad "capture (rc=$RC)"; fi

echo "case 10: only nightlies in the fetched list (real capture) -> no stable release, no crash, rows still judged"
echo '[]' > "$T/tracker.json"
run "$FX/releases-nightly-only.json" ""
B10="$(cat "$GH_LOG.body" 2>/dev/null)"
if [ "$RC" = 0 ] && has "$B10" "release=none actionable=1061,1224,1227,1229 " && ! has "$B10" "nightly-2026" && ! has "$B10" "probe:"; then ok "release=none, issue rows still actionable, no nightly, no probe hit"; else bad "nightly-only (rc=$RC): $(tail -1 "$GH_LOG.body")"; fi
mk_tracker "$GH_LOG.body" open
run "$T/releases-nightly-plus.json" ""
if [ "$RC" = 0 ] && ! wrote; then ok "a new nightly alone does not write"; else bad "nightly churn wrote (rc=$RC)"; fi

echo "case 11: tracking-issue listing fails -> exit 2, nothing written (never a duplicate)"
mk_tracker "$BODY1" open
FAIL_TRACKER=1 run "$T/releases-mixed.json" ""
if [ "$RC" = 2 ] && ! wrote; then ok "listing failure: exit 2, no write"; else bad "listing failure (rc=$RC) $(cat "$GH_LOG")"; fi
echo 'not json' > "$T/tracker.json"
run "$T/releases-mixed.json" ""
if [ "$RC" = 2 ] && ! wrote; then ok "unparseable listing: exit 2, no PATCH of issues/"; else bad "bad listing (rc=$RC) $(cat "$GH_LOG")"; fi

echo "case 12: one upstream issue unreadable -> its previous state is carried, no change, no write"
mk_tracker "$BODY1" open
run "$T/releases-mixed.json" "" "1061"
if [ "$RC" = 0 ] && ! wrote; then ok "transient read failure is not a change"; else bad "transient failure wrote (rc=$RC) $(cat "$GH_LOG")"; fi
mk_tracker "$B4" open
run "$T/releases-mixed.json" "" "1061"
if [ "$RC" = 0 ] && ! wrote; then ok "unreadable row that was not actionable before is not counted"; else bad "unreadable new row counted (rc=$RC)"; fi
mk_tracker "$BODY1" open
run "$T/releases-mixed.json" "" "1061 1224"
if [ "$RC" = 0 ] && ! wrote; then ok "two of five unreadable (not more than half): still carried"; else bad "2/5 unreadable (rc=$RC)"; fi

echo "case 13: more than half of the upstream items unreadable -> exit 2, nothing written"
mk_tracker "$BODY1" open
run "$T/releases-mixed.json" "" "1061 1224 1227"
if [ "$RC" = 2 ] && ! wrote; then ok "3 of 5 unreadable: exit 2, no write"; else bad "3/5 unreadable (rc=$RC) $(cat "$GH_LOG")"; fi

echo "case 14: latest is by semver, not listing order"
"$PY" -I -c '
import json,sys
a=json.load(open(sys.argv[1])); s=[x for x in a if not x["prerelease"]]
s.reverse()
json.dump(s,open(sys.argv[2],"w"))' "$T/releases-mixed.json" "$T/releases-rev.json"
echo '[]' > "$T/tracker.json"
run "$T/releases-rev.json" ""
if has "$(tail -1 "$GH_LOG.body")" "release=v0.38.0 "; then ok "v0.38.0 is latest although listed last"; else bad "semver order: $(tail -1 "$GH_LOG.body")"; fi

echo "SCORE: $PASS/$((PASS+FAIL))"
[ "$FAIL" = 0 ]
