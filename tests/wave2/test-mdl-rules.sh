#!/usr/bin/env bash
# Fixture for bin/mdl-rules.sh — the per-statement-kind MDL rules lookup (lazy-load PR 2).
#
# Usage: bash tests/wave2/test-mdl-rules.sh bin/mdl-rules.sh
#
# Golden input is real: the skills themselves (their headings, STOP table and register), and for
# --for the repo's own .mdl files — a native-bughunt repro captured from a real 9.24.2 app (entity +
# page), the workflow example, an mdl-scan STOP-16 fixture (access) and an app-analysis microflow.
# Read-only on the toolkit tree: the drift and coverage cases run on a copy in a temp dir.
#   T1  each kind prints its own sections, none of another kind's, and a closing n/n that adds up;
#       the output equals skills/generated/rules-<kind>.md byte for byte
#   T2  --for on a mixed page+entity script finds both kinds and prints what `entity page` prints
#   T3  --for on workflow, access and microflow scripts finds those kinds
#   T4  unknown kind / missing --for file: exit 2, nothing on stdout
#   T5  a heading the table names that is gone: exit 1, loud on stderr, NOTHING on stdout
#   T6  --check: clean on the tree; DRIFTED after a skill edit; COVERAGE after a new unmapped gotcha
#   T7  --for whose classifier fails (no project-bin/exec.sh): exit 1, NOTHING on stdout   (review F1)
#   T8  a register ERE that matches no row: --check and the kind lookup both fail          (review F2)
#   T9  a new `##` section no kind selects, or an exclusion naming a gone heading: --check fails (F3)
#   T10 --for maps exec.sh's `action` and `mapping` subjects to microflow, a demo user to access
#   T11 a `# comment` inside a code fence does not end a section; a repeated kind is labelled once
#   T12 an unclosed code fence fails --check and the lookup, never hides the sections after it
#   T13 build-ready item 2 (UI-quality routing) does not flip to FAIL after sync renders the new
#       baseline block, on a single-tree and a two-tree (.mpr under app/) layout; an old table that
#       still names ui-preflight-pages passes; a CLAUDE.local.md with neither still fails
#   T14 the core is skills/mdl-deltas-card.md (2026-11-23): `any` prints the card and none of the
#       preflight; every other kind still prints the preflight's header, Step 0, full rows 21–23, every-script
#       gotchas and Final self-check (kind `script`); n/n counts each STOP number once; the pre-rewording
#       rows 21/23 are archived; the core stays under 800 words
#   T16 card row M8 (#994): `limit 1` binds a list, use `first`; prints for microflow, not page; the
#       row says it is a field report not reproduced on v0.33.1 (no capture exists, none faked)
#   T15 text above a file's first `##` that no `top` row selects and no "(top)" exclude names fails
#       --check (the header the first #833 draft dropped unseen)
set -uo pipefail

SUT="${1:?usage: test-mdl-rules.sh /path/to/bin/mdl-rules.sh}"
case "$SUT" in /*) ;; *) SUT="$PWD/$SUT" ;; esac
TK="$(cd "$(dirname "$SUT")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/test-mdl-rules.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/       /'; }
has() { grep -qF -- "$2" <<<"$1"; }   # here-string: a pipe into grep -q dies of SIGPIPE under pipefail

# STOP rows of one Kind, read straight from a table (the fixture's own denominator), as STOP numbers:
# the card's table (the core: its `any` rows always) and the preflight's (with every kind: its `any`
# rows and that kind's). A number in both tables is one row to check, so the count is of unique numbers.
ids_of() { awk -v k="$1" -v h="$2" 'index($0, "## " h) == 1 {on=1;next} on&&/^## /{exit}
  on&&/^\|/{n=split($0,c,"|"); x=c[n-1]; gsub(/^[ \t]+|[ \t]+$/,"",x); if(x==k){id=c[2]; gsub(/^[ \t]+/,"",id); sub(/[ \t].*/,"",id); print id}}' "$3"; }
