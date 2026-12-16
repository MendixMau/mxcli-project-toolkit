#!/usr/bin/env bash
# Fixture for #950: the artifact check's module-brief row accepts a `## Module brief — <M>`
# section in architecture/build-plan.md, the form gate-check.sh (stage4_briefs_missing) and
# obligation-check.sh (_ob_find, match brief) already accept — and the three readers use one
# byte-identical heading expression, so they cannot drift apart again.
#
# usage: tests/wave2/test-artifact-brief-section.sh bin/lib/artifact-check.sh   (run-all.sh resolves the subject from this line)
#
# Positive control: against master's artifact-check.sh, T1 reads PENDING and T4 finds two
# copies of the expression instead of three — both assertions fail.
# Input shape is the issue's repro (#950), which is the form skills/module-brief.md prescribes
# for single-module projects. Synthetic trees only — no field run is claimed here.
set -uo pipefail
LIB="${1:?usage: test-artifact-brief-section.sh /path/to/artifact-check.sh}"
LIB="$(cd "$(dirname "$LIB")" && pwd)/$(basename "$LIB")"
TK="$(cd "$(dirname "$LIB")/../.." && pwd)"
WORK="$(mktemp -d /tmp/artbrief.XXXXXX)"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }

mk() {
  local d="$WORK/$1"; mkdir -p "$d/architecture"
  printf '# PROJECT.md — fixture\nEntry mode: requirements-driven\n' > "$d/PROJECT.md"
  printf '# Build plan\n\n| # | Kind | What |\n|---|---|---|\n| 1 | BRIEF | Loans |\n' > "$d/architecture/build-plan.md"
  echo "$d"
}
brief_line() { ( . "$LIB"; MXTK_ROWS_UPTO=4 mxtk_artifacts_report "$1" ) 2>&1 | grep -E '^Artifact module-brief ' | head -1; }

echo "== T1: brief merged into the plan as a section — PRESENT =="
P="$(mk t1)"
printf '\n## Module brief — Loans\n### Access table\n| role | x |\n## Ready-check\n- [x] done\n' >> "$P/architecture/build-plan.md"
L="$(brief_line "$P")"
case "$L" in *"PRESENT"*"build-plan.md"*) ok "section form reads PRESENT" ;; *) bad "section form: $L" ;; esac

echo "== T2: neither a file nor a section — still PENDING (control) =="
P="$(mk t2)"
L="$(brief_line "$P")"
case "$L" in *"PENDING"*) ok "absent brief still PENDING" ;; *) bad "absent brief: $L" ;; esac
case "$L" in *"gate-check.sh:1121"*) bad "stale consumer citation gate-check.sh:1121 still printed" ;; *) ok "consumer cites functions, not the stale line" ;; esac

echo "== T3: separate brief file — PRESENT, and the file wins over the plan =="
P="$(mk t3)"; mkdir -p "$P/architecture/modules/Loans"
printf '# Module brief — Loans\nbody\n' > "$P/architecture/modules/Loans/module-brief.md"
printf '\n## Module brief — Loans\nx\n' >> "$P/architecture/build-plan.md"
L="$(brief_line "$P")"
case "$L" in *"PRESENT"*"module-brief.md"*) ok "file form reads PRESENT" ;; *) bad "file form: $L" ;; esac

echo "== T3b: a heading that only mentions briefs is not a brief =="
P="$(mk t3b)"
printf '\n## Module briefs to write later\nx\n' >> "$P/architecture/build-plan.md"
L="$(brief_line "$P")"
case "$L" in *"PENDING"*) ok "'Module briefs to write later' is not a brief" ;; *) bad "false positive: $L" ;; esac

echo "== T4: one heading expression in every shell reader (gate-check.sh carries it in stage4_briefs_missing, its ledger reader and check_build_ready) =="
EXPR='sed -nE '"'"'s/^#+[[:space:]]+Module brief[[:space:]]+(—|–|-|:)[[:space:]]*([A-Za-z0-9_]+).*/\2/p'"'"
for f in "$LIB" "$TK/bin/gate-check.sh" "$TK/bin/lib/obligation-check.sh"; do
  if grep -qF -- "$EXPR" "$f"; then ok "$(basename "$f") carries the shared expression"
  else bad "$(basename "$f") lacks the byte-identical expression — the readers have drifted"; fi
done
# No brief reader may keep a private, narrower heading pattern (build-ready used '^## +Module brief +(—|-) +').
n="$(grep -c -F -- "$EXPR" "$TK/bin/gate-check.sh")"
[ "$n" -ge 3 ] && ok "gate-check.sh: all three brief readers use it ($n)" || bad "gate-check.sh: only $n reader(s) use the shared expression; expected 3"
grep -nE "Module brief \+\(—\|-\)" "$TK/bin/gate-check.sh" "$LIB" "$TK/bin/lib/obligation-check.sh" >/dev/null \
  && bad "a narrower private brief pattern is still present" || ok "no narrower private brief pattern left"
# The Python reader (progress-report.py) cannot share the sed text; it must accept the same forms.
. "$TK/bin/lib/portable.sh"; PY="$(resolve_py || true)"   # a name on PATH is not an interpreter on Windows
if [ -n "$PY" ]; then
  # The path goes in as an argument, never pasted into the -c code: MSYS converts argv paths for
  # native Windows Python, not paths inside a string (review of #958).
  for h in '## Module brief — Loans' '### Module brief – Loans' '## Module brief - Loans' '## Module brief : Loans' 'NOT ## Module briefs to write later'; do
    want=0; case "$h" in NOT\ *) want=1; h="${h#NOT }" ;; esac
    printf '%s\n' "$h" | "$PY" -c 'import re,sys
src=open(sys.argv[1],encoding="utf-8").read()
rx=eval(re.search(r"BRIEF_SECTION_RE = (re\.compile\(.*\))",src).group(1))
sys.exit(0 if rx.search(sys.stdin.read()) else 1)' "$TK/project-bin/progress-report.py"
    got=$?
    if [ "$got" -eq "$want" ]; then ok "progress-report.py $( [ $want -eq 0 ] && echo accepts || echo rejects ): $h"
    else bad "progress-report.py $( [ $want -eq 0 ] && echo rejects || echo accepts ): $h"; fi
  done
fi

rm -rf "$WORK"
echo ""
echo "test-artifact-brief-section: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
