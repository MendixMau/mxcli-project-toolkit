#!/usr/bin/env bash
# test-path-spaces.sh — a project path holding a space, or reached through a symlink, reads the same
# as a plain one (#920, #921, #927; #919 is in test-obligation-prototype-look.sh T13, #935 in
# test-app-restart.sh).
#
# Usage: bash tests/wave2/test-path-spaces.sh [path-to-gate-check.sh]
#
# WHY: macOS home folders and OneDrive ("… - Company") put spaces in project paths, and the
# documented workaround for that (a space-free symlink) hit a second bug. On master:
#   T1 (#920)  build-ready through a symlinked root: "✗ no wireframes", "✗ no design system" —
#              find's default -P does not enter a symlink named as its start point.
#   T2 (#921)  init-project.sh on "My Project/My App": the Wiring "Project MPR" cell read
#              `<name>.mpr` (GNU basename: extra operand) or split over three lines (macOS).
#   T3 (#927)  check-design-portability.sh / check-page-shell.sh / check-portability.sh given a
#              spaced absolute path: "inspected ZERO", or the spaced file dropped from a mixed pair.
# Every case also runs the space-free twin, which must read the same (no behaviour change there).
set -uo pipefail
GATE="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../bin" && pwd)/gate-check.sh}"
case "$GATE" in /*) ;; *) GATE="$PWD/$GATE" ;; esac
TK="$(cd "$(dirname "$GATE")/.." && pwd)"
export MXTK_LEAKGUARD_DENYFILE="${TMPDIR:-/tmp}/mxtk-fixture-denylist.$$"
export MXTK_NO_GUIDE=1 MXTK_NO_REPORT_OPEN=1
WORK="$(mktemp -d "${TMPDIR:-/tmp}/pathsp.XXXXXX")" || exit 2
WORK="$(cd "$WORK" && pwd -P)"
trap '[ -n "${KEEP:-}" ] || rm -rf "$WORK" "$MXTK_LEAKGUARD_DENYFILE"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 — missing '$3' in: $(printf '%s' "$2" | tail -3)" ;; esac; }
echo "== subject: $GATE"

echo "== T1 (#920): build-ready through a symlinked project root finds the wireframes and the design system =="
P="$WORK/My Project"; mkdir -p "$P/design/wireframes"
printf '# PROJECT.md\n\nToolkit commit: none\n' > "$P/PROJECT.md"
printf '<html></html>\n' > "$P/design/wireframes/a.html"
printf ':root{}\n' > "$P/design/ds.css"
ln -s "$P" "$WORK/app"
for root in "$P" "$WORK/app"; do
  out="$("$GATE" --no-html "$root" build-ready 2>&1)"
  has "wireframes present via ${root#"$WORK"/}" "$out" "✓ wireframes present"
  has "design system present via ${root#"$WORK"/}" "$out" "✓ design system present"
done

echo "== T2 (#921): init-project.sh on a spaced path writes one Project MPR cell naming the model =="
for d in "My Project/My App" "plain/app"; do
  Q="$WORK/init/$d"; mkdir -p "$Q" "$WORK/home/.claude"; : > "$Q/Model.mpr"
  CLAUDE_CONFIG_DIR="$WORK/home/.claude" bash "$TK/bin/init-project.sh" "$Q" </dev/null >"$WORK/init.out" 2>&1 \
    || { bad "init-project.sh exited non-zero on '$d': $(tail -3 "$WORK/init.out")"; continue; }
  row="$(grep -n '^| Project MPR |' "$Q/CLAUDE.local.md" 2>/dev/null)"
  [ "$(printf '%s\n' "$row" | grep -c .)" = 1 ] && case "$row" in *'| `Model.mpr` | The model file |') true ;; *) false ;; esac \
    && ok "'$d': | Project MPR | \`Model.mpr\` | on one line" || bad "'$d': Project MPR row is: $row"
  grep -q 'extra operand' "$WORK/init.out" && bad "'$d': basename complained: $(grep 'extra operand' "$WORK/init.out" | head -1)" || ok "'$d': no basename error"
done

echo "== T3 (#927): checkers given a spaced absolute path inspect it (alone and in a mixed pair) =="
S="$WORK/with space"; N="$WORK/nospace"
for d in "$S" "$N"; do mkdir -p "$d/theme/web" "$d/design/wireframes" "$d/mdlsource" "$d/sh"
  printf '.probe {\n  font-size: 1.6rem;\n}\n' > "$d/theme/web/_probe.scss"
  printf -- '-- no page here\n' > "$d/mdlsource/01.mdl"
  printf '#!/usr/bin/env bash\necho ok\n' > "$d/sh/clean.sh"
done
out="$(cd "$S" && bash "$TK/project-bin/check-design-portability.sh" "$S/theme/web/_probe.scss" 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "check-design-portability: spaced absolute path → exit 1 (the rem violation)" || bad "check-design-portability spaced: exit $rc: $(printf '%s' "$out" | tail -2)"
out="$(cd "$N" && bash "$TK/project-bin/check-design-portability.sh" "$S/theme/web/_probe.scss" "$N/theme/web/_probe.scss" 2>&1)"
has "check-design-portability: mixed pair → both stylesheets inspected" "$out" "across 2 stylesheet(s)"
out="$(cd "$S" && bash "$TK/project-bin/check-design-portability.sh" 2>&1)"
has "check-design-portability: no arguments, run from a spaced root → the default partial is read" "$out" "across 1 stylesheet(s)"
out="$(cd "$S" && bash "$TK/project-bin/check-page-shell.sh" "$S/mdlsource/01.mdl" 2>&1)"
has "check-page-shell: spaced absolute path → the file is read" "$out" "1 file(s) read"
out="$(cd "$N" && bash "$TK/project-bin/check-page-shell.sh" "$S/mdlsource/01.mdl" "$N/mdlsource/01.mdl" 2>&1)"
has "check-page-shell: mixed pair → both files read" "$out" "2 file(s) read"
out="$(bash "$TK/bin/check-portability.sh" "$S/sh" "$N/sh" 2>&1)"
has "check-portability: a spaced directory and a plain one → both walked" "$out" "clean — 2 file(s) inspected"

echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