CARDF="$TK/skills/mdl-deltas-card.md"; PREF="$TK/skills/learned-mdl-preflight.md"
stop_union() { { ids_of any "The rows" "$CARDF"; ids_of "$1" "The rows" "$CARDF"
                 ids_of any "The checklist" "$PREF"; ids_of "$1" "The checklist" "$PREF"; } | LC_ALL=C sort -u | wc -l | tr -d ' '; }
ANY="$(ids_of any "The rows" "$CARDF" | LC_ALL=C sort -u | wc -l | tr -d ' ')"

echo "== T1: each kind — its own sections, nothing of another kind's, n/n adds up, equals the generated file =="
#        kind      must contain (a source line)                           must not contain
for spec in "page|skills/ui-preflight-pages.md|skills/microflow-preflight.md" \
            "microflow|skills/microflow-preflight.md|skills/ui-preflight-pages.md" \
            "access|skills/security-is-not-a-later-script.md|skills/ui-preflight-pages.md" \
            "workflow|| 18 | Write **any workflow MDL**|skills/microflow-preflight.md" \
            "entity|**Enumeration values named with reserved words**|skills/ui-preflight-pages.md" \
            "any|skills/mdl-deltas-card.md|skills/retesting-learned-rules.md"; do
  k="${spec%%|*}"; rest="${spec#*|}"; want="${rest%|*}"; not="${rest##*|}"
  [ "$k" = workflow ] && { want="| 18 | Write **any workflow MDL**"; }
  OUT="$(bash "$SUT" "$k" 2>&1)"; RC=$?
  exp="$ANY"; [ "$k" = any ] || exp="$(stop_union "$k")"
  last="$(printf '%s\n' "$OUT" | tail -1)"
  if [ "$RC" -eq 0 ] && has "$OUT" "$want" && ! has "$OUT" "> Source: \`$not\`" \
     && [ "$last" = "Rules for kinds any$([ "$k" = any ] || printf ', %s' "$k"): STOP rows $exp/$exp listed" ]; then
    ok "$k: exit 0, has '$want', lacks $not, closes '$last'"
  else
    bad "$k: rc=$RC last='$last' expected $exp/$exp" "$(printf '%s\n' "$OUT" | grep -E '^mdl-rules|^> Source' | head -12)"
  fi
  if [ "$OUT" = "$(cat "$TK/skills/generated/rules-$k.md" 2>/dev/null)" ]; then
    : # equality is reported once below
  else
    bad "$k: output differs from skills/generated/rules-$k.md (run bin/mdl-rules.sh --render)"
  fi
  # every core part (the card) is in every kind's output; the every-script part in every kind but `any`
  for core in "## The rows" "| 21 |" "| 22 |" "| 23 |" "## When this card is not enough"; do
    has "$OUT" "$core" || bad "$k: core part missing: $core"
  done
  if [ "$k" != any ]; then
    for sp in "## The ladder" "## Step 0 — choose the write mode" "## Final self-check" "## Every-script gotchas" "bin/describe-baseline.sh stamp" "Never \`--no-check\`"; do
      has "$OUT" "$sp" || bad "$k: every-script part missing: $sp"
    done
  fi
done
[ "$FAIL" -eq 0 ] && ok "all six outputs equal their generated files and carry the core"

echo "== T2: --for on a real mixed page+entity script =="
MIX="$TK/pipelines/mendix-mpr/samples/fsm-template-9.24.2/native-bughunt/D2-page-repeater-content.mdl"
OUT="$(bash "$SUT" --for "$MIX" 2>&1)"; RC=$?
REF="$(bash "$SUT" entity page 2>&1)"
body() { printf '%s\n' "$1" | sed -n '/^> Source/,$p'; }
if [ "$RC" -eq 0 ] && [ "$(printf '%s\n' "$OUT" | head -1)" = "# MDL rules for kinds: any, entity, page" ] \
   && has "$OUT" "writes: entity page. Also: module (core rules only)." && [ "$(body "$OUT")" = "$(body "$REF")" ]; then
  ok "--for $(basename "$MIX"): kinds entity+page (module named as core-only), same rules as 'entity page'"
else
  bad "--for mixed: rc=$RC" "$(printf '%s\n' "$OUT" | head -5)"
