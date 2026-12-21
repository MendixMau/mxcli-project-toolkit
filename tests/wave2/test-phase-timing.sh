#!/usr/bin/env bash
# test-phase-timing.sh — pin project-bin/phase-timing.sh against a CAPTURED field build
# (tests/wave2/fixtures/phase-timing/CAPTURE.md says what was captured and the independent sums).
#
#   T1 single tree: exec 128 s / rework 106 s / boot-test 62 s to the second; 6 applied, 6 rolled back, 6 blocked
#   T2 no release marker -> before/after NOT AVAILABLE and the hot-apply post-release line NOT AVAILABLE (never guessed)
#   T3 --release-at <captured commit time>: three phases, post-release N=3, hot 1 / other 2 / domain 0; whole build domain 3
#   T4 a "Release candidate" commit is found by subject; a "model:" commit never is
#   T5 --gap: a 3 h idle gap is "waiting on a person" under the default and absorbed into authoring under --gap 300
#   T6 two-tree layout (.mpr under app/), run from inside with no argument
#   T7 project nested in a larger git repo (git root above the project root)
#   T8 per-module rows: Catalogue/Loans/Notifications all present
#   T9 missing sources are named, not zero: no BUILD-LOG -> "not measured" line, exit 0
#   T11 a commit landing inside an exec's measured window clips it (boot/test 70 s, not 112): nothing charged twice
#   T10 mutants of the instrument itself must FAIL T1/T3/T5 (the assertions bite)
#
#   tests/wave2/test-phase-timing.sh /path/to/project-bin/phase-timing.sh

