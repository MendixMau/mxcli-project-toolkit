#!/usr/bin/env bash
# Fixture for bin/register.sh — adds and confirms decision-register rows in the shape gate-check reads.
#
#   usage: tests/wave2/test-register.sh bin/register.sh
#
# Golden input: two PROJECT.md registers CAPTURED from real unattended fork builds of invented
# demo apps (booking-requests-lean, booking-a), tests/wave2/fixtures/decision-register/. Redacted, and
# nothing else touched: the toolkit path (by the fork), and in upstream the fork's model-engine
# name, version, commands and paths (lines 11-12 and 31-33, one Decisions-row Decision cell, one
# Open-questions text, one "Waived artifact" line) — every Stage and Status cell is verbatim. The fork's third capture is not
# carried upstream (its origin is unconfirmed); its cases run on booking-requests-lean. For each:
#   - register.sh's ✋ count equals gate-check's "N ✋ decision(s)" line;
#   - adding a CONFIRMED and an ASSUMED non-✋ row leaves every gate-check Stage line and the
#     ✋ count identical; adding the same row again changes nothing (byte-identical file);
#   - adding a --hand ASSUMED row raises gate-check's ✋ count by 1, confirming it lowers it by 1,
#     and confirming one captured ✋ row lowers it by 1 more; --all --hand takes it to 0;
#   - CONFIRMED is refused for --by auto-mode / claude / build-agent; an ambiguous pattern is refused.
# Plus: 57 non-person --by values refused (roles, models with versions, bots, symbols, spec, "the brief", "docs/brief", one
# letter) while "J. Smith", "Dr. Jansen", "Talbot", "Claude Monet" and a CJK name are accepted; confirming
# an already-CONFIRMED row is exit 0 by text and by line id; a register with no "| Stage |" table is
# refused (exit 2) rather than written after its Change-log table; a line id naming
# another file refused; a CONFIRMED row still stamped auto-mode keeps its real prior state.
# (Upstream: interview-protocol.md's pointer, `confirm <project> <line-id> --by <person>`, is the
# positional form the confirm cases below exercise; the fork's example-runs case is not carried.)
# Plus: a CRLF register keeps CRLF; the register under analysis/<name>/ (two-tree layout) is the
# one written; two differing registers refuse (exit 2).
set -uo pipefail
REGSH="${1:?usage: test-register.sh /path/to/bin/register.sh}"
REGSH="$(cd "$(dirname "$REGSH")" && pwd)/$(basename "$REGSH")"
GATE="$(dirname "$REGSH")/gate-check.sh"
FIX="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/fixtures/decision-register"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/register.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
export MXTK_NO_FETCH=1
unset GATE_REGISTER CLAUDE_INTERVIEW_MODE

gate()   { "$GATE" --no-html "$1" 2>&1; }
hands()  { printf '%s\n' "$1" | sed -n 's/^\([0-9][0-9]*\) ✋ decision(s) assumed by auto-mode.*/\1/p' | head -1; }
stages() { printf '%s\n' "$1" | grep '^Stage '; }
nhand()  { "$REGSH" list "$1" --hand | tail -1 | sed -n 's/.*ASSUMED; \([0-9]*\) ✋.*/\1/p'; }