fi
has "$OUT" "skills/ui-preflight-pages.md" && has "$OUT" "**Enumeration values named with reserved words**" \
  && ! has "$OUT" "> Source: \`skills/microflow-preflight.md\`" \
  && ok "mixed: page and entity sections present, microflow sections absent" \
  || bad "mixed: wrong sections"

echo "== T3: --for finds workflow, access and microflow on real scripts =="
for spec in "skills/build/workflow-example.mdl|workflow" \
            "tests/wave2/fixtures/mdl-scan/STOP-16.bad.mdl|access" \
            "fixtures/app-analysis/facts/mdl/Orders.SUB_TxPerItem.mdl|microflow"; do
  f="${spec%%|*}"; k="${spec##*|}"
  H="$(bash "$SUT" --for "$TK/$f" 2>/dev/null | head -1)"
  case "$H" in "# MDL rules for kinds: any"*", $k"*|"# MDL rules for kinds: any, $k") ok "$f → $H" ;;
    *) bad "$f: expected kind $k, got '$H'" ;; esac
done

SE="$TK/tests/wave2/fixtures/mxpatch/capture-se.mdl"   # a real capture: one scheduled event, no rule kind
O="$(bash "$SUT" --for "$SE" 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && [ "$(printf '%s\n' "$O" | head -1)" = "# MDL rules for kinds: any" ] && has "$O" "Also: event (core rules only)." \
  && ok "a script with no rule kind (scheduled event): core only, and the event is named" || bad "core-only --for: rc=$RC" "$(printf '%s\n' "$O" | head -4)"

echo "== T4: usage errors print nothing to stdout =="
O="$(bash "$SUT" bogus 2>/dev/null)"; RC=$?
[ "$RC" -eq 2 ] && [ -z "$O" ] && ok "unknown kind: exit 2, stdout empty" || bad "unknown kind: rc=$RC out=${O:0:80}"
E="$(bash "$SUT" bogus 2>&1 >/dev/null)"
has "$E" "one of: page microflow access workflow entity any" && ok "unknown kind names the valid kinds" || bad "no kind list: $E"
O="$(bash "$SUT" --for "$WORK/nope.mdl" 2>/dev/null)"; RC=$?
[ "$RC" -eq 2 ] && [ -z "$O" ] && ok "--for a missing file: exit 2, stdout empty" || bad "--for missing: rc=$RC"

echo "== T5: a missing heading fails loudly and never prints empty =="
sed 's/^page	skills\/design-spacing.md	section	2. The rhythm hierarchy$/page	skills\/design-spacing.md	section	2. A heading that was renamed/' \
  "$TK/bin/lib/mdl-rule-kinds.tsv" > "$WORK/bad.tsv"
grep -q 'A heading that was renamed' "$WORK/bad.tsv" || bad "fixture setup: substitution did not apply"
O="$(MXTK_MDL_RULES_TSV="$WORK/bad.tsv" bash "$SUT" page 2>"$WORK/err")"; RC=$?
if [ "$RC" -eq 1 ] && [ -z "$O" ] && grep -q 'heading not found: "2. A heading that was renamed"' "$WORK/err"; then
  ok "renamed heading: exit 1, stdout empty, stderr names the heading"
else
  bad "renamed heading: rc=$RC stdout=${#O} chars" "$(cat "$WORK/err")"
fi
O="$(MXTK_MDL_RULES_TSV="$WORK/bad.tsv" bash "$SUT" microflow 2>/dev/null)"; RC=$?
[ "$RC" -eq 0 ] && [ -n "$O" ] && ok "a kind that does not use the broken row still prints" || bad "microflow broke too: rc=$RC"
sed 's/MDL gotchas::\*\*Demo users:\*\*/MDL gotchas::**A bullet nobody wrote**/' "$TK/bin/lib/mdl-rule-kinds.tsv" > "$WORK/bad2.tsv"
O="$(MXTK_MDL_RULES_TSV="$WORK/bad2.tsv" bash "$SUT" access 2>"$WORK/err")"; RC=$?
[ "$RC" -eq 1 ] && [ -z "$O" ] && grep -q 'no bullet under "MDL gotchas"' "$WORK/err" \
  && ok "a bullet lead that selects nothing: exit 1, stdout empty" || bad "bad bullet: rc=$RC" "$(cat "$WORK/err")"

