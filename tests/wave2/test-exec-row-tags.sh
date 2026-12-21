#!/usr/bin/env bash
# Fixture for exec.sh's row identity tags (plan-enforcement slice 1, WARN-ONLY).
#
# usage: bash tests/wave2/test-exec-row-tags.sh [/path/to/exec.sh]
#
# WHY. A model write could name no row of the build plan and no change request, and nothing said
# so. project-bin/_rows.sh now resolves the identity (--urgent, --cr, a `-- rows:` header, a
# numbered file name), tags the BUILD-LOG detail cell (row: / urgent: / no-row / exempt) and WARNs
# on stderr; --urgent also appends docs/URGENT.tsv. It NEVER refuses: every case below must exit 0
# exactly where master does.
#
# Input is fictional: a scratch project built here, a stub mxcli/mxbuild. Both layouts are probed
# (single-tree, and the .mpr under app/). The BUILD-LOG row asserted on is the one exec.sh wrote.
#
# Cases: header valid / invalid / range; --cr agreed / assumed / open / unknown; numbered file name
# (in plan, not in plan); --urgent valid / too short / with --cr; exempt modes (poc, a-la-carte);
# --patch untouched; no-row WARN; no plan; URGENT.tsv ids increment and header; every exit is 0.
set -uo pipefail

