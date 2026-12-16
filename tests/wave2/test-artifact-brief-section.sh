#!/usr/bin/env bash
# Fixture for #950: the artifact check's module-brief row accepts a `## Module brief — <M>`
# section in architecture/build-plan.md, the form gate-check.sh (stage4_briefs_missing) and
# obligation-check.sh (_ob_find, match brief) already accept — and the three readers use one
# byte-identical heading expression, so they cannot drift apart again.
#
#   tests/wave2/test-artifact-brief-section.sh /path/to/bin/lib/artifact-check.sh
#
# Positive control: against master's artifact-check.sh, T1 reads PENDING and T4 finds two
# copies of the expression instead of three — both assertions fail.
# Input shape is the issue's repro (#950), which is the form skills/module-brief.md prescribes
# for single-module projects. Synthetic trees only — no field run is claimed here.
set -uo pipefail
LIB="${1:?usage: test-artifact-brief-section.sh /path/to/bin/lib/artifact-check.sh}"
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

echo "== T4: one heading expression, three readers =="
EXPR='sed -nE '"'"'s/^#+[[:space:]]+Module brief[[:space:]]+(—|–|-|:)[[:space:]]*([A-Za-z0-9_]+).*/\2/p'"'"
for f in "$LIB" "$TK/bin/gate-check.sh" "$TK/bin/lib/obligation-check.sh"; do
  if grep -qF -- "$EXPR" "$f"; then ok "$(basename "$f") carries the shared expression"
  else bad "$(basename "$f") lacks the byte-identical expression — the readers have drifted"; fi
done

rm -rf "$WORK"
echo ""
echo "test-artifact-brief-section: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