echo "== T6: --check — clean, then drift, then a coverage gap (on a copy) =="
O="$(bash "$SUT" --check 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && ok "--check on the tree: clean" || bad "--check on the tree: rc=$RC" "$O"
# mkcopy <dir> — a minimal copy of the tree mdl-rules.sh reads: the script, its table, exec.sh,
# every skill the table names, and the generated files.
mkcopy() {
  local c="$1" f
  mkdir -p "$c/bin/lib" "$c/project-bin" "$c/skills/generated"
  cp "$TK/bin/mdl-rules.sh" "$c/bin/"; cp "$TK/bin/lib/mdl-rule-kinds.tsv" "$c/bin/lib/"; cp "$TK/project-bin/exec.sh" "$c/project-bin/"
  for f in $(awk -F'\t' '!/^#/ && NF >= 4 { print $2 }' "$TK/bin/lib/mdl-rule-kinds.tsv" | sort -u); do
    mkdir -p "$c/$(dirname "$f")"; cp "$TK/$f" "$c/$f"
  done
  cp "$TK"/skills/generated/rules-*.md "$c/skills/generated/"
}
C="$WORK/tk"; mkcopy "$C"
bash "$C/bin/mdl-rules.sh" --check >/dev/null 2>&1 && ok "the copy starts clean" || bad "the copy is not clean"
awk '{print} /^## 3\. The page scaffold/{print "A new line under the scaffold heading."}' "$C/skills/design-spacing.md" > "$C/x" && mv "$C/x" "$C/skills/design-spacing.md"
O="$(bash "$C/bin/mdl-rules.sh" --check 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && has "$O" "DRIFTED:" && has "$O" "rules-page.md" && ! has "$O" "rules-microflow.md" \
  && ok "a skill edit: exit 1, DRIFTED names rules-page.md and not rules-microflow.md" || bad "drift: rc=$RC" "$O"
bash "$C/bin/mdl-rules.sh" --render >/dev/null && bash "$C/bin/mdl-rules.sh" --check >/dev/null 2>&1 \
  && ok "--render repairs it" || bad "--render did not repair the drift"
awk '{print} /^- \*\*Demo users:\*\*/{print "- **A new gotcha:** nobody mapped it to a kind."}' "$C/skills/learned-mdl-preflight.md" > "$C/x" && mv "$C/x" "$C/skills/learned-mdl-preflight.md"
bash "$C/bin/mdl-rules.sh" --render >/dev/null 2>&1
O="$(bash "$C/bin/mdl-rules.sh" --check 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && has "$O" "bullet reaches no kind: - **A new gotcha:**" \
  && ok "an unmapped new gotcha: exit 1, COVERAGE names it" || bad "coverage: rc=$RC" "$O"
printf '| A **brand-new construct** nobody classified | rungs 1-3 | mx check | fix | ref |\n' > "$C/row"
awk -v r="$(cat "$C/row")" '{print} /^\| `get workflows for/{print r}' "$C/skills/learned-detection-gaps.md" > "$C/x" && mv "$C/x" "$C/skills/learned-detection-gaps.md"
O="$(bash "$C/bin/mdl-rules.sh" --check 2>&1)"
has "$O" "register row reaches no kind: A **brand-new construct**" && ok "an unmapped register row is named" || bad "register coverage" "$O"
awk '{ if ($0 ~ /^\| 29 \|/) sub(/\| microflow \|$/, "| nanoflow |"); print }' "$C/skills/learned-mdl-preflight.md" > "$C/x" && mv "$C/x" "$C/skills/learned-mdl-preflight.md"
O="$(bash "$C/bin/mdl-rules.sh" --check 2>&1)"
has "$O" 'STOP row 29: Kind "nanoflow"' && ok "a STOP row with an unknown Kind is named" || bad "stop-kind coverage" "$O"