for name in booking-requests-lean booking-a; do
  echo "== $name =="
  P="$WORK/$name"; mkdir -p "$P"; cp "$FIX/$name.PROJECT.md" "$P/PROJECT.md"
  O0="$(gate "$P")"; H0="$(hands "$O0")"; H0="${H0:-0}"
  [ "$(nhand "$P")" = "$H0" ] && ok "register.sh list counts the same $H0 ✋ rows as gate-check" \
    || bad "list --hand says $(nhand "$P"), gate-check says $H0"

  "$REGSH" add "$P" --stage 2 --decision "Fixture: audit fields kept" --confirmed --by "Alex Example" >/dev/null &&
  "$REGSH" add "$P" --stage 5 --decision "Fixture: one more slice" --assumed --rejected "two slices" --cost "low" >/dev/null \
    || bad "add exited non-zero"
  O1="$(gate "$P")"
  [ "$(stages "$O0")" = "$(stages "$O1")" ] && ok "every Stage verdict line identical after two non-✋ rows" \
    || bad "Stage lines changed: $(diff <(stages "$O0") <(stages "$O1") | head -4)"
  [ "$(hands "$O1")" = "$(hands "$O0")" ] && ok "✋ count unchanged ($H0)" || bad "✋ count $(hands "$O0") → $(hands "$O1")"
  grep -q '^| 2 | Fixture: audit fields kept | CONFIRMED | consentBy: Alex Example, consentAt: 20[0-9-]*T[0-9:]*Z |$' "$P/PROJECT.md" \
    && ok "CONFIRMED row shape" || bad "CONFIRMED row: $(grep 'Fixture: audit' "$P/PROJECT.md")"
  grep -q '^| 5 | Fixture: one more slice | ASSUMED | consentBy: auto-mode, consentAt: [^;]*; rejected: two slices. Cost if wrong: low |$' "$P/PROJECT.md" \
    && ok "ASSUMED row shape" || bad "ASSUMED row: $(grep 'one more slice' "$P/PROJECT.md")"
  # the new rows sit inside the Decisions table: right after its last row, not after a later table
  ln="$(grep -n 'Fixture: one more slice' "$P/PROJECT.md" | cut -d: -f1)"
  prev="$(sed -n "$((ln-1))p" "$P/PROJECT.md")"
  case "$prev" in "| 2 | Fixture: audit fields kept"*) ok "rows appended in order at the table's end" ;; *) bad "row $ln follows: $prev" ;; esac

  cp "$P/PROJECT.md" "$WORK/snap"; sleep 1
  "$REGSH" add "$P" --stage 5 --decision "Fixture: one more slice" --assumed --rejected "two slices" --cost "low" | grep -q unchanged \
    && cmp -s "$WORK/snap" "$P/PROJECT.md" && ok "idempotent: the same row a second later changes nothing" || bad "second add changed the file"

  out="$("$REGSH" add "$P" --stage 4 --hand --decision "Fixture: build plan approved" --assumed --rejected "replan")"
  O2="$(gate "$P")"
  [ "$(hands "$O2")" = "$((H0+1))" ] && ok "--hand ASSUMED row: gate-check ✋ $H0 → $((H0+1))" || bad "✋ after --hand add: $(hands "$O2")"
  id="$(printf '%s' "$out" | sed -n 's/^register: added \([^ ]*\) —.*/\1/p')"
  "$REGSH" confirm "$P" "$id" --by "Alex Example" >/dev/null
  O3="$(gate "$P")"
  [ "$(hands "$O3")" = "$H0" ] && ok "confirm $id: ✋ back to $H0" || bad "✋ after confirm: $(hands "$O3")"

  first="$("$REGSH" list "$P" --hand | head -1 | cut -f1)"
  before="$(sed -n "${first##*:}p" "$P/PROJECT.md")"
  "$REGSH" confirm "$P" "$first" --by "Alex Example" >/dev/null
  O4="$(gate "$P")"
  [ "$(hands "$O4")" = "$((H0-1))" ] && ok "confirm captured row $first: ✋ $H0 → $((H0-1))" || bad "✋ after confirming $first: $(hands "$O4")"
  after="$(sed -n "${first##*:}p" "$P/PROJECT.md")"
  case "$after" in *"| CONFIRMED |"*"consentBy: Alex Example"*"was ASSUMED"*) ok "confirmed row: CONFIRMED, consentBy the person, old stamp kept" ;;
    *) bad "confirmed row reads: $after" ;; esac
  [ "$(printf '%s' "$before" | cut -d'|' -f2,3)" = "$(printf '%s' "$after" | cut -d'|' -f2,3)" ] \
    && ok "stage and decision text untouched" || bad "decision text changed"

  "$REGSH" add "$P" --stage 3 --decision x --confirmed --by auto-mode >/dev/null 2>&1; r1=$?
  "$REGSH" add "$P" --stage 3 --decision x --confirmed --by Claude >/dev/null 2>&1; r2=$?
  "$REGSH" confirm "$P" --all --by build-agent >/dev/null 2>&1; r3=$?
  [ "$r1$r2$r3" = 333 ] && ok "CONFIRMED refused for auto-mode, Claude, build-agent (exit 3)" || bad "refusal exits: $r1 $r2 $r3"
  "$REGSH" confirm "$P" "a" --by "Alex Example" >/dev/null 2>&1
  [ $? = 3 ] && ok "a pattern matching several rows is refused without --all" || bad "ambiguous pattern not refused"

  "$REGSH" confirm "$P" --all --hand --by "Alex Example" >/dev/null
  O5="$(gate "$P")"
  [ -z "$(hands "$O5")" ] && ok "confirm --all --hand: no ✋ decision left" || bad "✋ left: $(hands "$O5")"
  [ "$(stages "$O0")" = "$(stages "$O5")" ] && ok "Stage verdict lines still identical to the captured register's" \
    || bad "Stage lines: $(diff <(stages "$O0") <(stages "$O5") | head -4)"
