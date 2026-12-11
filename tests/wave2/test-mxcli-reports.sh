#!/usr/bin/env bash
# test-mxcli-reports.sh — project-bin/mxcli-reports.sh, bin/brd-to-brain.sh, the module-close and Stage 6 wiring.
# usage: test-mxcli-reports.sh /path/to/project-bin/mxcli-reports.sh
#
# Golden input: tests/wave2/fixtures/mxcli-reports-0.35.0/ — verbatim `mxcli report <kind> --format json`
# captures from mxcli v0.35.0 on a 3-module scaffold (project and module names neutralised), plus
# `readiness-signoff.json` (a real run with two items signed off). A stub `mxcli` replays them by kind.
# The dependencies capture is the real one where the advisory database was refused (checked:false while the
# summary says vulnChecked:true). A vulnerability row does not exist in any capture (the lookup was blocked),
# so the high/critical cases MUTATE that capture (marked "mutation:"); every blocking rule has such a mutation
# and a control that must NOT block.
#   R1 module run: headline numbers per report, order (security last), quality reused, nothing blocks
#   R2 stage4 run; an mxcli without `report` (or without one kind) is a NOTE, exit 0
#   R3 prerelease verdicts from the real captures: BLOCK on readiness + release; mutations per rule
#   R4 readiness never blocks before pre-release (module/stage4 folders are never judged)
#   R5 converter on the hand-written BRD and the brd-generation.md example shape
#   R6 module-close.sh section 2b; gate-check Stage 6 FAIL / PASS(+note)
set -uo pipefail
SUT="${1:?usage: test-mxcli-reports.sh /path/to/mxcli-reports.sh}"
TK="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
FX="$TK/tests/wave2/fixtures/mxcli-reports-0.35.0"
. "$TK/bin/lib/portable.sh"; PY="$(resolve_py)" || { echo "no python"; exit 2; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mxrep.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/       /'; }
has() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }

# A stub mxcli: `report --help` and `report <kind> --help` print what the real one does; `report [kind] ... -o F`
# copies the capture for that kind. STUB_FIX picks the fixture folder, STUB_NOKINDS lists kinds it does not know,
# STUB_OLD=1 is an mxcli with no `report` at all. Calls are logged with the second each started.
mkstub() {
  cat > "$1/mxcli" <<'STUB'
#!/bin/bash
echo "$(date +%s) $*" >> "$(dirname "$0")/mxcli.calls"
[ "$1" = version ] && { echo "mxcli version v0.35.0"; exit 0; }
[ "$1" = report ] || exit 1
[ "${STUB_OLD:-}" = 1 ] && { echo "Error: unknown command report"; exit 1; }
shift
case "$1" in
  --help) echo "mxcli report architecture ..."; exit 0 ;;
  all|architecture|tests|security|traceability|dependencies|configuration|release|readiness)
    k="$1"; if [ "${2:-}" = --help ]; then case " ${STUB_NOKINDS:-} " in *" $k "*) echo "mxcli report [flags]" ;; *) echo "Usage:
  mxcli report $k [flags]" ;; esac; exit 0; fi ;;
  *) k=quality ;;
