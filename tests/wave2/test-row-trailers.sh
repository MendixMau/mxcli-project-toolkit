#!/usr/bin/env bash
# Fixture for project-bin/row-trailers.sh (#969): Row:/Claims: commit trailers.
#
# usage: bash tests/wave2/test-row-trailers.sh [/path/to/row-trailers.sh]
#
# WHY. exec.sh tags a write `row: 16` in the BUILD-LOG, but the git history carried none of it. The
# script prints the trailers; a commit made with `-m "$(row-trailers.sh 16)"` must read back with
# `git log --format=%(trailers)`. Input: a fictional two-row plan written here, plus the captured
# real-shape plan tests/wave2/fixtures/build-plan-claims-real.md (claims block after a table).
# Both layouts (plan at the project root, the .mpr under app/); exit 1 + empty stdout on a
# row not in the plan or no plan; the 12-claim cap; the git round trip.
set -uo pipefail
TOOLKIT="$(cd "$(dirname "$0")/../.." && pwd)"
SUT="${1:-$TOOLKIT/project-bin/row-trailers.sh}"
case "$SUT" in /*) ;; *) SUT="$PWD/$SUT" ;; esac
SD="$(dirname "$SUT")"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/row-trailers.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/       /'; return 0; }
echo "== subject: $SUT"

mkproj() {  # $1 dir, $2 layout single|app, $3 plan file or "none"
  mkdir -p "$1/bin" "$1/architecture"
  [ "$2" = app ] && mkdir -p "$1/app/mprcontents" || mkdir -p "$1/mprcontents"
  [ "$2" = app ] && : > "$1/app/Fixture.mpr" || : > "$1/Fixture.mpr"
  cp "$SD/row-trailers.sh" "$SD/_common.sh" "$SD/_rows.sh" "$SD/_claims.sh" "$1/bin/"
  [ "$3" = none ] || cp "$3" "$1/architecture/build-plan.md"
  ( cd "$1" && git init -q . && git config user.name Fixture-User && git config user.email t@t \
    && git add -A && git commit -qm init )
}
PLAN="$WORK/plan.md"
cat > "$PLAN" <<'PL'
# Build plan - Orchard

| # | Kind | Step | Produces | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 15 | BUILD | `15-crates.mdl` | Crate entity | - | `mdl-entities.md` | built |

claims:
  F001/domainEntities/Crate/attributes/*

| 16 | BUILD | `16-orders.mdl` | Order entity | 15 | `mdl-entities.md` | planned |

claims:
  F001/domainEntities/Order/attributes/* (4)
  F001/domainEntities/Order/associations/Order_Customer

| 17 | BUILD | `17-pages.mdl` | Order page | 16 | `ui.md` | planned |

| **18** | `BUILD` | `18-many.mdl` | many claims | 17 | `x.md` | planned |

claims:
  F009/a/1
  F009/a/2
  F009/a/3
  F009/a/4
  F009/a/5
  F009/a/6
  F009/a/7
  F009/a/8
  F009/a/9
  F009/a/10
  F009/a/11
  F009/a/12
  F009/a/13
  F009/a/14
PL

run() { ( cd "$1" && shift && bash bin/row-trailers.sh "$@" ) > "$WORK/out" 2> "$WORK/err"; RC=$?; }
for L in single app; do
  echo "== layout: $L"
  P="$WORK/p-$L"; mkproj "$P" "$L" "$PLAN"
  run "$P" 16
  [ "$RC" -eq 0 ] && [ "$(sed -n 1p "$WORK/out")" = "Row: 16" ] && ok "row 16: Row line" || bad "row 16: Row line" "$(cat "$WORK/out" "$WORK/err")"
  [ "$(sed -n 2p "$WORK/out")" = "Claims: F001/domainEntities/Order/attributes/* (4), F001/domainEntities/Order/associations/Order_Customer" ] \
    && ok "row 16: its claims, in plan order, count kept, none of row 15's" || bad "row 16: claims" "$(cat "$WORK/out")"
  run "$P" 17
  [ "$RC" -eq 0 ] && [ "$(cat "$WORK/out")" = "Row: 17" ] && ok "row 17: no claims prints Row alone, exit 0" || bad "row 17" "$(cat "$WORK/out")"
  run "$P" 15,16
  [ "$(sed -n 1p "$WORK/out")" = "Row: 15,16" ] && grep -q 'Crate/attributes/\*, F001/domainEntities/Order' "$WORK/out" && ok "list 15,16: both rows' claims" || bad "list" "$(cat "$WORK/out")"
  run "$P" 15-16
  [ "$(sed -n 1p "$WORK/out")" = "Row: 15,16" ] && ok "range 15-16 expands" || bad "range" "$(cat "$WORK/out")"
  run "$P" 18
  [ "$(sed -n 1p "$WORK/out")" = "Row: 18" ] && sed -n 2p "$WORK/out" | grep -q '(+2 more)$' && [ "$(sed -n 2p "$WORK/out" | grep -o 'F009/a/' | wc -l | tr -d ' ')" = 12 ] && ok "bold row cell read; 14 claims capped at 12 + (+2 more)" || bad "row 18 cap" "$(cat "$WORK/out")"
  run "$P" 99
  [ "$RC" -eq 1 ] && [ ! -s "$WORK/out" ] && grep -q 'not numbered rows' "$WORK/err" && ok "row 99: exit 1, stdout empty, warning on stderr" || bad "row 99" "rc=$RC $(cat "$WORK/out" "$WORK/err")"
  run "$P" 16,99
  [ "$RC" -eq 0 ] && [ "$(sed -n 1p "$WORK/out")" = "Row: 16" ] && grep -q '99' "$WORK/err" && ok "16,99: valid row kept, 99 warned" || bad "16,99" "$(cat "$WORK/out" "$WORK/err")"
  run "$P" abc
  [ "$RC" -eq 1 ] && [ ! -s "$WORK/out" ] && ok "non-number: exit 1, no trailer" || bad "abc" "rc=$RC"
  # git round trip: commit with the trailers, read them back
  ( cd "$P" && echo x >> architecture/build-plan.md && git add -A \
    && git commit -q -m "Row 16: orders" -m "$(bash bin/row-trailers.sh 16)" )
  got="$(cd "$P" && git log -1 --format='%(trailers:key=Row,valueonly)' | sed '/^$/d')"
  gotc="$(cd "$P" && git log -1 --format='%(trailers:key=Claims,valueonly)' | sed '/^$/d')"
  [ "$got" = "16" ] && ok "git log reads Row: 16 back" || bad "git Row trailer" "$got"
  case "$gotc" in "F001/domainEntities/Order/attributes/* (4), "*) ok "git log reads Claims: back" ;; *) bad "git Claims trailer" "$gotc" ;; esac
  # a refused row makes an empty -m, which git drops: the commit carries no empty trailer
  ( cd "$P" && echo y >> architecture/build-plan.md && git add -A && git commit -q -m "Row 99: x" -m "$(bash bin/row-trailers.sh 99 2>/dev/null)" )
  [ -z "$(cd "$P" && git log -1 --format='%(trailers)' | sed '/^$/d')" ] && ok "unknown row: commit has no trailer" || bad "unknown row commit"
done

echo "== no plan"
P="$WORK/p-noplan"; mkproj "$P" single none
run "$P" 16
[ "$RC" -eq 1 ] && [ ! -s "$WORK/out" ] && grep -q 'no build plan' "$WORK/err" && ok "no plan: exit 1, no trailer" || bad "no plan" "rc=$RC"

echo "== captured real-shape plan (claims block after a whole table)"
P="$WORK/p-real"; mkproj "$P" single "$TOOLKIT/tests/wave2/fixtures/build-plan-claims-real.md"
run "$P" 5
[ "$RC" -eq 0 ] && [ "$(sed -n 1p "$WORK/out")" = "Row: 5" ] && sed -n 2p "$WORK/out" | grep -q '^Claims: F001/domainEntities/Dashboard/attributes/\* (3), ' && ok "real plan: row 5 carries the block that follows its table" || bad "real plan row 5" "$(cat "$WORK/out")"
run "$P" 1
[ "$RC" -eq 0 ] && [ "$(cat "$WORK/out")" = "Row: 1" ] && ok "real plan: row 1 prints Row alone" || bad "real plan row 1" "$(cat "$WORK/out")"

echo; echo "row-trailers: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