echo "== T7: --for with a failing classifier fails loudly and never prints the core alone (review F1) =="
C7="$WORK/tk7"; mkcopy "$C7"; rm -f "$C7/project-bin/exec.sh"
O="$(bash "$C7/bin/mdl-rules.sh" --for "$TK/skills/build/workflow-example.mdl" 2>"$WORK/err")"; RC=$?
[ "$RC" -eq 1 ] && [ -z "$O" ] && grep -q 'classifier failed' "$WORK/err" \
  && ok "no exec.sh: exit 1, stdout empty, stderr names the classifier" || bad "failing classifier: rc=$RC stdout=${#O} chars" "$(cat "$WORK/err")"

echo "== T8: a register ERE that matches no row fails, though its kind's other EREs match (review F2) =="
C8="$WORK/tk8"; mkcopy "$C8"
printf 'workflow\tskills/learned-detection-gaps.md\trows\tThe register::zzznomatch\n' >> "$C8/bin/lib/mdl-rule-kinds.tsv"
O="$(bash "$C8/bin/mdl-rules.sh" --check 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && has "$O" "zzznomatch" && ok "--check: exit 1, names the dead ERE" || bad "dead ERE --check: rc=$RC" "$O"
O="$(bash "$C8/bin/mdl-rules.sh" workflow 2>"$WORK/err")"; RC=$?
[ "$RC" -eq 1 ] && [ -z "$O" ] && grep -q 'zzznomatch' "$WORK/err" \
  && ok "'workflow': exit 1, stdout empty, stderr names the dead ERE" || bad "dead ERE lookup: rc=$RC stdout=${#O} chars" "$(cat "$WORK/err")"

echo "== T9: every ## section is selected by some kind or excluded with a reason (review F3) =="
C9="$WORK/tk9"; mkcopy "$C9"
printf '\n## 5. A brand-new rule section\n\nA rule nobody mapped to a kind.\n' >> "$C9/skills/learned-mdl-preflight.md"
bash "$C9/bin/mdl-rules.sh" --render >/dev/null 2>&1
O="$(bash "$C9/bin/mdl-rules.sh" --check 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && has "$O" "5. A brand-new rule section" && ! has "$O" "DRIFTED" \
  && ok "an unselected new section: exit 1, COVERAGE names it" || bad "new section: rc=$RC" "$O"
C9b="$WORK/tk9b"; mkcopy "$C9b"
sed 's/^## Related$/## See also/' "$C9b/skills/design-spacing.md" > "$C9b/x" && mv "$C9b/x" "$C9b/skills/design-spacing.md"
grep -q '^## See also$' "$C9b/skills/design-spacing.md" || bad "fixture setup: design-spacing.md has no '## Related' to rename"
O="$(bash "$C9b/bin/mdl-rules.sh" --check 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && has "$O" "Related" && has "$O" "See also" \
  && ok "a renamed excluded heading: exit 1, names the stale exclusion and the unselected heading" || bad "stale exclusion: rc=$RC" "$O"

echo "== T10: --for maps action and mapping to microflow, a demo user to access =="
MAP="$TK/fixtures/import-mapping-range-repro/maptest.mdl"   # a real repro: module, entities, JSON structure, import mapping
O="$(bash "$SUT" --for "$MAP" 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && [ "$(printf '%s\n' "$O" | head -1)" = "# MDL rules for kinds: any, entity, microflow" ] \
  && has "$O" "Also: module structure (core rules only)." \
  && ok "$(basename "$MAP"): import mapping → microflow, beside entity" || bad "mapping: rc=$RC" "$(printf '%s\n' "$O" | sed -n '1p;4p')"