set -uo pipefail
SUT="${1:?usage: test-phase-timing.sh /path/to/project-bin/phase-timing.sh}"
case "$SUT" in /*) ;; *) SUT="$PWD/$SUT" ;; esac
TOOLKIT="$(cd "$(dirname "$SUT")/.." && pwd)"
FIX="$TOOLKIT/tests/wave2/fixtures/phase-timing"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/pt.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n     %s\n' "$1" "${2:-}"; }
has()   { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "missing '$3' in: $2" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1" "unexpected '$3'" ;; *) ok "$1" ;; esac; }
. "$TOOLKIT/bin/lib/portable.sh"; require_py; PYB="$PY"
[ -f "$FIX/git-log.tsv" ] || { echo "fixture missing"; exit 2; }
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid

# settime <file> <epoch> — portable mtime (BSD touch has no `-d @epoch`)
settime() { "$PYB" -c 'import os,sys; os.utime(sys.argv[1], (int(sys.argv[2]), int(sys.argv[2])))' "$1" "$2"; }

# build <dir> — replay the captured commits (time, subject, Row trailer) and lay the captured files in
build() {
  local d="$1" tab sha t subj rows
  mkdir -p "$d/docs" "$d/mdlsource" "$d/architecture" "$d/design/ui-reviews" "$d/.claude/loop/verify/Catalogue"
  git -C "$d" init -q . 2>/dev/null
  cp "$FIX/BUILD-LOG.md" "$d/docs/BUILD-LOG.md"; cp "$FIX"/mdlsource/*.mdl "$d/mdlsource/"
  cp "$FIX/build-plan.md" "$d/architecture/build-plan.md"
  cp "$FIX/final-look.html" "$d/design/ui-reviews/final-look-2026-12-21.html"
  mkdir -p "$d/docs/progress/module-close"; cp "$FIX/module-close-Catalogue.md" "$d/docs/progress/module-close/Catalogue.md"
  settime "$d/docs/progress/module-close/Catalogue.md" 1797822981
  cp "$FIX/verify-summary.tsv" "$d/.claude/loop/verify/Catalogue/summary.tsv"
  tab="$(printf '\t')"
  while IFS="$tab" read -r sha t subj rows; do
    [ -n "$sha" ] || continue
    if [ -n "$rows" ]; then msg="$(printf '%s\n\nRow: %s\n' "$subj" "$rows")"; else msg="$subj"; fi
    # the commit must touch a file under the project (a real commit does; `git log -- .` skips empty ones)
    mkdir -p "$d/commits"; echo "$sha" > "$d/commits/$sha.txt"; git -C "$d" add "commits/$sha.txt"
    case "$subj" in "Final LOOK"*) git -C "$d" add design/ui-reviews/final-look-2026-12-21.html ;; esac
    GIT_AUTHOR_DATE="@$t +0000" GIT_COMMITTER_DATE="@$t +0000" git -C "$d" commit -q -m "$msg"
  done < "$FIX/git-log.tsv"
  # the verify summary is untracked and dated by mtime: 03:16:22Z on the captured day
  settime "$d/.claude/loop/verify/Catalogue/summary.tsv" 1797822982
}
js() { printf '%s' "$1" | "$PYB" -c "import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1]))" "$2"; }
RELEASE_T=1797823357   # the captured 'model: commit pending ... 07-security-nav-seed' commit

P="$WORK/single"; build "$P"
OUT="$(bash "$SUT" "$P" 2>&1)"; RC=$?
JO="$(bash "$SUT" "$P" --json 2>&1)"
[ "$RC" = 0 ] && ok "T1 exit 0" || bad "T1 exit 0" "rc=$RC"
[ "$(js "$JO" "d['totals_s']['exec']")" = 128 ] && ok "T1 exec 128 s" || bad "T1 exec 128 s" "$(js "$JO" "d['totals_s']")"
[ "$(js "$JO" "d['totals_s']['rework']")" = 106 ] && ok "T1 rework 106 s" || bad "T1 rework 106 s" "$(js "$JO" "d['totals_s']")"
[ "$(js "$JO" "d['totals_s']['boot_test']")" = 62 ] && ok "T1 boot/test 62 s" || bad "T1 boot/test 62 s" "$(js "$JO" "d['totals_s']")"
[ "$(js "$JO" "sorted(d['exec_rows'].items())")" = "[('applied', 6), ('blocked', 6), ('failed', 6)]" ] && ok "T1 exec row counts 6/6/6" || bad "T1 exec row counts" "$(js "$JO" "d['exec_rows']")"
[ "$(js "$JO" "d['look']['stamps']")" = 2 ] && ok "T1 two LOOK stamps (final-look, module-close)" || bad "T1 stamps" "$(js "$JO" "d['look']")"
[ "$(js "$JO" "d['waiting_on_a_person_min']")" = 0.0 ] && ok "T1 no idle gap in a 28 min build" || bad "T1 waiting" "$(js "$JO" "d['waiting_on_a_person_min']")"

# --- T2
has "T2 before/after NOT AVAILABLE" "$OUT" "before/after first release: NOT AVAILABLE"
has "T2 post-release hot-apply NOT AVAILABLE" "$OUT" "post-release: NOT AVAILABLE"
has "T2 whole-build reference line" "$OUT" "whole build, for reference only    N=6  hot 1 (17%)  domain 3  other 2"

# --- T3
O3="$(bash "$SUT" "$P" --release-at "$RELEASE_T" 2>&1)"
J3="$(bash "$SUT" "$P" --release-at "$RELEASE_T" --json 2>&1)"
has "T3 phase lines" "$O3" "after first release"
has "T3 post-release hot share" "$O3" "post-release applied writes        N=3  hot 1 (33%)  domain 0  other 2  unknown(script not found) 0"
[ "$(js "$J3" "sorted(d['phases_min'])")" = "['P-4', 'after-release', 'build']" ] && ok "T3 three phases" || bad "T3 three phases" "$(js "$J3" "sorted(d['phases_min'])")"
[ "$(js "$J3" "d['hot_apply']['post_release_model_commits']")" = 2 ] && ok "T3 2 post-release model commits" || bad "T3 commits" "$(js "$J3" "d['hot_apply']")"
[ "$(js "$J3" "d['phases_min']['after-release']['exec']")" = 0.6 ] && ok "T3 post-release exec 0.6 min (07,08,09 = 18+8+10 s)" || bad "T3 post exec" "$(js "$J3" "d['phases_min']['after-release']")"

# --- T4
Q="$WORK/rel"; build "$Q"
echo rc > "$Q/commits/rc.txt"; git -C "$Q" add commits/rc.txt
GIT_AUTHOR_DATE="@1797823900 +0000" GIT_COMMITTER_DATE="@1797823900 +0000" git -C "$Q" commit -q -m "Release candidate 1"
O4="$(bash "$SUT" "$Q" 2>&1)"
has "T4 release found by subject" "$O4" "Release candidate 1"
hasnt "T4 'model:' commits are not markers" "$O4" "(commit subject)"$'\n'"model:"

# --- T5
G="$WORK/idle"; build "$G"
echo p > "$G/commits/p.txt"; git -C "$G" add commits/p.txt
GIT_AUTHOR_DATE="@1797834000 +0000" GIT_COMMITTER_DATE="@1797834000 +0000" git -C "$G" commit -q -m "Polish after a break"
J5="$(bash "$SUT" "$G" --json 2>&1)"; J5b="$(bash "$SUT" "$G" --gap 300 --json 2>&1)"
[ "$(js "$J5" "d['totals_s']['waiting']")" = 10198 ] && ok "T5 the 2 h 50 min gap is waiting on a person (10198 s)" || bad "T5 waiting" "$(js "$J5" "d['totals_s']")"
[ "$(js "$J5b" "d['totals_s']['waiting']")" = 0 ] && ok "T5 --gap 300 absorbs it" || bad "T5 --gap 300" "$(js "$J5b" "d['totals_s']")"

# --- T12 (review 1002 #1) LOOK time: no seen.tsv -> look is 0 and the output says NOT MEASURED; the gap before a stamp is authoring
[ "$(js "$JO" "d['totals_s']['look']")" = 0 ] && ok "T12 stamps charge no LOOK time" || bad "T12 look" "$(js "$JO" "d['totals_s']")"
has "T12 LOOK NOT MEASURED note" "$OUT" "LOOK time: NOT MEASURED"
S="$WORK/seen"; build "$S"; mkdir -p "$S/.claude/loop/look"
printf '1797823700\t2026-12-21T03:28:20Z\tshots/Loans.Loan_My.png\t1\tx\n1797823760\t2026-12-21T03:29:20Z\tshots/Loans.Loan_My.png\t1\tx\n' > "$S/.claude/loop/look/seen.tsv"
printf '1797823700\t2026-12-21T03:28:20Z\tLoans.Loan_My\tmdlsource/03-loans.mdl\n' > "$S/.claude/loop/look/owed.tsv"
JS="$(bash "$SUT" "$S" --json 2>&1)"
[ "$(js "$JS" "d['look']['screenshot_read_clusters']")" = 1 ] && [ "$(js "$JS" "d['totals_s']['look']")" -gt 0 ] && ok "T12 seen.tsv reads charge LOOK, one cluster" || bad "T12 seen" "$(js "$JS" "(d['look'], d['totals_s'])")"

# --- T13 (#2) boot/test NOT MEASURED when no summary, or a summary with no timed instrument; lower-bound note otherwise
has "T13 timed summary: lower-bound note" "$OUT" "LOWER BOUND"
Z="$WORK/notimed"; build "$Z"; printf 'instrument\tverdict\trc\telapsed\tlog\njourneys\tFAULT\t2\t-\t(not run)\n' > "$Z/.claude/loop/verify/Catalogue/summary.tsv"
OZ="$(bash "$SUT" "$Z" 2>&1)"
has "T13 untimed summary: NOT MEASURED" "$OZ" "boot/test time: NOT MEASURED (1 summary.tsv file(s) hold no timed instrument"
Y="$WORK/nosum"; build "$Y"; rm -rf "$Y/.claude/loop/verify"
has "T13 no summary: NOT MEASURED" "$(bash "$SUT" "$Y" 2>&1)" "boot/test time: NOT MEASURED (no .claude/loop/verify|review summary.tsv"

# --- T14 (#3) `create module role` + a page only is not DOMAIN
R="$WORK/role"; build "$R"
printf -- '-- rows: 9\nmdl 1;\ncreate module role Loans.Auditor;\ncreate or modify page Loans.Audit_List ( title: \x27x\x27 ) { };\n' > "$R/mdlsource/10-role-page.mdl"
printf '| 2026-12-21T03:31:00+0000 | `10-role-page.mdl` | pass | ✅ applied | mxbuild clean · change: ui-only · row: 9 · steps: exec 1s gate 5s |\n' >> "$R/docs/BUILD-LOG.md"
JR="$(bash "$SUT" "$R" --release-at "$RELEASE_T" --json 2>&1)"
[ "$(js "$JR" "d['hot_apply']['whole_build']['domain']")" = 3 ] && [ "$(js "$JR" "d['hot_apply']['whole_build_applied_writes']")" = 7 ] && [ "$(js "$JR" "d['hot_apply']['post_release']['other']")" = 3 ] && ok "T14 module role + page is other, not domain (domain stays 3 of 7)" || bad "T14 role" "$(js "$JR" "d['hot_apply']")"

# --- T15 (#4) a summary touched to a later date is dropped with a note, and does not inflate waiting
W="$WORK/touched"; build "$W"; settime "$W/.claude/loop/verify/Catalogue/summary.tsv" 1798000000
JW="$(bash "$SUT" "$W" --json 2>&1)"; OW="$(bash "$SUT" "$W" 2>&1)"
[ "$(js "$JW" "d['totals_s']['waiting']")" = 0 ] && [ "$(js "$JW" "d['totals_s']['boot_test']")" = 0 ] && ok "T15 late-dated summary dropped (waiting 0)" || bad "T15 touched" "$(js "$JW" "d['totals_s']")"
has "T15 note names the drop" "$OW" "mtime-dated event(s) dropped"
has "T15 mtime events flagged approximate" "$OUT" "dated by file mtime"

# --- T3b a release exactly at an exec's time: only STRICTLY later writes are post-release (08, 09)
J3b="$(bash "$SUT" "$P" --release-at 1797823404 --json 2>&1)"
[ "$(js "$J3b" "d['hot_apply']['post_release_applied_writes']")" = 2 ] && ok "T3b boundary write is not post-release" || bad "T3b boundary" "$(js "$J3b" "d['hot_apply']")"

# --- T11 overlap: a second timed summary whose window (50 s ending 03:16:30Z) starts inside the first
# verify run's (62 s ending 03:16:22Z) is clipped to its 8 uncovered seconds: boot/test 62+8 = 70, never 112
V="$WORK/overlap"; build "$V"; mkdir -p "$V/.claude/loop/verify/Loans"
printf 'instrument\tverdict\trc\telapsed\tlog\nreview\tPASS\t0\t50s\tx.log\n' > "$V/.claude/loop/verify/Loans/summary.tsv"
settime "$V/.claude/loop/verify/Loans/summary.tsv" 1797822990
J11="$(bash "$SUT" "$V" --json 2>&1)"
[ "$(js "$J11" "d['totals_s']['boot_test']")" = 70 ] && ok "T11 overlap clipped: boot/test 70 s, not 112" || bad "T11 overlap" "$(js "$J11" "d['totals_s']")"
[ "$(js "$J11" "sum(d['totals_s'].values()) - d['span_s']")" = 0 ] && ok "T11 every second charged exactly once (kinds sum to the span)" || bad "T11 sum" "$(js "$J11" "(sum(d['totals_s'].values()), d['span_s'])")"
[ "$(js "$JO" "sum(d['totals_s'].values()) - d['span_s']")" = 0 ] && ok "T1 kinds sum to the span" || bad "T1 sum" "$(js "$JO" "(sum(d['totals_s'].values()), d['span_s'])")"

# --- T6 two-tree, run from inside, no argument
T="$WORK/two"; build "$T"; mkdir -p "$T/app"; : > "$T/app/Sample.mpr"; echo "# P" > "$T/PROJECT.md"   # PROJECT.md + .claude/ = the wired-project pair _common.sh walks up to
J6="$(cd "$T/app" && bash "$SUT" --json 2>&1)"
[ "$(js "$J6" "d['totals_s']['exec']")" = 128 ] && ok "T6 two-tree, cwd app/, no arg: exec 128 s" || bad "T6 two-tree" "$(printf '%s' "$J6" | head -3)"

# --- T7 nested in a larger repo
N="$WORK/mono"; mkdir -p "$N/proj-a"; build "$N/proj-a"; rm -rf "$N/proj-a/.git"
git -C "$N" init -q .; tab="$(printf '\t')"
while IFS="$tab" read -r sha t subj rows; do
  [ -n "$sha" ] || continue
  echo "$sha" > "$N/proj-a/c.txt"
  git -C "$N" add proj-a/c.txt
  GIT_AUTHOR_DATE="@$t +0000" GIT_COMMITTER_DATE="@$t +0000" git -C "$N" commit -q -m "$subj"
done < "$FIX/git-log.tsv"
J7="$(bash "$SUT" "$N/proj-a" --release-at "$RELEASE_T" --json 2>&1)"
[ "$(js "$J7" "d['hot_apply']['post_release_applied_writes']")" = 3 ] && [ "$(js "$J7" "d['totals_s']['exec']")" = 128 ] && ok "T7 nested project root" || bad "T7 nested" "$(printf '%s' "$J7" | head -3)"

# --- T8
for m in Catalogue Loans Notifications; do has "T8 module row $m" "$OUT" "  $m "; done

# --- T9
E9="$WORK/nolog"; build "$E9"; rm "$E9/docs/BUILD-LOG.md"
O9="$(bash "$SUT" "$E9" 2>&1)"; R9=$?
[ "$R9" = 0 ] && ok "T9 exit 0 without BUILD-LOG" || bad "T9 exit" "rc=$R9"
has "T9 names the missing source" "$O9" "docs/BUILD-LOG.md absent"

# --- T10 mutants: each break must turn an assertion red
mut() {   # $1 name, $2 sed expr, $3 json path, $4 expected-good value, $5 args, $6 project dir
  local M="$WORK/mut-$1.sh"; sed "$2" "$SUT" > "$M"; cp "$TOOLKIT/project-bin/_common.sh" "$WORK/_common.sh" 2>/dev/null
  cmp -s "$M" "$SUT" && { bad "T10 mutant $1 changed nothing" "sed expression did not match"; return; }
  cp "$M" "$WORK/pt-mut-$1.sh"
  cp "$TOOLKIT/project-bin/_common.sh" "$TOOLKIT/project-bin/.pt-mut-common-probe" 2>/dev/null; rm -f "$TOOLKIT/project-bin/.pt-mut-common-probe"
  local got; got="$(PT_DIR_OVERRIDE=1 bash -c "cd '$TOOLKIT/project-bin' && cp '$M' ./.pt-mut-$1.sh && bash ./.pt-mut-$1.sh '${6:-$P}' $5 --json 2>&1; rm -f ./.pt-mut-$1.sh")"
  local v; v="$(js "$got" "$3" 2>/dev/null)"
  [ "$v" != "$4" ] && ok "T10 mutant $1 is caught (got '$v', good is '$4')" || bad "T10 mutant $1 SURVIVED" "value still $v"
}
mut no-clip 's/if start < cursor:/if False:/' "d['totals_s']['boot_test']" 70 "" "$V"
mut stamp-is-look 's/"kind": "stamp", "module": "(all)"/"kind": "look", "module": "(all)"/' "d['totals_s']['look']" 0 ""
mut role-is-domain 's/module(?!\\s+role)/module/' "d['hot_apply']['whole_build']['domain']" 3 "" "$R"
mut late-kept 's/e\["t"\] > limit\]/False]/' "d['totals_s']['waiting']" 0 "" "$W"
mut gap-ignored 's/if gap > GAP:/if gap > 10**9:/' "d['totals_s']['waiting']" 10198 "" "$G"
mut hot-is-everything 's/elif kinds \& HOT and not (kinds - HOT):/elif kinds \& HOT:/' "d['hot_apply']['post_release']['hot']" 1 "--release-at $RELEASE_T"
mut release-off-by-one 's/e\["t"\] > release\["t"\]\]/e["t"] >= release["t"]]/' "d['hot_apply']['post_release_applied_writes']" 2 "--release-at 1797823404"

echo ""; echo "phase-timing: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