esac
out=""; while [ $# -gt 0 ]; do [ "$1" = -o ] && out="$2"; shift; done
[ -n "$out" ] || exit 1
if [ "$k" = all ]; then for f in "${STUB_FIX:?}"/*.json; do cp "$f" "$out/"; done; exit 0; fi
[ -f "${STUB_FIX:?}/$k.json" ] || { echo "Error: no requirements: app/docs/brain/plan has no plan slices" >&2; exit 1; }
cp "$STUB_FIX/$k.json" "$out"
STUB
  chmod +x "$1/mxcli"
}
mkproj() {  # $1 name, $2 fixture folder
  local p="$WORK/$1"; mkdir -p "$p/bin" "$p/app" "$p/.claude/loop"
  cp "$SUT" "$p/bin/mxcli-reports.sh"; cp "$TK/project-bin/_common.sh" "$p/bin/"
  : > "$p/app/App.mpr"; mkstub "$p"; export STUB_FIX="$2"; echo "$p"
}
run() { ( cd "$1" && shift && "$@" ) 2>&1; }

echo "== R1 module run, headline numbers from the captures"
P=$(mkproj r1 "$FX/module")
out=$(run "$P" env STUB_FIX="$FX/module" bash bin/mxcli-reports.sh module Billing --quality-from "$FX/module/quality.json"); rc=$?
[ $rc = 0 ] && ok "exit 0" || bad "exit $rc" "$out"
D=$(ls -d "$P"/docs/reports/Billing/*/ | head -1)
for k in quality architecture security tests traceability; do [ -s "$D/$k.json" ] && ok "$k.json written" || bad "$k.json missing"; done
has "$out" "5 of 5 ran" && ok "denominator: 5 of 5 ran" || bad "no denominator" "$out"
has "$out" "builds=true, mx check 0 error(s) 16 warning(s)" && ok "quality: builds=true and mx check counts" || bad "quality headline" "$out"
has "$out" "0 domain cycle(s), 1 unused document(s), 2 god node(s)" && ok "architecture: cycles/unused/god nodes" || bad "arch headline"
has "$out" "2 finding(s), 2 high" && ok "security: 2 findings, 2 high" || bad "security headline"
has "$out" "1 of 1 microflows reached by no test or journey" && ok "tests: reach" || bad "tests headline"
has "$out" "3 built, 1 not traceable, 1 partial" && ok "traceability: built/partial/not traceable counts" || bad "traceability headline" "$out"
head -1 "$D/summary.md" | grep -q 'mxtk-reports: moment=module tag=Billing ran=5 of 5' && ok "summary.md first line carries the denominator" || bad "summary first line"
calls="$P/mxcli.calls"
[ "$(grep -c 'report -p\|report --format' "$calls" 2>/dev/null)" = 0 ] && ok "quality not run again (reused --quality-from)" || bad "quality ran twice" "$(cat "$calls")"
[ "$(awk -F'\t' 'NR>0{print $1}' "$D/run.tsv" | tail -1)" = security ] && ok "security runs last (one catalog mode switch)" || bad "order: $(cut -f1 "$D/run.tsv" | tr '\n' ' ')"
[ ! -e "$D/readiness.json" ] && ok "readiness is never run at module close" || bad "readiness ran at module close"