done

echo "== a row with no consent stamp (\"Assumed (auto-mode): x\") =="
P="$WORK/booking-a"
ln="$(grep -n '^| P | Pipeline mode: balanced | ASSUMED |' "$P/PROJECT.md" | cut -d: -f1)"
"$REGSH" confirm "$P" "$ln" --by "Alex Example" >/dev/null
case "$(sed -n "${ln}p" "$P/PROJECT.md")" in
  *"| CONFIRMED | consentBy: Alex Example, consentAt: "*"(was ASSUMED); Assumed (auto-mode): balanced"*) ok "stamp prepended to Notes, original note kept" ;;
  *) bad "row reads: $(sed -n "${ln}p" "$P/PROJECT.md")" ;; esac

echo "== --by: obvious non-persons refused (exit 3), for add and confirm =="
P="$WORK/by"; mkdir -p "$P"; cp "$FIX/booking-requests-lean.PROJECT.md" "$P/PROJECT.md"; cp "$P/PROJECT.md" "$WORK/by.snap"
refused=""; let_through=""
for who in "brief §4" "BUILD-BRIEF.md" "the brief" "docs/brief" notes.txt answers.json spec orchestrator ba architect mdl gate test review build builder lead \
           assistant subagent copilot gpt-4o GPT opus sonnet claude-opus Claude "Claude Code" "claude-opus-4-5" renovate-bot \
           "github-actions[bot]" "GitHub Copilot" "Opus 4" "Opus 4.5" "Sonnet 4" "Haiku 4.5" Opus-4 Sonnet-4.5 "Claude AI" claude.ai \
           "Claude (AI)" Gemini "OpenAI Codex" claude3 Sonnet4 opus4 chatgpt4 ClaudeCode "Anthropic Claude" \
           "—" "–" "🤖" "Claude 🤖" me x Q auto-mode build-agent; do
  "$REGSH" add "$P" --stage 2 --decision "Fixture: by $who" --confirmed --by "$who" >/dev/null 2>&1; r1=$?
  "$REGSH" confirm "$P" --all --by "$who" >/dev/null 2>&1; r2=$?
  if [ "$r1$r2" = 33 ]; then refused="$refused."; else let_through="$let_through '$who'($r1/$r2)"; fi
done
[ -z "$let_through" ] && cmp -s "$WORK/by.snap" "$P/PROJECT.md" && ok "${#refused} non-person --by values refused, register untouched" \
  || bad "let through:$let_through"
