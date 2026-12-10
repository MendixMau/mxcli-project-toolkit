#!/usr/bin/env bash
# test-exec-ui-advisory.sh — a UI exec prints the LOOK-owed total and runs check-page-shell.sh as an
# ADVISORY check, tagging its BUILD-LOG row (#858 option 2; the exec half of #860).
#
# usage: bash tests/wave2/test-exec-ui-advisory.sh [path-to-exec.sh]
#
#   A  page script, no design/wireframes/  -> "LOOK owed: 5 of 5", row "shell: NOT RUN (no design/wireframes)"
#   B  page script, one of its two pages wireframed -> row "shell: 1 violation(s) · no-wireframe:Demo_List",
#      the violation printed; exit 0 and the MXTK-RESULT line byte-identical to a non-UI clean apply
#   C  ALTER PAGE only (no CREATE PAGE), wireframes present -> "shell: NOT RUN (no CREATE PAGE)"
#   D  entity script (not UI)               -> no LOOK-owed line, no shell tag
#   E  page script whose gate fails (restored) -> no shell tag, no LOOK-owed line: nothing was built
#   F  a seen screenshot of a page lowers the owed count (look-ledger.sh's own SEEN join)
#   Every case: exit code and MXTK-RESULT line as before this change (WARN only).
#
# GOLDEN INPUT: the page scripts and the wireframe are the toolkit's real page-fidelity fixtures
# (tests/wave2/fixtures/page-fidelity-mocks/, provenance in its CAPTURE.md); check-page-shell.sh
# itself runs, so its output is never hand-written. Synthetic project: stub mxcli / mxbuild / java.
set -uo pipefail

TOOLKIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUBJECT="${1:-$TOOLKIT/project-bin/exec.sh}"
case "$SUBJECT" in /*) ;; *) SUBJECT="$PWD/$SUBJECT" ;; esac
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/exec-uiadv.XXXXXX")" && pwd -P)" || exit 2
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1${2:+: $2}"; }
echo "== subject: $SUBJECT"

PFM="$TOOLKIT/tests/wave2/fixtures/page-fidelity-mocks"
P="$WORK/proj"
mkdir -p "$P/bin" "$P/mprcontents" "$P/mdlsource" "$WORK/jdk/bin"
printf 'not a real model\n' > "$P/Fixture.mpr"
printf 'bson\n' > "$P/mprcontents/a.mxunit"
cat "$PFM/commented-template.mdl" "$PFM/demo-list.mdl" > "$P/mdlsource/pages.mdl"   # Sales.OrderInbox + Demo.Demo_List
cp "$PFM/bind-contract-alter.mdl" "$P/mdlsource/alter.mdl"
printf 'CREATE ENTITY Mod.Thing (Name: String);\n' > "$P/mdlsource/entity.mdl"
for f in _common.sh restore-mpr.sh look-ledger.sh check-page-shell.sh; do cp "$TOOLKIT/project-bin/$f" "$P/bin/"; done
cp "$SUBJECT" "$P/bin/exec.sh"
cat > "$P/bin/snapshot-mpr.sh" <<'SNAP'
#!/usr/bin/env bash
set -e
cd "$(dirname "$0")/.."
D=".mpr-snapshots/$(date +%Y%m%d-%H%M%S)-$$-$RANDOM"
mkdir -p "$D"; cp Fixture.mpr "$D/"; cp -r mprcontents "$D/"
echo "Snapshot saved: $D"
SNAP
cat > "$P/bin/lint-gate.sh" <<'LG'
#!/usr/bin/env bash
echo PASS; exit 0
LG
cat > "$P/mxcli" <<'MXCLI'
#!/usr/bin/env bash
D="$(cd "$(dirname "$0")" && pwd)"
case "${1:-}" in
  exec) echo "written by the script" >> "$D/Fixture.mpr"; echo "x" >> "$D/mprcontents/a.mxunit"; echo "fake mxcli exec"; exit 0 ;;
esac
exit 0
MXCLI
cat > "$WORK/mxbuild" <<'MXB'
#!/usr/bin/env bash
n=$(( $(cat "$MXB_N" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$MXB_N"
mode="$(printf '%s\n' "$MXB_MODES" | tr ',' '\n' | sed -n "${n}p")"; mode="${mode:-ok}"
err=""; for a in "$@"; do case "$a" in --write-errors=*) err="${a#--write-errors=}" ;; esac; done
case "$mode" in
  ok)  [ -n "$err" ] && printf '{"problems":[]}' > "$err"; exit 0 ;;
  err) [ -n "$err" ] && printf '{"problems":[{"severity":"Error","code":"CE0001","message":"boom","element":{"document":"M.X"}}]}' > "$err"; exit 1 ;;
esac
MXB
printf '#!/usr/bin/env bash\nexit 0\n' > "$WORK/jdk/bin/java"
chmod +x "$P/bin/"*.sh "$P/mxcli" "$WORK/mxbuild" "$WORK/jdk/bin/java"
( cd "$P" && git init -q . && printf '.mpr-snapshots/\ndocs/\n.claude/\ndesign/\n' > .gitignore && git add -A \
  && git -c user.email=t@t -c user.name=t commit -qm fixture ) >/dev/null 2>&1

LOG="$P/docs/BUILD-LOG.md"
OWED="$P/.claude/loop/look/owed.tsv"
# run <label> <script> <mxbuild modes> — resets model, BUILD-LOG and the look ledger (3 old owed
# pages), keeps design/ as the case set it; prints the exit code
run() {
  ( cd "$P" && git checkout -q -- Fixture.mpr mprcontents && rm -rf .mpr-snapshots docs .claude ) >/dev/null 2>&1
  mkdir -p "${OWED%/*}"
  for i in 1 2 3; do printf '1700000000\t2023-11-14T22:13:20Z\tSales.Old%s\tmdlsource/old.mdl\n' "$i" >> "$OWED"; done
  [ -n "${SEEN_ROW:-}" ] && printf '%s\n' "$SEEN_ROW" > "${OWED%/*}/seen.tsv"
  rm -f "$WORK/n"; mkdir -p "$WORK/tmp"
  ( cd "$P" && TMPDIR="$WORK/tmp" SP_RESTART=0 MXTK_NO_INSTALL=1 MXB_N="$WORK/n" MXB_MODES="$3" \
      MXBUILD_PATH="$WORK/mxbuild" JAVA_HOME="$WORK/jdk" ./bin/exec.sh "$2" ) >"$WORK/out.$1" 2>&1
  echo $?
}
row() { tail -1 "$LOG" 2>/dev/null; }
CLEAN="MXTK-RESULT exec verdict=applied applied=yes verified=yes lint_new=0 exit=0"
result() { grep '^MXTK-RESULT ' "$WORK/out.$1"; }

echo "== D: entity script (not UI): nothing new =="
RC=$(run D mdlsource/entity.mdl ok,ok)
[ "$RC" -eq 0 ] && ok "D: exit 0" || bad "D rc=$RC" "$(tail -5 "$WORK/out.D")"
[ "$(result D)" = "$CLEAN" ] && ok "D: MXTK-RESULT unchanged" || bad "D: RESULT" "$(result D)"
grep -q 'LOOK owed' "$WORK/out.D" && bad "D: a non-UI exec printed LOOK owed" || ok "D: no LOOK-owed line"
case "$(row)" in *"shell:"*|*no-wireframe*) bad "D: non-UI row tagged" "$(row)" ;; *) ok "D: row carries no shell tag" ;; esac

echo "== A: page script, no design/wireframes/ =="
RC=$(run A mdlsource/pages.mdl ok,ok)
[ "$RC" -eq 0 ] && ok "A: exit 0 (advisory)" || bad "A rc=$RC" "$(tail -5 "$WORK/out.A")"
[ "$(result A)" = "$CLEAN" ] && ok "A: MXTK-RESULT identical to a non-UI clean apply" || bad "A: RESULT" "$(result A)"
grep -q '^  LOOK owed: 5 of 5 built page(s)' "$WORK/out.A" && ok "A: LOOK owed: 5 of 5 (3 old + 2 this script)" \
  || bad "A: LOOK-owed line" "$(grep -n 'LOOK' "$WORK/out.A")"
case "$(row)" in *" · shell: NOT RUN (no design/wireframes)"*) ok "A: row says shell: NOT RUN (no design/wireframes)" ;;
                 *) bad "A: row" "$(row)" ;; esac

echo "== B: one of the two pages has a wireframe =="
mkdir -p "$P/design/wireframes"; cp "$PFM/commented-template.html" "$P/design/wireframes/OrderInbox.html"
RC=$(run B mdlsource/pages.mdl ok,ok)
[ "$RC" -eq 0 ] && ok "B: exit 0 with a violation (WARN only)" || bad "B rc=$RC" "$(tail -5 "$WORK/out.B")"
[ "$(result B)" = "$CLEAN" ] && ok "B: MXTK-RESULT unchanged" || bad "B: RESULT" "$(result B)"
case "$(row)" in *" · shell: 1 violation(s) · no-wireframe:Demo_List"*) ok "B: row tags shell: 1 violation(s) · no-wireframe:Demo_List" ;;
                 *) bad "B: row" "$(row)" ;; esac
grep -q 'page OrderInbox is built full-bleed' "$WORK/out.B" && ok "B: the violation is printed" \
  || bad "B: violation not printed" "$(grep -n 'shell' "$WORK/out.B")"
_r="$(row)"; case "$_r" in *"steps: "*"shell:"*) bad "B: shell tag after steps: (doctor.sh reads steps: to the cell end)" "$_r" ;;
                          *) ok "B: steps: stays the last token" ;; esac
[ "$(printf '%s' "$_r" | tr -cd '|' | wc -c | tr -d ' ')" = 6 ] && ok "B: row keeps its 5 cells" || bad "B: cell count" "$_r"

echo "== C: ALTER PAGE only =="
RC=$(run C mdlsource/alter.mdl ok,ok)
[ "$RC" -eq 0 ] && ok "C: exit 0" || bad "C rc=$RC" "$(tail -5 "$WORK/out.C")"
case "$(row)" in *" · shell: NOT RUN (no CREATE PAGE)"*) ok "C: row says shell: NOT RUN (no CREATE PAGE)" ;;
                 *) bad "C: row" "$(row)" ;; esac
grep -q '^  LOOK owed: ' "$WORK/out.C" && ok "C: LOOK-owed line printed" || bad "C: no LOOK-owed line"

echo "== E: page script whose gate fails: restored =="
RC=$(run E mdlsource/pages.mdl ok,err)
[ "$RC" -eq 1 ] && ok "E: exit 1, as before" || bad "E rc=$RC" "$(tail -5 "$WORK/out.E")"
grep -q 'LOOK owed' "$WORK/out.E" && bad "E: a restored exec printed LOOK owed" || ok "E: no LOOK-owed line"
case "$(row)" in *"shell:"*) bad "E: restored row tagged" "$(row)" ;; *) ok "E: restored row carries no shell tag" ;; esac

echo "== F: a seen screenshot lowers the count =="
_png="$WORK/demo_list_1280.png"; printf 'png' > "$_png"
_future=$(( $(date +%s) + 3600 ))
RC=$(SEEN_ROW="$(printf '%s\t%s\t%s\t%s\t%s' "$_future" x "$_png" "$_future" sha)" run F mdlsource/pages.mdl ok,ok)
grep -q '^  LOOK owed: 4 of 5 built page(s)' "$WORK/out.F" && ok "F: LOOK owed: 4 of 5" \
  || bad "F: LOOK-owed line" "$(grep -n 'LOOK' "$WORK/out.F")"
rm -rf "$P/design"

echo; echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