echo "== R2 stage4; an old mxcli is a NOTE"
out=$(run "$P" env STUB_FIX="$FX/prerelease" bash bin/mxcli-reports.sh stage4); rc=$?
D4=$(ls -d "$P"/docs/reports/stage4/*/ | head -1)
{ [ $rc = 0 ] && [ -s "$D4/architecture.json" ] && [ -s "$D4/traceability.json" ] && [ -s "$D4/dependencies.json" ] && [ ! -e "$D4/security.json" ]; } && ok "stage4: architecture, traceability, dependencies only" || bad "stage4 ($rc)" "$out"
out=$(run "$P" env STUB_OLD=1 bash bin/mxcli-reports.sh module Billing); rc=$?
{ [ $rc = 0 ] && has "$out" "NOTE" && has "$out" "Upgrade mxcli"; } && ok "mxcli without report: NOTE naming the fix, exit 0" || bad "old mxcli rc=$rc" "$out"
out=$(run "$P" env STUB_FIX="$FX/module" STUB_NOKINDS="tests security" bash bin/mxcli-reports.sh module Billing); rc=$?
{ [ $rc = 0 ] && has "$out" "no \`report tests\`" && has "$out" "3 of 5 ran"; } && ok "one kind missing: NOTE, the denominator shows 3 of 5" || bad "missing kind rc=$rc" "$out"
out=$(run "$P" env STUB_FIX="$WORK/none" bash bin/mxcli-reports.sh module Billing); rc=$?
{ [ $rc = 0 ] && has "$out" "no requirements" && has "$out" "brd-to-brain.sh"; } && ok "traceability without a brain: NOTE naming the converter" || bad "no-brain note rc=$rc" "$out"

echo "== R3 prerelease verdicts (real captures, then mutations)"
chk() {  # $1 dir name  -> prints verdict lines, sets crc
  out=$(run "$P" bash bin/mxcli-reports.sh check --dir "$1"); crc=$?
}
mkdir -p "$P/docs/reports/prerelease"; cp -r "$FX/prerelease" "$P/docs/reports/prerelease/2026-12-10"
chk docs/reports/prerelease/2026-12-10
{ [ $crc = 1 ] && has "$out" "BLOCK|readiness: Security is off" && has "$out" "BLOCK|release: destroys entity ExampleMod.Customer"; } && ok "real run: readiness and release BLOCK, exit 1, each names its fix" || bad "real prerelease rc=$crc" "$out"
has "$out" "NOTE|dependencies: 1 library not checked" && ok "dependencies: checked:false is a NOTE (summary vulnChecked is not read)" || bad "dependencies note" "$out"
has "$out" "NOTE|configuration" && ok "configuration is a NOTE, not a block" || bad "configuration"
# the sign-off capture: release item accepted -> the release rule stops blocking, readiness still blocks on the rest
cp "$FX/readiness-signoff.json" "$P/docs/reports/prerelease/2026-12-10/readiness.json"
chk docs/reports/prerelease/2026-12-10
{ [ $crc = 1 ] && ! has "$out" "BLOCK|release:" && has "$out" "BLOCK|readiness:"; } && ok "signed-off release item (real sign-off capture) no longer blocks via release" || bad "signoff" "$out"
mut() {  # $1 name  $2 a "$PY" expression mutating dict d (readiness) or the file named by $3
  cp -r "$FX/prerelease" "$P/docs/reports/prerelease/$1"
}
pyj() { "$PY" -I - "$@" <<'E'
import json,sys
f=sys.argv[1]; d=json.load(open(f)); exec(sys.argv[2]); json.dump(d,open(f,'w'))
E
}
mut m-clean
pyj "$P/docs/reports/prerelease/m-clean/readiness.json" 'd["data"]["verdict"]="ready, with risks"; d["data"]["blocking"]=[]'
pyj "$P/docs/reports/prerelease/m-clean/release.json" 'd["data"]["changes"]=[]'
chk docs/reports/prerelease/m-clean
{ [ $crc = 0 ] && ! has "$out" "BLOCK"; } && ok "control: ready + no destroy + unchecked lib -> no block, exit 0" || bad "control blocked" "$out"
mut m-rel   # readiness says ready but a destroy is unaccepted: the release rule alone blocks
pyj "$P/docs/reports/prerelease/m-rel/readiness.json" 'd["data"]["verdict"]="ready"; d["data"]["blocking"]=[]'
chk docs/reports/prerelease/m-rel
{ [ $crc = 1 ] && has "$out" "BLOCK|release: destroys"; } && ok "mutation: unaccepted destroy blocks without readiness" || bad "m-rel" "$out"
pyj "$P/docs/reports/prerelease/m-rel/release.json" 'd["data"]["changes"][0]["effect"]="adds"'
chk docs/reports/prerelease/m-rel
{ [ $crc = 0 ]; } && ok "mutation: effect adds -> no block" || bad "m-rel adds" "$out"
mut m-vuln; pyj "$P/docs/reports/prerelease/m-vuln/readiness.json" 'd["data"]["verdict"]="ready"; d["data"]["blocking"]=[]'
pyj "$P/docs/reports/prerelease/m-vuln/release.json" 'd["data"]["changes"]=[]'
V="$P/docs/reports/prerelease/m-vuln/dependencies.json"
pyj "$V" 'l=d["data"]["libraries"][0]; l["checked"]=True; l.pop("note",None); l["vulns"]=[{"id":"GHSA-example","severity":"HIGH","fixed":"2.17.1"}]'
chk docs/reports/prerelease/m-vuln
{ [ $crc = 1 ] && has "$out" "BLOCK|dependencies: log4j-core 2.14.1: GHSA-example (HIGH)"; } && ok "mutation: high vuln on a checked library blocks (case-insensitive)" || bad "m-vuln high" "$out"
pyj "$V" 'd["data"]["libraries"][0]["vulns"][0]["severity"]="critical"'; chk docs/reports/prerelease/m-vuln
[ $crc = 1 ] && ok "mutation: critical blocks" || bad "critical" "$out"
pyj "$V" 'd["data"]["libraries"][0]["vulns"][0]["severity"]="medium"'; chk docs/reports/prerelease/m-vuln
{ [ $crc = 0 ] && has "$out" "OK|dependencies"; } && ok "mutation: medium does not block" || bad "medium" "$out"
pyj "$V" 'l=d["data"]["libraries"][0]; l["vulns"][0]["severity"]="high"; l["checked"]=False; d["data"]["vulnChecked"]=True'; chk docs/reports/prerelease/m-vuln
{ [ $crc = 0 ] && has "$out" "NOTE|dependencies: 1 library not checked"; } && ok "mutation: checked:false with summary vulnChecked:true is a NOTE, never a pass or a block" || bad "unchecked" "$out"
mut m-nai; pyj "$P/docs/reports/prerelease/m-nai/readiness.json" 'd["data"]["verdict"]="not assessed in full"; d["data"]["blocking"]=[]'
pyj "$P/docs/reports/prerelease/m-nai/release.json" 'd["data"]["changes"]=[]'
chk docs/reports/prerelease/m-nai
{ [ $crc = 0 ] && has "$out" "NOTE|readiness: not assessed in full; did not run: tests"; } && ok "mutation: 'not assessed in full' is a NOTE naming the missing report, exit 0" || bad "nai" "$out"
mut m-nord; rm -f "$P/docs/reports/prerelease/m-nord/readiness.json"; pyj "$P/docs/reports/prerelease/m-nord/release.json" 'd["data"]["changes"]=[]'; chk docs/reports/prerelease/m-nord
{ [ $crc = 0 ] && has "$out" "PENDING|no readiness.json"; } && ok "mutation: readiness.json missing -> PENDING with its command, not a pass" || bad "no readiness" "$out"
out=$(run "$WORK/empty" true); mkdir -p "$WORK/empty/app"; : > "$WORK/empty/app/A.mpr"; mkdir -p "$WORK/empty/bin"; cp "$SUT" "$TK/project-bin/_common.sh" "$WORK/empty/bin/"
out=$(run "$WORK/empty" bash bin/mxcli-reports.sh check); rc=$?
{ [ $rc = 0 ] && has "$out" "PENDING|no pre-release reports yet"; } && ok "no pre-release folder -> PENDING, exit 0" || bad "empty check rc=$rc" "$out"

echo "== R4 readiness never blocks before pre-release"
cp "$FX/prerelease/readiness.json" "$D/readiness.json"; cp "$FX/prerelease/release.json" "$D/release.json"
out=$(run "$P" env STUB_FIX="$FX/module" bash bin/mxcli-reports.sh module Billing --quality-from "$FX/module/quality.json"); rc=$?
{ [ $rc = 0 ] && ! has "$out" "BLOCK"; } && ok "module run exits 0 and prints no BLOCK even beside a 'not ready' readiness.json" || bad "module blocked rc=$rc" "$out"
grep -q 'BLOCK' "$(ls -d "$P"/docs/reports/Billing/*/)summary.md" && bad "module summary has a verdict section" || ok "module summary carries no verdict section"
out=$(run "$P" env STUB_FIX="$FX/prerelease" bash bin/mxcli-reports.sh prerelease 2>&1); rc=$?
{ [ $rc = 2 ] && has "$out" "needs --against"; } && ok "prerelease without --against: usage error naming why" || bad "no --against rc=$rc" "$out"
out=$(run "$P" env STUB_FIX="$FX/prerelease" bash bin/mxcli-reports.sh prerelease --against v1.0.0 --milestone M1); rc=$?
{ [ $rc = 1 ] && has "$out" "BLOCK|readiness" && grep -q -- '--against v1.0.0 --skip map --annotations-dir docs/reports/prerelease --milestone M1' "$P/mxcli.calls"; } && ok "prerelease: one report-all run (--against, --milestone, annotations kept above the date), verdicts, exit 1" || bad "prerelease run rc=$rc" "$out"
out=$(run "$P" env STUB_FIX="$FX/prerelease" bash bin/mxcli-reports.sh prerelease --against "$WORK"); rc=$?
{ [ $rc = 2 ] && has "$out" "not a folder"; } && ok "prerelease --against <folder>: exit 2 naming the .mpr or git revision" || bad "--against folder rc=$rc" "$out"
out=$(run "$P" env STUB_FIX="$FX/prerelease" bash bin/mxcli-reports.sh prerelease --against app/App.mpr); rc=$?
[ $rc = 1 ] && ok "prerelease --against <.mpr file> still runs" || bad "--against .mpr rc=$rc" "$out"
has "$out" "9 of 9 kinds wrote JSON (report all)" && head -1 "$P/docs/reports/prerelease/$(date +%F)/summary.md" | grep -q 'ran=9 of 9' && ok "prerelease summary states the kinds: 9 of 9, marker ran=9 of 9" || bad "prerelease kinds line" "$out"
mkdir -p "$WORK/fx8"; cp "$FX"/prerelease/*.json "$WORK/fx8/"; rm "$WORK/fx8/quality.json"
P8=$(mkproj r8 "$WORK/fx8"); out=$(run "$P8" env STUB_FIX="$WORK/fx8" bash bin/mxcli-reports.sh prerelease --against v1)
D8="$P8/docs/reports/prerelease/$(date +%F)/"
{ has "$out" "8 of 9 kinds wrote JSON (report all)" && has "$out" "no JSON for: quality" && grep -q 'report all: 8 of 9 kinds wrote JSON' "${D8}summary.md" && head -1 "${D8}summary.md" | grep -q 'ran=8 of 9'; } && ok "one kind missing: 8 of 9 in the line, summary.md and marker, the missing kind named" || bad "8 of 9" "$out"

echo "== R5 BRD -> brain converter"
B="$TK/bin/brd-to-brain.sh"
out=$(bash "$B" --brd "$FX/handwritten-F001.brd.json" 2>"$WORK/conv.err"); n=$(printf '%s' "$out" | "$PY" -c 'import json,sys; d=json.load(sys.stdin); print(len(d), sum(1 for e in d if e.get("anchors")), d[0]["anchors"][0], d[0]["slice"])')
[ "$n" = "5 4 @MyFirstModule.Home_Web f001-example-home-and-feedback" ] && ok "hand-written BRD: 5 entries, 4 anchored, @Module.Element form, slice from id+title" || bad "hand-written BRD: $n"
has "$(cat "$WORK/conv.err")" "1 without" && ok "stderr counts the un-anchored use case" || bad "stderr"
out=$(bash "$B" --brd "$TK/examples/brd/F101-purchase-requests.brd.json" 2>/dev/null)
printf '%s' "$out" | "$PY" -c 'import json,sys; d=json.load(sys.stdin); a=d[0]["anchors"]; assert a==["@Procurement.Request_List","@Procurement.Request_Form"], a; assert d[1]["anchors"]==["@Procurement.Supplier_Catalogue"]' 2>"$WORK/c2.err" \
  && ok "brd-generation.md example: pages named in the use case text become anchors (Request_List matches 'Request List')" || bad "example BRD anchors" "$(cat "$WORK/c2.err")"
mkdir -p "$WORK/cp/analysis/src/knowledge-base/brd"; cp "$FX/handwritten-F001.brd.json" "$WORK/cp/analysis/src/knowledge-base/brd/F001-x.brd.json"
out=$(bash "$B" "$WORK/cp" 2>/dev/null); [ "$(printf '%s' "$out" | "$PY" -c 'import json,sys; print(len(json.load(sys.stdin)))')" = 5 ] && ok "reads BRDs through discover-brds.sh (analysis/*/knowledge-base/brd)" || bad "discovery"
mkdir -p "$WORK/elsewhere"; ln -s "$B" "$WORK/elsewhere/b2b"; ln -s "$WORK/elsewhere/b2b" "$WORK/elsewhere/b2b-chain"
out=$(cd "$WORK/elsewhere" && ./b2b-chain --brd "$FX/handwritten-F001.brd.json" 2>/dev/null); [ "$(printf '%s' "$out" | "$PY" -c 'import json,sys; print(len(json.load(sys.stdin)))' 2>/dev/null)" = 5 ] && ok "converter via a (chained) symlink from outside the toolkit finds its libs" || bad "symlinked converter"
bash "$B" "$WORK/nobrds" >/dev/null 2>&1; [ $? = 2 ] && ok "no BRDs: exit 2" || bad "no BRDs exit"