TOOLKIT="$(cd "$(dirname "$0")/../.." && pwd)"
EXEC_SH="${1:-$TOOLKIT/project-bin/exec.sh}"
case "$EXEC_SH" in /*) ;; *) EXEC_SH="$PWD/$EXEC_SH" ;; esac
WORK="$(mktemp -d "${TMPDIR:-/tmp}/exec-rows.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/       /'; return 0; }
echo "== subject: $EXEC_SH"

cat > "$WORK/mxbuild" <<'MXB'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in --write-errors=*) printf '{"problems":[]}' > "${a#--write-errors=}" ;; esac; done
exit 0
MXB
mkdir -p "$WORK/jdk/bin" "$WORK/tmp"
printf '#!/usr/bin/env bash\nexit 0\n' > "$WORK/jdk/bin/java"; chmod +x "$WORK/mxbuild" "$WORK/jdk/bin/java"

# mkproj <dir> <layout single|app> <register extra lines> [noplan]
mkproj() {
  local P="$1" L="$2" extra="$3" M="$1"
  [ "$L" = app ] && M="$1/app"
  mkdir -p "$P/bin" "$P/architecture" "$M/mprcontents/84/77" "$P/mdlsource"
  printf 'not a real model\n' > "$M/Fixture.mpr"
  printf 'bson\n' > "$M/mprcontents/84/77/84776610-13b2-48cb-a265-d5e984d63129.mxunit"
  cp "$TOOLKIT/project-bin/_common.sh" "$TOOLKIT/project-bin/_position.sh" "$TOOLKIT/project-bin/restore-mpr.sh" "$P/bin/"
  [ -f "$TOOLKIT/project-bin/_rows.sh" ] && cp "$TOOLKIT/project-bin/_rows.sh" "$P/bin/"
  cp "$EXEC_SH" "$P/bin/exec.sh"
  cat > "$P/bin/snapshot-mpr.sh" <<'SNAP'
#!/usr/bin/env bash
set -e
cd "$(dirname "$0")/.."
M=.; [ -f app/Fixture.mpr ] && M=app
D=".mpr-snapshots/$(date +%Y%m%d-%H%M%S)-$$-$RANDOM"
mkdir -p "$D"; cp "$M/Fixture.mpr" "$D/Fixture.mpr"; cp -r "$M/mprcontents" "$D/mprcontents"
echo "Snapshot saved: $D"
SNAP
  chmod +x "$P/bin/"*.sh
  printf '#!/usr/bin/env bash\nexit 0\n' > "$P/mxcli"; chmod +x "$P/mxcli"
  printf 'CREATE ENTITY Orders.Thing (Name: String(50));\n' > "$P/mdlsource/plain.mdl"
  printf -- '-- rows: 16\nCREATE ENTITY Orders.Thing (Name: String(50));\n' > "$P/mdlsource/hdr.mdl"
  printf -- '-- rows: 16,17\nCREATE ENTITY Orders.Thing (Name: String(50));\n' > "$P/mdlsource/hdr2.mdl"
  printf -- '-- rows: 16-17\nCREATE ENTITY Orders.Thing (Name: String(50));\n' > "$P/mdlsource/hdrrange.mdl"
  printf -- '-- rows: 99\nCREATE ENTITY Orders.Thing (Name: String(50));\n' > "$P/mdlsource/hdrbad.mdl"
  printf -- '-- rows: 16,99\nCREATE ENTITY Orders.Thing (Name: String(50));\n' > "$P/mdlsource/hdrmix.mdl"
  printf 'CREATE ENTITY Orders.Thing (Name: String(50));\n' > "$P/mdlsource/16-orders.mdl"
  printf 'CREATE ENTITY Orders.Thing (Name: String(50));\n' > "$P/mdlsource/77-orders.mdl"
  printf 'print("patched")\n' > "$P/mdlsource/fix.py"; chmod +x "$P/mdlsource/fix.py"
  if [ "${4:-}" != noplan ]; then
    { printf '# Build plan\n\n| # | Kind | Step | Needs | Gate | Skills | State |\n|---|---|---|---|---|---|---|\n'
      printf '| 16 | BUILD | Orders domain | - | - | domain | planned |\n| 17 | BUILD | Orders pages | 16 | - | pages | planned |\n| **18** | `BUILD` | Billing | - | - | domain | planned |\n'
    } > "$P/architecture/build-plan.md"
  fi
  { printf '# Project\n\n%s\n\n## Change log\n\n' "$extra"
    printf '| CR | Date | Source | Verbatim ask | Class | Size | Entry artifact | Status | Closed-by |\n|---|---|---|---|---|---|---|---|---|\n'
    printf '| CR-01 | 2026-12-01 | typed | make the title bold \\| larger | visual | S | wireframe | agreed - approved: owner (typed) | |\n'
    printf '| CR-02 | 2026-12-01 | typed | add a VAT field | impl | S | brief | assumed | |\n'
    printf '| CR-03 | 2026-12-01 | relayed | new report | requirement | M | BRD | open | |\n'
    printf '| CR-04 | 2026-12-01 | typed | rename a label | visual | S | wireframe | applied | abc123 |\n'
    printf '| CR-05 | 2026-12-01 | typed | move a button | visual | S | wireframe | proven - journey J-1 | abc124 |\n'
    printf '| CR-06 | 2026-12-01 | typed | fix a typo | visual | S | wireframe | accepted - owner 2026-12-02 | abc125 |\n'
    printf '| CR-07 | 2026-12-01 | typed | new badge | visual | S | wireframe | refined | |\n'
  } > "$P/PROJECT.md"
  ( cd "$P" && git init -q . 2>/dev/null; printf '.mpr-snapshots/\ndocs/\n.claude/\n' > .gitignore
    git config user.name Fixture-User; git config user.email t@t
    git add -A >/dev/null 2>&1; git commit -qm fx >/dev/null 2>&1 )
}
run() {  # $1 = project dir, rest = exec.sh args; output in $WORK/out, BUILD-LOG row in $ROW
  local P="$1"; shift
  ( cd "$P" && TMPDIR="$WORK/tmp" SKIP_BASELINE=1 SP_RESTART=0 MXTK_NO_INSTALL=1 SKIP_DOCTOR=1 MXBUILD_PATH="$WORK/mxbuild" \
      JAVA_HOME="$WORK/jdk" ./bin/exec.sh "$@" ) > "$WORK/out" 2>&1
  RC=$?
  ROW="$(grep '^| ' "$P/docs/BUILD-LOG.md" 2>/dev/null | tail -1)"
}
has()  { case "$ROW" in *"$1"*) return 0 ;; esac; return 1; }
warn() { grep -q -- "$1" "$WORK/out"; }
rc0()  { [ "$RC" -eq 0 ] && ok "$1: exit 0" || bad "$1: exit $RC (master passes)" "$(tail -8 "$WORK/out")"; }

EM="Entry mode: existing-app-change"
N=0
for L in single app; do
  echo "== layout: $L"
  # --- header
  N=$((N+1)); P="$WORK/p$N"; mkproj "$P" "$L" "$EM"
  run "$P" mdlsource/hdr.mdl;      rc0 "header 16"
  has " · row: 16" && ok "header 16: tag row: 16" || bad "header 16: tag" "$ROW"
  warn "names no build-plan row" && bad "header 16: no WARN expected" || ok "header 16: no WARN"
  warn 'row-trailers.sh 16)' && ok "header 16: commit-trailer hint printed" || bad "header 16: trailer hint" "$(tail -8 "$WORK/out")"
  run "$P" mdlsource/hdr2.mdl;     rc0 "header 16,17"; has " · row: 16,17" && ok "header 16,17: tag" || bad "header 16,17: tag" "$ROW"
  run "$P" mdlsource/hdrrange.mdl; rc0 "header 16-17"; has " · row: 16,17" && ok "header range: expanded" || bad "header range" "$ROW"
  run "$P" mdlsource/hdrbad.mdl;   rc0 "header 99 (not in plan)"
  warn "names row(s) 99" && ok "header 99: WARN names the row" || bad "header 99: WARN" "$(cat "$WORK/out" | head)"
  has " · no-row" && ok "header 99: tagged no-row" || bad "header 99: tag" "$ROW"
  run "$P" mdlsource/hdrmix.mdl;   rc0 "header 16,99"
  has " · row: 16" && warn "names row(s) 99" && ok "header 16,99: valid kept, invalid warned" || bad "header 16,99" "$ROW"
  # --- no row at all
  run "$P" mdlsource/plain.mdl;    rc0 "no row"
  warn "names no build-plan row" && ok "no row: WARN" || bad "no row: WARN"
  warn 'row-trailers.sh' && bad "no row: no trailer hint expected" || ok "no row: no trailer hint"
  has " · no-row" && ok "no row: tagged no-row" || bad "no row: tag" "$ROW"
  # --- file name
  run "$P" mdlsource/16-orders.mdl; rc0 "file name 16-orders.mdl"
  has " · row: 16" && ok "file name in plan: tag row: 16" || bad "file name: tag" "$ROW"
  run "$P" mdlsource/77-orders.mdl; rc0 "file name 77-orders.mdl (not a plan row)"
  has " · no-row" && warn "names no build-plan row" && ok "file name not in plan: no-row + WARN" || bad "file name 77" "$ROW"
  # --- --cr
  run "$P" --cr CR-01 mdlsource/plain.mdl; rc0 "--cr CR-01 agreed"
  has " · cr: CR-01" && ! has "no-row" && ! warn "--cr CR-01" && ok "--cr agreed: cr: tag, no WARN, no no-row" || bad "--cr agreed" "$ROW $(grep -- '--cr' "$WORK/out")"
  run "$P" --cr CR-02 mdlsource/plain.mdl; rc0 "--cr CR-02 assumed"; has " · cr: CR-02" && ! has "no-row" && ok "--cr assumed: accepted" || bad "--cr assumed" "$ROW"
  run "$P" --cr CR-04 mdlsource/plain.mdl; rc0 "--cr CR-04 applied"; has " · cr: CR-04" && ! has "no-row" && ok "--cr applied: accepted" || bad "--cr applied" "$ROW"
  run "$P" --cr CR-03 mdlsource/plain.mdl; rc0 "--cr CR-03 open"
  warn "status 'open'" && has " · no-row" && ok "--cr open: WARN + no-row" || bad "--cr open" "$ROW $(grep '⚠' "$WORK/out")"
  run "$P" --cr CR-09 mdlsource/plain.mdl; rc0 "--cr CR-09 unknown"
  warn "CR-09 is not in PROJECT.md" && has " · no-row" && ok "--cr unknown: WARN + no-row" || bad "--cr unknown" "$ROW"
  run "$P" --cr CR-03 mdlsource/hdr.mdl; rc0 "--cr open + valid header"
  has " · row: 16" && ok "--cr open falls through to a valid header" || bad "fall-through" "$ROW"
  # --- --urgent
  rm -f "$P/docs/URGENT.tsv"
  run "$P" --urgent "checkout total wrong, customers blocked" mdlsource/plain.mdl; rc0 "--urgent valid"
  has " · urgent: checkout total wrong, customers blocked (U-01)" && ok "urgent: tag with reason and id" || bad "urgent tag" "$ROW"
  grep -q 'Urgent write U-01 logged; it owes a CR row by the module gate.' "$WORK/out" && ok "urgent: closing line printed" || bad "urgent: closing line" "$(tail -8 "$WORK/out")"
  warn "names no build-plan row" && bad "urgent: no no-row WARN expected" || ok "urgent: no no-row WARN"
  [ "$(sed -n 1p "$P/docs/URGENT.tsv")" = "$(printf 'id\twhen\twho\tmode\tscript\treason\treconciled-as')" ] && ok "URGENT.tsv header" || bad "URGENT.tsv header" "$(head -1 "$P/docs/URGENT.tsv")"
  run "$P" --urgent "second fire, same five words here" mdlsource/plain.mdl; rc0 "--urgent second"
  has "(U-02)" && grep -q '^U-02	' "$P/docs/URGENT.tsv" && ok "URGENT.tsv ids increment (U-01, U-02)" || bad "ids increment" "$(cat "$P/docs/URGENT.tsv")"
  L2="$(sed -n 2p "$P/docs/URGENT.tsv")"
  case "$L2" in U-01$'\t'*$'\t'Fixture-User$'\t'attended$'\t'plain.mdl$'\t'"checkout total wrong, customers blocked"$'\t') ok "URGENT.tsv line: who from git, mode attended, script, reason" ;; *) bad "URGENT.tsv line" "$L2" ;; esac
  run "$P" --urgent "too short" mdlsource/plain.mdl; rc0 "--urgent too short"
  warn "needs a reason of 5+ words" && has " · no-row" && ! has "urgent:" && ok "--urgent short: WARN, treated as no-row" || bad "--urgent short" "$ROW"
  [ "$(grep -c '^U-' "$P/docs/URGENT.tsv")" = 2 ] && ok "short reason not logged" || bad "short reason logged" "$(cat "$P/docs/URGENT.tsv")"
  run "$P" --urgent "too short" mdlsource/hdr.mdl; rc0 "--urgent short + header"
  has " · row: 16" && ok "short --urgent falls through to the header" || bad "short urgent + header" "$ROW"
  # --- --patch: never affected
  rm -rf "$P/docs/URGENT.tsv"
  run "$P" --patch mdlsource/fix.py; RCP=$RC
  grep -q '⚠ .*no build-plan row' "$WORK/out" && bad "--patch: no row WARN expected" || ok "--patch: no row WARN"
  run "$P" --urgent "five words are right here" --patch mdlsource/fix.py
  [ ! -f "$P/docs/URGENT.tsv" ] && ok "--patch: never writes URGENT.tsv" || bad "--patch wrote URGENT.tsv"
done

echo "== exempt modes (single-tree)"
for M in "Build type: poc" "Entry mode: a-la-carte"; do
  N=$((N+1)); P="$WORK/p$N"; mkproj "$P" single "$M"
  run "$P" mdlsource/plain.mdl; rc0 "$M"
  has " · exempt" && ok "$M: tagged exempt" || bad "$M: tag" "$ROW"
  warn "names no build-plan row" && bad "$M: no WARN expected" || ok "$M: no WARN"
done

echo "== interview mode auto lands in URGENT.tsv"
N=$((N+1)); P="$WORK/p$N"; mkproj "$P" single "$EM
Interview mode: auto"
mkdir -p "$P/.mpr-snapshots"; : > "$P/.mpr-snapshots/.build-ready-pass"
run "$P" --urgent "auto run needs a person later" mdlsource/plain.mdl; rc0 "auto + --urgent"
sed -n 2p "$P/docs/URGENT.tsv" | grep -q '	auto	' && ok "mode column says auto" || bad "mode column" "$(cat "$P/docs/URGENT.tsv" 2>/dev/null)"

echo "== no build plan"
N=$((N+1)); P="$WORK/p$N"; mkproj "$P" single "$EM" noplan
run "$P" mdlsource/hdr.mdl; rc0 "no plan, header"
has "no-row (no build plan)" && ! warn "⚠ This write" && ok "no plan: tagged, no WARN" || bad "no plan" "$ROW"

echo "== _rows.sh not installed (project not yet synced): master behaviour"
N=$((N+1)); P="$WORK/p$N"; mkproj "$P" single "$EM"; rm -f "$P/bin/_rows.sh"
run "$P" mdlsource/plain.mdl; rc0 "no _rows.sh"
has "no-row" && bad "no tag without _rows.sh" "$ROW" || ok "no tag, no WARN without _rows.sh"

echo "== --urgent with no value is a usage error (new flag only)"
run "$P" --urgent; [ "$RC" -eq 2 ] && ok "--urgent alone: exit 2" || bad "--urgent alone: exit $RC"

echo "== later lifecycle states are buildable; refined is not"
N=$((N+1)); P="$WORK/p$N"; mkproj "$P" single "$EM"
for c in CR-05 CR-06; do
  run "$P" --cr $c mdlsource/plain.mdl; rc0 "--cr $c"
  warn "--cr $c " && bad "$c: no WARN expected" "$(grep -- "--cr $c" "$WORK/out")" || ok "$c: no WARN"
  has " · cr: $c" && ! has "no-row" && ok "$c: accepted as a row" || bad "$c tag" "$ROW"
done
run "$P" --cr CR-07 mdlsource/plain.mdl; rc0 "--cr CR-07 refined"
warn "status 'refined'" && has "no-row" && ok "refined still warns" || bad "refined" "$ROW"

echo "== urgent reason: ' · ' and 'steps: ' are neutralised, the reason is kept"
rm -f "$P/docs/URGENT.tsv"
run "$P" --urgent "total wrong · customers blocked now" mdlsource/plain.mdl; rc0 "urgent with middle dot"
has "urgent: total wrong - customers blocked now (U-01)" && ok "' · ' replaced, reason kept" || bad "middle dot" "$ROW"
run "$P" --urgent "page steps: broken for all users" mdlsource/plain.mdl; rc0 "urgent with steps:"
has "urgent: page steps - broken for all users (U-02)" && ok "'steps: ' replaced, reason kept" || bad "steps:" "$ROW"
case "$ROW" in *"steps: "*"steps: "*) bad "doctor would read the reason as steps" "$ROW" ;; *) ok "only the real steps: segment remains" ;; esac

echo "== urgent write refused by the exec lock: no U-NN, no URGENT.tsv line"
N=$((N+1)); P="$WORK/p$N"; mkproj "$P" single "$EM"
bash -c 'sleep 60; :' exec.sh & HP=$!
mkdir -p "$P/.mpr-snapshots"; printf '%s %s held.mdl\n' "$HP" "$(date +%s)" > "$P/.mpr-snapshots/.exec.lock"
run "$P" --urgent "locked out but urgent anyway now" mdlsource/plain.mdl
[ "$RC" -ne 0 ] && grep -q 'exec lock' "$WORK/out" && ok "setup: refused by the lock (rc $RC)" || bad "setup: not refused by the lock" "$(tail -5 "$WORK/out")"
[ ! -f "$P/docs/URGENT.tsv" ] || [ "$(grep -c '^U-' "$P/docs/URGENT.tsv")" = 0 ] && ok "refused urgent write: no URGENT.tsv line" || bad "refused write logged" "$(cat "$P/docs/URGENT.tsv")"
grep -q 'Urgent write U-' "$WORK/out" && bad "refused write printed an id" || ok "refused write: no U-NN line"
kill "$HP" 2>/dev/null; wait "$HP" 2>/dev/null; rm -f "$P/.mpr-snapshots/.exec.lock"
run "$P" --urgent "locked out but urgent anyway now" mdlsource/plain.mdl; rc0 "retry after the refusal"
has "(U-01)" && ok "retry gets U-01 (one id, not two)" || bad "retry id" "$ROW"

echo "== golden: the BUILD-LOG rows exec.sh wrote for a fictional project (fixtures/exec-row-tags/BUILD-LOG.golden.md)"
# The golden file is a verbatim capture of this very sequence run through exec.sh on a scratch
# project (fictional names only). Compared with the time column and the step durations removed;
# `steps:` must stay the LAST segment of the cell (bin/doctor.sh reads it to the end of the cell).
norm() { grep '^| 20' "$1" | sed -E 's/^\| [^|]+\| /| /; s/steps: .*\|$/steps: N |/'; }
N=$((N+1)); P="$WORK/p$N"; mkproj "$P" single "$EM"
run "$P" mdlsource/hdr.mdl; run "$P" --cr CR-01 mdlsource/plain.mdl
run "$P" --urgent "checkout total wrong, customers blocked" mdlsource/plain.mdl
run "$P" mdlsource/plain.mdl; run "$P" --cr CR-03 mdlsource/plain.mdl
GOLD="$TOOLKIT/tests/wave2/fixtures/exec-row-tags/BUILD-LOG.golden.md"
if [ "$(norm "$P/docs/BUILD-LOG.md")" = "$(norm "$GOLD")" ]; then ok "BUILD-LOG rows match the golden capture (5 rows)"
else bad "BUILD-LOG rows differ from the golden capture" "$(diff <(norm "$GOLD") <(norm "$P/docs/BUILD-LOG.md") | head -10)"; fi
[ "$(grep -c 'steps: ' "$P/docs/BUILD-LOG.md")" = 5 ] && ! grep -q 'steps: [^|]*· ' "$P/docs/BUILD-LOG.md" && ok "steps: stays last in every cell" || bad "steps: not last"

echo "== $PASS pass, $FAIL fail"
[ "$FAIL" -eq 0 ]