# whole words only: bot/model fragments inside a name, and non-Latin names, are people
CJK="$(printf '\346\235\216\346\230\216')"; ACC="$(printf '\303\230deg\303\245rd')"   # built at runtime: no literal name in the file (leak guard)
for who in "Alex Example" "J. Smith" "Dr. Jansen" Talbot Abbot "Claude Monet" "$CJK" "$ACC"; do
  "$REGSH" add "$P" --stage 2 --decision "Fixture: by $who" --confirmed --by "$who" >/dev/null 2>&1 \
    && ok "'$who' is accepted as a person" || bad "'$who' refused"
done

echo "== confirming an already-CONFIRMED row is a no-op, by text and by line id =="
P="$WORK/again"; mkdir -p "$P"; cp "$FIX/booking-requests-lean.PROJECT.md" "$P/PROJECT.md"
"$REGSH" add "$P" --stage 2 --decision "Fixture: already settled" --confirmed --by "Alex Example" >/dev/null
ln="$(grep -n 'Fixture: already settled' "$P/PROJECT.md" | cut -d: -f1)"; cp "$P/PROJECT.md" "$WORK/again.snap"
out="$("$REGSH" confirm "$P" "already settled" --by "Sam Example" 2>&1)"; r1=$?
case "$out" in *"already CONFIRMED"*) t1=1 ;; *) t1=0 ;; esac
out="$("$REGSH" confirm "$P" "PROJECT.md:$ln" --by "Sam Example" 2>&1)"; r2=$?
case "$out" in *"already CONFIRMED"*) t2=1 ;; *) t2=0 ;; esac
[ "$r1$r2$t1$t2" = 0011 ] && cmp -s "$WORK/again.snap" "$P/PROJECT.md" \
  && ok "by text and by PROJECT.md:$ln: exit 0, 'already CONFIRMED', file untouched" || bad "exits $r1/$r2, messages $t1/$t2"
"$REGSH" confirm "$P" "no such decision anywhere" --by "Sam Example" >/dev/null 2>&1
[ $? = 1 ] && ok "text matching no row still exits 1" || bad "unmatched text did not exit 1"

echo "== a register with no | Stage | Decisions table is refused =="
P="$WORK/nohdr"; mkdir -p "$P"
printf '# PROJECT\n\n| Key | Value |\n|---|---|\n| Mode | requirements-driven |\n\n## Change log\n\n| Date | Change |\n|---|---|\n| 2026-12-01 | scaffolded |\n' > "$P/PROJECT.md"
cp "$P/PROJECT.md" "$WORK/nohdr.snap"
out="$("$REGSH" add "$P" --stage 1 --decision "Fixture: nowhere" --confirmed --by "Alex Example" 2>&1)"; r1=$?
"$REGSH" list "$P" >/dev/null 2>&1; r2=$?
case "$out" in *"no Decisions table"*) t=1 ;; *) t=0 ;; esac
case "$out" in *"first column Stage"*) t=$((t+1)) ;; esac   # the remedy covers a '## Decisions' section whose table lacks the header
[ "$r1$r2$t" = 222 ] && cmp -s "$WORK/nohdr.snap" "$P/PROJECT.md" && ok "add and list exit 2 naming the missing Decisions table; nothing written" \
  || bad "no-header register: exits $r1/$r2, message: $out"

echo "== a line id naming another file =="
P="$WORK/other"; mkdir -p "$P"; cp "$FIX/booking-requests-lean.PROJECT.md" "$P/PROJECT.md"
first="$("$REGSH" list "$P" --hand | head -1 | cut -f1)"; cp "$P/PROJECT.md" "$WORK/other.snap"
"$REGSH" confirm "$P" "OTHER-TRACK.md:${first##*:}" --by "Alex Example" >/dev/null 2>&1; r=$?
[ "$r" = 2 ] && cmp -s "$WORK/other.snap" "$P/PROJECT.md" && ok "OTHER-TRACK.md:${first##*:} refused (exit 2), nothing written" || bad "other-file id: exit $r"
"$REGSH" confirm "$P" "$P/PROJECT.md:${first##*:}" --by "Alex Example" >/dev/null 2>&1 \
  && ok "the register's own path:line is accepted" || bad "own path:line refused"