# No .mdl file in the repo writes a Java action or a demo user, so these are minimal one-statement
# scripts, in the spellings the skills document (learned-mdl-preflight.md, manage-security.md).
printf 'create java action Test.JA_DoIt () returns boolean;\n' > "$WORK/ja.mdl"
printf "create demo user 'demo.user' password 'Throwaway-Pass-1!' (User);\n" > "$WORK/du.mdl"
printf "create demo user 'n' password 'P1!' entity Administration.Account (Role);\n" > "$WORK/du2.mdl"
for spec in "ja.mdl|# MDL rules for kinds: any, microflow" \
            "du.mdl|# MDL rules for kinds: any, access" \
            "du2.mdl|# MDL rules for kinds: any, access"; do
  f="${spec%%|*}"; want="${spec#*|}"
  O="$(bash "$SUT" --for "$WORK/$f" 2>&1)"; RC=$?
  H="$(printf '%s\n' "$O" | head -1)"
  [ "$RC" -eq 0 ] && [ "$H" = "$want" ] && ! has "$O" "(core rules only)" \
    && ok "$f ($(cut -c1-40 "$WORK/$f")…) → $H" || bad "$f: rc=$RC got '$H', want '$want'" "$(printf '%s\n' "$O" | sed -n '4p')"
done

echo "== T11: a # line inside a code fence does not end a section; a repeated kind is labelled once =="
C11="$WORK/tk11"; mkcopy "$C11"
awk '{print} /^## 3\. The page scaffold/{print ""; print "```"; print "# a shell comment in a fence"; print "```"; print "LINE-AFTER-THE-FENCE"}' \
  "$C11/skills/design-spacing.md" > "$C11/x" && mv "$C11/x" "$C11/skills/design-spacing.md"
O="$(bash "$C11/bin/mdl-rules.sh" page 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && has "$O" "LINE-AFTER-THE-FENCE" && has "$O" "building the body without the header is the escape" \
  && ok "fenced # comment: the section runs on past it" || bad "fenced comment truncated the section: rc=$RC"
O="$(bash "$SUT" page page 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && [ "$(printf '%s\n' "$O" | head -1)" = "# MDL rules for kinds: any, page" ] \
  && [ "$(printf '%s\n' "$O" | tail -1)" = "$(tail -1 "$TK/skills/generated/rules-page.md")" ] \
  && ok "'page page': labelled 'any, page', same closing line as 'page'" || bad "page page: rc=$RC" "$(printf '%s\n' "$O" | sed -n '1p;$p')"

echo "== T12: an unclosed code fence fails loudly, never hides the sections after it =="
C12="$WORK/tk12"; mkcopy "$C12"
printf '\n```\n## 5. A new page rule\nNEW-RULE-BODY\n' >> "$C12/skills/design-spacing.md"
O="$(bash "$C12/bin/mdl-rules.sh" --check 2>&1)"; RC=$?
[ "$RC" -ne 0 ] && has "$O" "unclosed code fence" \
  && ok "--check: unclosed fence in design-spacing.md fails (rc=$RC)" || bad "--check passed an unclosed fence: rc=$RC" "$(printf '%s\n' "$O" | tail -3)"
O="$(bash "$C12/bin/mdl-rules.sh" page 2>/dev/null)"; RC=$?
[ "$RC" -ne 0 ] && [ -z "$O" ] \
  && ok "page lookup: unclosed fence → exit $RC, empty stdout" || bad "page lookup printed with an unclosed fence: rc=$RC, $(printf '%s' "$O" | wc -c) chars"

echo "== T13: build-ready item 2 after sync, both layouts; old table passes; neither fails =="
GATE="$TK/bin/gate-check.sh"; SYNC="$TK/bin/sync-project.sh"
item2() { bash "$GATE" --no-html "$1" build-ready 2>&1 | grep -E 'baseline routing (references the UI-quality|missing UI-quality)' | head -1; }
for layout in single two; do
  P="$WORK/p-$layout"; mkdir -p "$P"
  if [ "$layout" = two ]; then mkdir -p "$P/app"; : > "$P/app/App.mpr"; else : > "$P/App.mpr"; fi
  printf '# CLAUDE.local.md\n\n## Wiring\n\n| Key | Path |\n|---|---|\n| Project MPR | `%s` |\n' \
    "$([ "$layout" = two ] && echo app/App.mpr || echo App.mpr)" > "$P/CLAUDE.local.md"
  bash "$SYNC" "$P" >/dev/null 2>&1
  grep -q 'bin/mdl-rules.sh' "$P/CLAUDE.local.md" || bad "$layout-tree: sync did not render the mdl-rules row"
  grep -q 'ui-preflight-pages' "$P/CLAUDE.local.md" && bad "$layout-tree: fixture invalid — the rendered block still names ui-preflight-pages"
  L="$(item2 "$P")"
  case "$L" in *"✓ baseline routing references the UI-quality skills"*) ok "$layout-tree, freshly synced: item 2 passes ($L)" ;;
    *) bad "$layout-tree, freshly synced: item 2 = '$L'" ;; esac