echo "== R6 wiring: module-close section 2b, gate-check Stage 6"
M="$WORK/mc"; mkdir -p "$M/bin" "$M/app"; : > "$M/app/App.mpr"; cp "$TK/project-bin/module-close.sh" "$TK/project-bin/_common.sh" "$SUT" "$M/bin/"; mkstub "$M"
printf '#!/bin/sh\ncase "$1" in lint) echo ok ;; docker) echo built ;; esac\n' > "$M/mxcli.lint"
printf '#!/bin/sh\necho "score=97.3 builds=true"\n' > "$M/bin/metrics-ledger.sh"; for s in verify-module look-ledger conformance-check theme-check model-stamp; do printf '#!/bin/sh\nexit 0\n' > "$M/bin/$s.sh"; done; chmod +x "$M/bin/"*.sh
mkdir -p "$M/.claude/loop"; cp "$FX/module/quality.json" "$M/.claude/loop/report-last.json"
( cd "$M" && STUB_FIX="$FX/module" bash bin/module-close.sh Billing >/dev/null 2>&1 )
R="$M/docs/progress/module-close/Billing.md"
{ [ -f "$R" ] && grep -q '^## 2b. mxcli reports' "$R" && grep -q 'mxcli-reports module Billing: 5 of 5 ran' "$R"; } && ok "module-close report has section 2b with the summary line" || bad "module-close 2b" "$(sed -n 1,25p "$R" 2>/dev/null)"
G="$TK/bin/gate-check.sh"
mk6() { local d="$WORK/$1"; mkdir -p "$d/docs/verification" "$d/reports/ui-reviews"; printf 'Toolkit commit: none\n\n| Stage | Decision | Status | Notes |\n|---|---|---|---|\n' > "$d/PROJECT.md"
  echo '<html>r</html>' > "$d/docs/verification/report.html"; echo '<html>r</html>' > "$d/reports/ui-reviews/ui-review-2026-11-10.html"
  : > "$d/App.mpr"; touch -d '2026-11-10 02:02:00' "$d/App.mpr"; jq '.checks|=map(select(.verdict=="pass"))' "$TK/tests/wave2/fixtures/stage6-report/report.json" > "$d/docs/report.json"
  mkdir -p "$d/bin"; echo "$d"; }
