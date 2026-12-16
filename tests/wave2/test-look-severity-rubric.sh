#!/usr/bin/env bash
# Usage: bash tests/wave2/test-look-severity-rubric.sh [path-to-module-review.md]   (default: skills/module-review.md)
#
# The LOOK severity rubric must name two findings, each with a severity, so two judges grade the
# same screens the same way (#967):
#   (a) demo data too thin to show a role's journey  -> P1 on a main task page, P2 elsewhere
#   (b) a page that diverges from its wireframe      -> P3 only if CONFIRMED, P2 if it makes a task
#       harder, P1 for a bare/stock page where a layout is designed, on a main task page
# Scenario (fictional "Harbor Desk" app): a manager's approval queue seeded with 1 row where the
# journey needs 3, and a Requests page that is a stock list where the wireframe designs a
# master-detail layout, divergence only ASSUMED. On master the rubric has no line for either
# (0 of 12 checks); with the rubric text all 12 hold. Subject: skills/module-review.md "Severity".
# Behavioural A/B with fresh judge agents: NOT RUN here (no field project) - this fixture is
# text-presence only and says so.
set -uo pipefail
F="${1:-skills/module-review.md}"
[ -r "$F" ] || { echo "no file $F"; exit 2; }
# the Severity block: from the 'Severity:' line to the next blank-line-separated paragraph that
# starts 'Each finding'
BLK="$(awk '/^Severity: \*\*P1\*\*/{on=1} /^Each finding:/{on=0} on' "$F" | tr '\n' ' ')"
pass=0; fail=0
chk() { # name, regex
  if grep -Eiq -e "$2" <<<"$BLK"; then pass=$((pass+1)); echo "ok   $1"; else fail=$((fail+1)); echo "FAIL $1"; fi
}
chk "thin demo data is a named finding"          'demo data too thin'
chk "thin data: P1 on a main task page"          'main task page[^.]*P1|P1[^.]*main task page'
chk "thin data: counts stated (N shown, M needed)" 'N rows shown, M'
chk "divergence: P3 only when CONFIRMED"         'P3\*\* only when a person CONFIRMED'
chk "divergence: ASSUMED does not count"         'ASSUMED.*grading itself'
chk "divergence: P2 if it makes a task harder"   'P2\*\* if[^.]*task harder'
chk "divergence: bare/stock page is P1"          'bare or stock page[^.]*P1|P1[^.]*bare or stock page'
chk "main task page defined"                     'main task page\*\* is the page its first journey'
chk "grade a page once, highest severity"        'once, at its highest severity'
chk "M sourced from seeds[] / fixture-seeding"   'seeds\[\][^.]*fixture-seeding\.md'
chk "task harder has a test (extra click/field)" 'extra click, or a field'
chk "wireframe region named"                     'Name the wireframe and region'
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