done
P="$WORK/p-old"; mkdir -p "$P"
printf '## Wiring\n\n## Baseline routing\n| Building any page | `skills/ui-preflight-pages.md` |\n' > "$P/CLAUDE.local.md"
case "$(item2 "$P")" in *"✓"*) ok "an old, unsynced table naming ui-preflight-pages still passes" ;; *) bad "old table now fails" ;; esac
P="$WORK/p-none"; mkdir -p "$P"; printf '## Wiring\n\nnothing routed here\n' > "$P/CLAUDE.local.md"
case "$(item2 "$P")" in *"✗ baseline routing missing UI-quality rows"*) ok "a file with neither name still fails item 2" ;; *) bad "neither: '$(item2 "$P")'" ;; esac

echo "== T14: the core is the deltas card; every kind still prints the preflight's every-script parts =="
CARD="$TK/skills/mdl-deltas-card.md"
O="$(bash "$SUT" any 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && has "$O" "> Source: \`skills/mdl-deltas-card.md\`" && ! has "$O" "skills/learned-mdl-preflight.md" \
  && ! has "$O" "## Step 0 — choose the write mode" && ! has "$O" "## Final self-check" \
  && ok "'any': the card only — no preflight Step 0, STOP table or self-check" || bad "'any' is not the card: rc=$RC" "$(printf '%s\n' "$O" | grep '^> Source')"
W="$(printf '%s\n' "$O" | LC_ALL=C wc -w | tr -d ' ')"
[ "$W" -lt 800 ] && ok "'any' core is $W words (< 800)" || bad "'any' core is $W words, the card promises < 800"
O="$(bash "$SUT" page 2>&1)"
has "$O" "| 26 | Bind a DataGrid 2 column over an association" && ok "page: the card's page row (26) is in" || bad "page: card row 26 missing"
has "$O" "| 1 🔎 |" && ok "page: the preflight's page STOP row 1 is still in" || bad "page: preflight row 1 missing"
has "$O" "bin/describe-baseline.sh stamp" && has "$O" "Observed failure: a plan that put 13 microflows in one exec" \
  && ok "page: the preflight's full row 21 and its Final self-check still print (protected text, review of #833)" || bad "page: the preflight's row 21 or self-check missing"
! has "$O" "| 34 |" && ok "page: no workflow STOP row" || bad "page: workflow row 34 printed"
has "$(bash "$SUT" workflow 2>&1)" "| 34 |" && ok "workflow: the preflight's row 34 is in" || bad "workflow: row 34 missing"
grep -q '^## Step 0 — choose the write mode' "$TK/skills/learned-mdl-preflight.md" \
  && grep -q '^## Every-script gotchas' "$TK/skills/learned-mdl-preflight.md" \
  && ok "the preflight keeps Step 0 and the every-script gotchas" || bad "preflight lost a section"
grep -q '^| 21 | `DROP` + `CREATE`, `create or modify` or `create or replace` any document' "$TK/skills/learned-rules-archive.md" \
  && grep -q '^| 23 | .*any `create or replace` on a page, layout or microflow' "$TK/skills/learned-rules-archive.md" \
  && ok "the pre-rewording rows 21 and 23 are archived word for word" || bad "old rows 21/23 not in the archive"
L="$(bash "$SUT" page | tail -1)"; N="${L##* rows }"; N="${N%%/*}"
O="$(bash "$SUT" page)"; T="$(( $(ids_of page "The rows" "$CARDF" | wc -l) + $(ids_of any "The rows" "$CARDF" | wc -l) + $(ids_of page "The checklist" "$PREF" | wc -l) + $(ids_of any "The checklist" "$PREF" | wc -l) ))"
has "$O" "| 26 | Bind a DataGrid 2 column" && has "$O" "| 26 🔎 |" && [ "$N" = "$(stop_union page)" ] && [ "$N" -lt "$T" ] \
  && ok "page: rows 26 (card and preflight) both print, n/n counts STOP numbers once ($N of $T rows)" || bad "page: n=$N, unique $(stop_union page), rows $T"

for c in 4 14 18 21 22 23 24 26 33; do grep -q "^| $c |" "$CARD" || bad "card: protected row $c missing"; done
grep -q '^| G |' "$CARD" && grep -q '^| P |' "$CARD" && ok "card: protected rows 4 14 18 21-24 26 33, grants (G) and cross-module prefix (P) present" || bad "card: G or P missing"
! grep -qi 'create or replace' "$CARD" "$TK/skills/learned-mdl-preflight.md" && ok "no create-or-replace spelling in the card or the preflight" || bad "a create-or-replace spelling remains"
! grep -q 'never add `mdl 1;`' "$TK/skills/learned-mdl-preflight.md" && grep -q 'never add `mdl 1;`' "$TK/skills/learned-rules-archive.md" \
  && ok "the 'never add mdl 1;' gotcha moved to the archive" || bad "mdl 1 gotcha not moved"

echo "== T15: text above a file's first ## heading must be selected (top) or excluded ((top)::reason) =="
C15="$WORK/tk15"; mkcopy "$C15"
grep -v '^script	skills/learned-mdl-preflight.md	top	' "$C15/bin/lib/mdl-rule-kinds.tsv" > "$C15/x" && mv "$C15/x" "$C15/bin/lib/mdl-rule-kinds.tsv"
bash "$C15/bin/mdl-rules.sh" --render >/dev/null 2>&1
O="$(bash "$C15/bin/mdl-rules.sh" --check 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && has "$O" "skills/learned-mdl-preflight.md: the text above the first ## heading reaches no kind" \
  && ok "an unselected preflight header: --check exit 1, names the file" || bad "unselected header passed --check: rc=$RC" "$O"
printf -- '-\tskills/learned-mdl-preflight.md\texclude\t(top)::test: deliberately unread\n' >> "$C15/bin/lib/mdl-rule-kinds.tsv"
bash "$C15/bin/mdl-rules.sh" --check >/dev/null 2>&1 && ok "an explicit (top) exclude row makes it pass" || bad "(top) exclude not honoured" "$(bash "$C15/bin/mdl-rules.sh" --check 2>&1 | head -4)"
C15b="$WORK/tk15b"; mkcopy "$C15b"
printf -- '-\tskills/learned-mdl-preflight.md\texclude\t(top)::stale\n' >> "$C15b/bin/lib/mdl-rule-kinds.tsv"
O="$(bash "$C15b/bin/mdl-rules.sh" --check 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && has "$O" "stale exclude row" && ok "a (top) exclude beside a top row is stale" || bad "stale (top) exclude passed: rc=$RC"

echo "== T16: card row M8 — retrieve-one must use first, not limit 1 (#994) =="
O="$(bash "$SUT" microflow 2>&1)"
has "$O" "| M8 |" && has "$O" '`first`' && has "$O" "CE0117" && ok "microflow: row M8 names first and CE0117" || bad "microflow: M8 missing or lacks first/CE0117"
has "$O" "not reproduced" && ok "M8 states it was not reproduced on v0.33.1 (unverified, no invented capture)" || bad "M8 lost its not-reproduced caveat"
! has "$(bash "$SUT" page 2>&1)" "| M8 |" && ok "page: M8 not printed" || bad "page: M8 printed"
cmp -s <(bash "$SUT" microflow) "$TK/skills/generated/rules-microflow.md" && ok "generated rules-microflow.md carries M8 byte for byte" || bad "rules-microflow.md out of sync"

echo ""
echo "test-mdl-rules: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