v6() { bash "$G" --no-html "$1" 6 2>&1 | grep '^Stage 6 ' | head -1; }
S=$(mk6 s6a); V=$(v6 "$S"); has "$V" PASS && has "$V" "NOTE pre-release mxcli reports not run" && ok "Stage 6, reports never run: verdict unchanged (PASS) + a note" || bad "s6 no reports: $V"
S=$(mk6 s6b); mkdir -p "$S/docs/reports/prerelease"; cp -r "$FX/prerelease" "$S/docs/reports/prerelease/2026-12-10"; V=$(v6 "$S")
{ has "$V" FAIL && has "$V" "pre-release mxcli reports block the release"; } && ok "Stage 6, real not-ready captures: FAIL naming the block" || bad "s6 block: $V"
S=$(mk6 s6c); mkdir -p "$S/docs/reports/prerelease"; cp -r "$P/docs/reports/prerelease/m-clean" "$S/docs/reports/prerelease/2026-12-10"; V=$(v6 "$S")
{ has "$V" PASS && has "$V" "pre-release reports:"; } && ok "Stage 6, clean reports: PASS" || bad "s6 clean: $V"

echo "== R5 a failing same-day re-run keeps the earlier reports"
P5=$(mkproj r5 "$FX/prerelease"); D5="$P5/docs/reports/prerelease/$(date +%F)"
run "$P5" env STUB_FIX="$FX/prerelease" bash bin/mxcli-reports.sh prerelease --against v1 >/dev/null; echo keep > "$D5/marker"
out=$(run "$P5" env STUB_FIX="$FX/prerelease" STUB_NOKINDS=all bash bin/mxcli-reports.sh prerelease --against v1); rc=$?
{ [ $rc = 0 ] && [ -f "$D5/marker" ] && [ -f "$D5/readiness.json" ] && has "$out" "kept the earlier"; } && ok "re-run that runs nothing leaves the earlier folder as it was" || bad "failed re-run rc=$rc" "$out"
ls -d "$P5"/docs/reports/prerelease/.partial-* >/dev/null 2>&1 && bad "a .partial folder was left behind" || ok "no .partial folder left behind"
out=$(run "$P5" env STUB_FIX="$FX/prerelease" bash bin/mxcli-reports.sh prerelease --against v1)
[ ! -f "$D5/marker" ] && [ -f "$D5/readiness.json" ] && ok "a re-run that runs replaces the folder" || bad "successful re-run did not replace" "$out"

echo; echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