echo "== a CONFIRMED row still stamped auto-mode =="
# A captured auto-mode row with its Status changed to CONFIRMED: gate-check counts it (any status).
P="$WORK/stamped"; mkdir -p "$P"; cp "$FIX/booking-requests-lean.PROJECT.md" "$P/PROJECT.md"
first="$("$REGSH" list "$P" --hand | head -1 | cut -f1)"; ln="${first##*:}"
sed "${ln}s/| ASSUMED |/| CONFIRMED |/" "$P/PROJECT.md" > "$WORK/st" && cp "$WORK/st" "$P/PROJECT.md"
H="$(hands "$(gate "$P")")"
"$REGSH" confirm "$P" "$ln" --by "Alex Example" >/dev/null
row="$(sed -n "${ln}p" "$P/PROJECT.md")"
case "$row" in *"(was CONFIRMED by auto-mode"*) ok "old stamp reads its real prior state (was CONFIRMED by auto-mode)" ;; *) bad "row: $row" ;; esac
case "$row" in *"was ASSUMED"*) bad "claims it was ASSUMED" ;; *) ok "no 'was ASSUMED' on a row that was not" ;; esac
[ "$(hands "$(gate "$P")")" = "$((H-1))" ] && ok "✋ $H → $((H-1))" || bad "✋ after confirming the stamped CONFIRMED row"

echo "== CRLF register =="
P="$WORK/crlf"; mkdir -p "$P"; sed 's/$/\r/' "$FIX/booking-requests-lean.PROJECT.md" > "$P/PROJECT.md"
H="$(hands "$(gate "$P")")"
"$REGSH" add "$P" --stage 3 --hand --decision "Fixture: CRLF" --assumed --rejected "LF" >/dev/null
[ "$(grep -c $'\r$' "$P/PROJECT.md")" = "$(wc -l < "$P/PROJECT.md" | tr -d ' ')" ] && ok "every line still CRLF" || bad "mixed line endings"
[ "$(hands "$(gate "$P")")" = "$((H+1))" ] && ok "gate-check reads the CRLF row (✋ $H → $((H+1)))" || bad "CRLF row not counted"

echo "== two-tree layout and ambiguity =="
P="$WORK/twotree"; mkdir -p "$P/analysis/app"; cp "$FIX/booking-requests-lean.PROJECT.md" "$P/analysis/app/PROJECT.md"
"$REGSH" add "$P" --stage 1 --decision "Fixture: two-tree" --confirmed --by "Alex Example" >/dev/null
grep -q 'Fixture: two-tree' "$P/analysis/app/PROJECT.md" && [ ! -f "$P/PROJECT.md" ] && ok "writes analysis/<name>/PROJECT.md" || bad "two-tree register not written"
cp "$FIX/booking-a.PROJECT.md" "$P/PROJECT.md"
"$REGSH" add "$P" --stage 1 --decision "Fixture: ambiguous" --confirmed --by "Alex Example" >/dev/null 2>&1
[ $? = 2 ] && ! grep -q 'Fixture: ambiguous' "$P/PROJECT.md" "$P/analysis/app/PROJECT.md" && ok "two differing registers: refused, nothing written" || bad "ambiguity not refused"
GATE_REGISTER=analysis/app/PROJECT.md "$REGSH" add "$P" --stage 1 --decision "Fixture: named" --confirmed --by "Alex Example" >/dev/null
grep -q 'Fixture: named' "$P/analysis/app/PROJECT.md" && ok "\$GATE_REGISTER names the one to write" || bad "GATE_REGISTER ignored"

echo ""
echo "register.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
