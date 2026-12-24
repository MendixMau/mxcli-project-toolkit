#!/usr/bin/env bash
# obligation-check.sh — the forward and reverse checks over bin/lib/obligations.tsv.
#
# WHY THIS EXISTS: read the header of bin/lib/obligations.tsv. In one line — install-manifest.sh
# made a missing FILE impossible to miss, and this does the same for a missing PASS.
#
# WHAT IT IS NOT: a judge. It never decides whether a review was any good, whether a sweep found
# the right things, or whether a page looks right. Those verdicts live in the skills the table's
# ninth column names (skills-over-scripts.md). This script fetches one fact per obligation —
# "is there a mark, and does it state its denominator" — and prints it. It is an instrument: it
# may report FAULT (I could not measure). It reports FAIL (there and wrong) in exactly one case:
# the mark states its OWN verdict and the verdict is no — a skeleton proof that says NOT MET, a
# journeys run whose positive control went red. It reads that sentence; it still judges nothing.
#
# Sourced by bin/gate-check.sh. Also runnable directly for a quick read:
#     bin/lib/obligation-check.sh <project-dir>
#
# Verdicts, per obligation × scope unit:
#   PASS     the mark is there and states its denominator
#   PENDING  not yet — the unit is in scope and no mark exists
#   FAULT    a mark exists but cannot be read as evidence (no denominator on a pass that owes one)
#   FAIL     a mark exists and says no itself (skeleton-proof "NOT MET"/"NOT proven"; journeys'
#            positive control row FINDING). Counted in the roll-up; never changes an exit code.
#   WAIVED   the register says this one is out of scope, with a reason
#   ADOPTED  the project joined the pipeline above this obligation's stage
#   NOT YET DUE  final-look and demo-data only: gate-check's derived Current stage has not reached its from-stage
#   N/A      this project is not running the pipeline at all (a-la-carte; existing-app-assurance.md)
#   ADVISORY must-haves only: the register says `Must-haves: advisory` (written once by
#            sync-project.sh for a project already past Stage 5); shown, never counted

set -uo pipefail

_OB_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
OBLIGATIONS_TSV="${OBLIGATIONS_TSV:-$_OB_LIB_DIR/obligations.tsv}"
# Entry mode: artifact-check.sh's _art_entry_mode() — its register read, entry_mode_token, and its
# requirements-driven → requirements translation at the boundary. Called, never copied: a second
# copy of that mapping is how the two tables would drift apart. Sourcing it only defines
# functions (its direct-invocation block is guarded), and gate-check.sh sources it anyway.
# shellcheck source=artifact-check.sh
[ -r "$_OB_LIB_DIR/artifact-check.sh" ] && . "$_OB_LIB_DIR/artifact-check.sh"

# Skills in the `verify` group that deliberately owe no per-module artifact. The reverse check
# warns about any verify-group skill NOT named by an obligation; anything listed here is an
# accepted absence WITH ITS REASON, exactly like MXTK_PROJECT_BIN_NOINSTALL in
# install-manifest.sh. Warning-only by design, for the reason that file already documents: a
# check that can brick a run gets commented out within a week, and then it checks nothing.
#
# The scope is the `verify` group specifically, not everything routed at stage 5/6. Every skill
# a build session loads is not a pass — an MDL cookbook owes no report — and a check that warns
# about forty of them is a check nobody reads. Adding a new verify-group skill should cost one
# line here or one row in obligations.tsv; that is the whole point.
MXTK_OBLIGATIONS_NOROUTE="
mxcli-reports        report-only pages; the one blocking use is read by gate-check Stage 6 and the artifact check, not a per-module obligation
verify-module          the instrument; the journeys obligation measures its output
testing-shape          vocabulary for the brief's test plan, not a pass
harness-architecture   architecture rules for the instruments, not a pass over the app
report-schema          how a report must read; enforced inside the reports themselves
e2e-evidence-report    the denominator rule; enforced by the denominator column here
e2e-harness-base       setup for the harness, not a pass
fixture-seeding        setup for a pass, not a pass
learned-db-assertions  technique used inside the journeys obligation
journey-proof          the deep form of the journeys obligation, which already owes a mark
conformance-check      a script; runs inside verify-module.sh and lands in its summary
graph-sweep            a script; runs inside verify-module.sh and lands in its summary
lint-gate              lands in the build gate, not in a per-module review artifact
lint-that-actually-runs  same gate as lint-gate
test-stack-up          project-level setup, done once
coherence-cadence      the trigger for the coherence obligation, not a second obligation
process-coherence-pass the coherence obligation is its mark
monkey-test            runs inside verify-module.sh and lands in its summary
existing-app-assurance the a-la-carte entry; by definition owes the pipeline nothing
learned-skill-ux-audit  a technique applied during the LOOK, which already owes a mark
learned-skill-scope-delta  a technique, not a pass
wiring-sweep           the sweep obligation is its mark
"

# ── helpers ─────────────────────────────────────────────────────────────────
# Deliberately self-contained: gate-check.sh's reg_field() is defined after this file is sourced
# in some orders, and a lib that only works at one source position is a wiring bug waiting.
_ob_register_lines() {
  [ -f "$1" ] || return 0
  awk '/<!--/{c=1} c{if($0~/-->/)c=0;next}
       {l=$0; gsub(/^[ \t>*_-]+/,"",l); gsub(/\*/,"",l); print l}' "$1"
}

# _ob_waiver <register> <obligation> <unit>  → prints the reason, exits 0 if waived.
# Spelling, matching the per-stage waivers gate-check.sh already reads:
#     Waived obligation look/Orders: integration module, no pages
#     Waived obligation sweep: this project tests in the client's own suite   (all units)
# --- Register parsing: ONCE per file, not once per lookup ---------------------------------
#
# WHY (2026-08-25). _ob_waiver() is called for every (obligation x unit) pair, and each call
# re-read the whole register, forking `tr` AND `sed` for EVERY LINE. Measured on a one-module
# project: 603 `sed` + 345 `tr` out of 1,127 total forks in a single gate-check run — and it
# scaled at roughly +800 forks per module, so it got worse exactly as a project grew.
#
# That is free on Linux/macOS (~4ms a fork) and ruinous under Git Bash on Windows, where MSYS
# emulates fork() with CreateProcess and a spawn measured 152ms on a training laptop. 1,127
# forks x 152ms = 171s, which is why gate-check "hung" for 5-15 minutes there and got switched
# off. See the same root cause in project-bin/_common.sh's platform note.
#
# The parse is now one awk pass, memoized per register path. Trim + lowercase happen inside
# that pass rather than per line per lookup.
#
# NOTE ON \t: the old `sed 's/^[ \t]*//'` was not portable. BSD sed (macOS) does not read \t as
# tab inside a bracket expression — it read it as the literal characters backslash and 't', so
# a key beginning with 't' had it stripped. GNU sed (Git Bash, Linux) read a real tab. The
# awk below trims real whitespace on every platform, which is what the code always meant.
_OB_REG_NORM=""        # cached "key<TAB>value" lines, key lowercased, both trimmed
_OB_REG_NORM_FILE=""   # which register path _OB_REG_NORM was built from

_ob_register_norm() { # sets _OB_REG_NORM
  local reg="$1"
  [ "$_OB_REG_NORM_FILE" = "$reg" ] && return 0
  _OB_REG_NORM_FILE="$reg"
  _OB_REG_NORM="$(_ob_register_lines "$reg" | awk '
    { i = index($0, ":"); if (i == 0) next
      k = substr($0, 1, i-1); v = substr($0, i+1)
      gsub(/^[ \t]+/, "", k); gsub(/[ \t]+$/, "", k)
      gsub(/^[ \t]+/, "", v); gsub(/[ \t]+$/, "", v)
      if (v == "") next
      print tolower(k) "\t" v }')"
  return 0
}

# _ob_lc <string> — sets _OB_LC to the lowercased string. Sets a global instead of echoing
# because "$(_ob_lc x)" would fork a subshell, which is the cost this whole change removes.
# Hand-rolled because bash 3.2 (macOS's /bin/bash) has no ${var,,}.
_OB_LC=""
_ob_lc() {
  local s="$1" out="" c i=0 n=${#1}
  while [ $i -lt $n ]; do
    c=${s:$i:1}
    case $c in
      A) c=a ;; B) c=b ;; C) c=c ;; D) c=d ;; E) c=e ;; F) c=f ;; G) c=g ;; H) c=h ;;
      I) c=i ;; J) c=j ;; K) c=k ;; L) c=l ;; M) c=m ;; N) c=n ;; O) c=o ;; P) c=p ;;
      Q) c=q ;; R) c=r ;; S) c=s ;; T) c=t ;; U) c=u ;; V) c=v ;; W) c=w ;; X) c=x ;;
      Y) c=y ;; Z) c=z ;;
    esac
    out="$out$c"; i=$((i+1))
  done
  _OB_LC="$out"
}

_ob_waiver() {
  local reg="$1" ob="$2" unit="$3" line key val want_u want_a
  # Compared case-insensitively: reg_field() lowercases the key it reads, and a waiver that
  # silently missed because someone typed "orders" for module "Orders" would be a waiver the
  # author believes is in force and the gate does not — the worst of both.
  _ob_lc "waived obligation $ob/$unit"; want_u="$_OB_LC"
  _ob_lc "waived obligation $ob";       want_a="$_OB_LC"
  _ob_register_norm "$reg"
  local IFS=$'\n'
  for line in $_OB_REG_NORM; do
    key="${line%%$'\t'*}"; val="${line#*$'\t'}"
    if [ "$key" = "$want_u" ] || [ "$key" = "$want_a" ]; then
      printf '%s\n' "$val"; return 0
    fi
  done
  return 1
}

_ob_adopted_stage() {
  local reg="$1" line key val
  _ob_register_norm "$reg"
  local IFS=$'\n'
  for line in $_OB_REG_NORM; do
    key="${line%%$'\t'*}"; val="${line#*$'\t'}"
    [ "$key" = "adopted at stage" ] || continue
    # First whitespace-delimited word, as `awk '{print $1}'` gave. Value is already trimmed,
    # so the leading-blank case awk tolerated cannot arise here.
    printf '%s\n' "${val%%[ 	]*}"
    return 0
  done
  return 1
}

# _ob_must_haves_advisory <register> → prints the reason and returns 0 when the register says
# `Must-haves: advisory — <reason>`. sync-project.sh writes that line ONCE, for a project already
# past Stage 5 when the must-haves row arrived (it could not have owed the mark while it built);
# every other project gets `Must-haves: bound`, from init-project.sh or that same first sync.
# Keyed on a written line, never on the project's position: "advisory once past Stage 5" would
# also silence a NEW project the moment it reached Stage 6 without the marks — absence-renders-green.
_ob_must_haves_advisory() {
  local reg="$1" line key val
  _ob_register_norm "$reg"
  local IFS=$'\n'
  for line in $_OB_REG_NORM; do
    key="${line%%$'\t'*}"; val="${line#*$'\t'}"
    [ "$key" = "must-haves" ] || continue
    case "$val" in [Aa][Dd][Vv][Ii][Ss][Oo][Rr][Yy]*) printf '%s\n' "$val"; return 0 ;; esac
    return 1
  done
  return 1
}

_ob_rank() { case "$1" in P|p) echo 0 ;; [0-7]) echo $(( $1 + 1 )) ;; *) echo 99 ;; esac; }

# _ob_current_stage <register>  → prints P or 0-7 from the register's "## Current stage" line, or
# nothing when it cannot be read (no section, or a hand-written line that names no stage).
#
# Why: the from-stage column was read only against --adopt, so final-look (from-stage 6, the
# whole-app LOOK run LAST) read PENDING on a project still at Stage P (review of #303).
#
# ONLY gate-check's own derived readout counts — a line containing "(derived by gate-check".
# A hand-written line, and the scaffold line init-project.sh writes ("**Stage P — Kickoff**"),
# read as unreadable → empty → owed. Field evidence (review of #321): hand-written lines
# disagreed with the gates in 8 of 12 projects and gate-check never overwrites them; the
# scaffold line often never advances because projects query `gate-check.sh . 5` directly.
# "Could not tell the stage" must never read as "not due yet".
_ob_current_stage() {
  local reg="$1" line
  [ -f "$reg" ] || return 0
  line="$(awk '/^## Current stage/{f=1;next} f && /^## /{exit} f && /^\*\*/{print;exit}' "$reg" 2>/dev/null | tr -d '\r')"
  case "$line" in
    *"(derived by gate-check"*) ;;
    *) return 0 ;;
  esac
  case "$line" in
    "**All gates passed"*) printf '7'; return 0 ;;
  esac
  printf '%s' "$line" | sed -nE 's/^\*\*Stage[[:space:]]+([Pp0-7])([^0-9A-Za-z].*)?$/\1/p' | tr 'p' 'P'
}

# The scope unit set. A module is IN SCOPE once it has been opened for work — a brief directory
# under architecture/modules/, or a verify run. NOT every module in the MPR: an app that predates
# the toolkit owes nothing for modules nobody is building (obligations.tsv header, and
# existing-app-assurance.md's matching rule for coverage).
_ob_modules() {
  local root="$1" d
  { [ -d "$root/architecture/modules" ] && for d in "$root/architecture/modules"/*/; do
      [ -d "$d" ] && basename "$d"; done
    [ -d "$root/.claude/loop/verify" ] && for d in "$root/.claude/loop/verify"/*/; do
      [ -d "$d" ] && basename "$d"; done
  } 2>/dev/null | sed '/^$/d' | sort -u
}

# ── the brief row's scope: modules a build has REACHED (#896) ───────────────
#
# stage4_briefs_missing (gate-check.sh) owes only the plan's FIRST BRIEF row, and _ob_modules
# keys scope to brief DIRECTORIES — so a module with no brief has no directory and was owed
# nothing: 1 brief of 6 modules passed every gate while the other five were built with no access
# table or test plan (field, 3 of 4 unattended builds). This is the scope that closes it: every
# module an APPLIED script wrote to (docs/BUILD-LOG.md "applied" rows, written by exec.sh itself,
# so true when nobody remembers to say so), plus modules with a dispatch or verify run. A planned
# module the build has not reached owes nothing yet — briefs are written just in time, never
# stockpiled. Prints one module per line. The platform list is exec.sh's own (its brief advisory) plus the toolkit's own StyleGallery (Phase 2 gallery scripts) and the scaffold's MyFirstModule.
_ob_brief_units() {
  local root="$1" log n f mdir idx names rc tn ti awk_out
  # ONE index of every script file, built once per call (#896 review: a whole-tree find per applied
  # script took 0.29 s -> 10.4 s with 120 scripts and a large sources/ tree). Only mdlsource folders
  # are searched, in the three layouts the floor reads: <root>, <root>/app and <root>/apps/<App>.
  idx="$(for f in "$root/mdlsource" "$root/app/mdlsource" "$root"/apps/*/mdlsource; do
           [ -d "$f" ] && find "$f" -type f -name '*.mdl' -print 2>/dev/null
         done | LC_ALL=C sort -u)"
  names=""
  for log in "$root/docs/BUILD-LOG.md" "$root/app/docs/BUILD-LOG.md"; do
    [ -f "$log" ] || continue
    # LC_ALL=C: the result cell holds multibyte marks; BSD awk exits 2 on them in a UTF-8 locale.
    # A failure is "could not measure", said out loud (a "?" line), never an empty scope = PASS.
    n="$(tr -d '\r' < "$log" | LC_ALL=C awk -F'|' '
        NF >= 6 && tolower($5) ~ /(applied|partial)/ && tolower($5) !~ /(blocked|failed|refused|rolled)/ && $3 !~ /patch:/ {
          x = $3; gsub(/[ `]/, "", x); sub(/^done-/, "", x); print x }' 2>/dev/null)"; rc=$?
    if [ "$rc" -ne 0 ]; then echo "?cannot read ${log#$root/} ($rc)"; continue; fi
    names="$names
$n"
  done
  {
    # The log records the BASENAME only (exec.sh LOG_NAME), so a name shared by two files (sales/
    # 01-domain.mdl, hr/01-domain.mdl) is ambiguous. Over-owing is safer than under-owing: a module
    # owed but unbuilt is waivable, a built one read as PASS is the bug of #896. So the modules of
    # EVERY file sharing an applied name are owed (union).
    # The index and names go to awk as FILES: one -v argument is capped at ~128 KB (1,500 scripts).
    # ONE awk for the whole set (a fork per script cost 2.4 s for 120 scripts): index x names, then
    # each chosen file read once, comments stripped (`--` and /* */, exec.sh's own stripper) so a
    # commented-out statement names no module.
    tn="$(mktemp "${TMPDIR:-/tmp}/obbrief-n.XXXXXX")"; ti="$(mktemp "${TMPDIR:-/tmp}/obbrief-i.XXXXXX")"
    if [ -z "$tn" ] || [ -z "$ti" ]; then echo "?cannot create a temp file"; rm -f "$tn" "$ti"; else
    printf '%s\n' "$names" > "$tn"; printf '%s\n' "$idx" > "$ti"
    awk_out="$(LC_ALL=C awk -v namesf="$tn" -v idxf="$ti" '
      BEGIN {
        while ((getline ln < namesf) > 0) if (ln != "") want[ln] = 1
        close(namesf)
        m = 0; while ((getline ln < idxf) > 0) I[++m] = ln
        close(idxf)
        for (j = 1; j <= m; j++) {
          if (I[j] == "") continue
          b = I[j]; sub(/.*\//, "", b); done = 0
          if (b ~ /^done-/) { b = substr(b, 6); done = 1 }
          if (!(b in want)) continue
          c[b]++; P[b, c[b]] = I[j]; D[b, c[b]] = done; if (done) dn[b]++
        }
        re = "(create|alter|drop)[[:space:]]+(or[[:space:]]+modify[[:space:]]+)?(persistent[[:space:]]+|non-persistent[[:space:]]+)?[a-z_ ]*[[:space:]]\"?[A-Za-z_][A-Za-z0-9_]*\"?[.]"
        for (b in want) {
          if (!(b in c)) continue
          keep = 0; delete K
          for (k = 1; k <= c[b]; k++) K[++keep] = P[b, k]
          delete cnt
          for (k = 1; k <= keep; k++) {
            f = K[k]; inblk = 0; delete seen
            while ((getline line < f) > 0) {
              s = line; out = ""; i = 1
              while (i <= length(s)) {
                t = substr(s, i, 2)
                if (!inblk && t == "/*") { inblk = 1; i += 2; continue }
                if (inblk && t == "*/") { inblk = 0; i += 2; continue }
                if (!inblk && t == "--") break
                if (!inblk) out = out substr(s, i, 1)
                i++
              }
              lc = tolower(out)
              while (match(lc, re)) {
                tok = substr(out, RSTART, RLENGTH); out = substr(out, RSTART + RLENGTH); lc = substr(lc, RSTART + RLENGTH)
                sub(/"?[.]$/, "", tok); w = split(tok, W, /[[:space:]]+/); mod = W[w]; gsub(/"/, "", mod)
                if (mod != "") seen[mod] = 1
              }
            }
            close(f)
            for (mod in seen) cnt[mod]++
          }
          for (mod in cnt) print mod
        }
      }' 2>/dev/null)"; rc=$?
    rm -f "$tn" "$ti"
    if [ "$rc" -ne 0 ]; then echo "?module scan failed (awk exit $rc)"; else printf '%s\n' "$awk_out"; fi
    fi
    for mdir in "$root/.claude/loop/dispatch" "$root/.claude/loop/verify"; do
      [ -d "$mdir" ] && for f in "$mdir"/*/; do [ -d "$f" ] && basename "$f"; done
    done
  } 2>/dev/null | sed '/^$/d' | grep -vxE 'System|Administration|Atlas_Core|Atlas_Web_Content|Atlas_UI_Resources|MxModelReflection|CommunityCommons|Encryption|NanoflowCommons|WebActions|DeepLink|MxTest|StyleGallery|MyFirstModule' | LC_ALL=C sort -u
}

# ── the floor: owed by what was BUILT when nothing was planned ──────────────
#
# WHY (two field runs, 2026-11). Both were unattended requirements-driven builds with a full spec,
# clickable prototypes and a design system supplied. Run 1 skipped stages 1-4 outright: no BRDs,
# no blueprint, no build plan, no module briefs. It built about 78 pages across several apps,
# wrote 0 UI review reports, never ran page-fidelity.js, and the gate printed
#     Obligation look  PASS — no module has been opened for work yet; nothing owed
# for look, fidelity, sweep and journeys alike, because _ob_modules() keys scope to briefs and
# verify runs — artifacts of exactly the stages the run skipped. The screens missed whole sections
# the prototypes show. Run 2, another kit, the same: one glance at the prototypes, no per-screen
# look. The more stages a project skips, the quieter this check got; that inversion is the bug.
#
# So when the planned scope is EMPTY, the built scope is owed: every module that holds a page.
# A planned scope, when there is one, is left exactly as it was (a project with briefs keeps
# today's verdicts; an app that predates the toolkit still owes nothing for unbriefed modules).
#
# Where built pages are read from, first source that yields any page wins:
#   1. the look ledger  .claude/loop/look/owed.tsv, column 3 (Module.Page) — written by exec.sh
#   2. page statements in the project's *.mdl scripts (CREATE / CREATE OR REPLACE|MODIFY / ALTER
#      PAGE, the shapes look-ledger.sh's look_pages_in() was captured from; *.test.mdl skipped)
#   3. the model, via .claude/loop/page-scope.json "inScope" — written by bin/page-scope.sh
# Each is looked for at <root>, <root>/app and <root>/apps/* — single-tree, two-tree and the
# several-apps-in-one-repo layout of the field run. (When the multi-app resolver lands in
# bin/lib/_common.sh, this list should defer to it.) No mxcli call: the gate stays read-only and
# fork-cheap; page-scope.sh is the remedy named when nothing can be read.
#
# Entry mode existing-app-change ($2): source 3 is never read. page-scope.json lists the WHOLE
# model, so it would make every legacy module owe every row — against this table's own rule that
# an app owes nothing for modules nobody is building. The ledger and the scripts name only pages
# this change wrote (review of #787).
#
# Sets _OB_BUILT_PAGES (Module.Page lines, unique) and _OB_BUILT_SRC (where they came from), or
# _OB_BUILT_SRC="" with _OB_BUILT_MPR=1 when a model exists but no source could count its pages.
# _OB_BUILT_SCRIPTS is the number of *.mdl build scripts found (build evidence, see below).
_OB_BUILT_PAGES=""; _OB_BUILT_SRC=""; _OB_BUILT_MPR=0; _OB_BUILT_DONE=""; _OB_BUILT_SCRIPTS=0; _OB_BUILT_ROOTS=""
_ob_built_pages() {
  local root="$1" mode="${2:-}" t f roots
  [ "$_OB_BUILT_DONE" = "$root|$mode" ] && return 0
  _OB_BUILT_DONE="$root|$mode"; _OB_BUILT_PAGES=""; _OB_BUILT_SRC=""; _OB_BUILT_MPR=0; _OB_BUILT_SCRIPTS=0
  roots="$root"$'\n'"$root/app"
  for t in "$root"/apps/*/; do [ -d "$t" ] && roots="$roots"$'\n'"${t%/}"; done
  _OB_BUILT_ROOTS="$roots"

  # 1. look ledger
  local IFS=$'\n'
  for t in $roots; do
    f="$t/.claude/loop/look/owed.tsv"
    [ -s "$f" ] && _OB_BUILT_PAGES="$_OB_BUILT_PAGES$(awk -F'\t' '$3 ~ /^[A-Za-z0-9_]+\.[A-Za-z0-9_]+$/ {print $3}' "$f" 2>/dev/null)"$'\n'
  done
  _OB_BUILT_PAGES="$(printf '%s' "$_OB_BUILT_PAGES" | sed '/^$/d' | LC_ALL=C sort -u)"
  if [ -n "$_OB_BUILT_PAGES" ]; then _OB_BUILT_SRC=".claude/loop/look/owed.tsv"; return 0; fi

  # 2. page statements in *.mdl scripts. Pruned: VCS, dependencies, Mendix build output and the
  # toolkit's own loop state — none of them is a build script, and deployment/ can be huge.
  local scripts
  scripts="$(find -H "$root" -maxdepth 7 \( -name .git -o -name node_modules -o -name deployment \
      -o -name .claude -o -name javasource -o -name vendorlib -o -name widgets -o -name themesource \
      -o -name theme -o -name resources \) -prune -o -type f -name '*.mdl' ! -name '*.test.mdl' -print 2>/dev/null \
      | LC_ALL=C sort)"
  [ -n "$scripts" ] && _OB_BUILT_SCRIPTS="$(printf '%s\n' "$scripts" | wc -l | tr -d ' ')"
  if [ -n "$scripts" ]; then
    # Same statement shapes and comment rules as look_pages_in() (project-bin/look-ledger.sh);
    # the last statement on a page across the scripts, in path order, decides (DROP removes).
    _OB_BUILT_PAGES="$(printf '%s\n' "$scripts" | tr '\n' '\0' | xargs -0 awk '
      FNR == 1 { inc = 0 }
      /^[[:space:]]*\/\*/ { inc=1 }
      inc { if ($0 ~ /\*\//) inc=0; next }
      /^[[:space:]]*--/ { next }
      { l=toupper($0); act="" }
      l ~ /^[[:space:]]*(CREATE([[:space:]]+OR[[:space:]]+(REPLACE|MODIFY))?|ALTER)[[:space:]]+PAGE[[:space:]]/ { act="owe" }
      l ~ /^[[:space:]]*DROP[[:space:]]+PAGE[[:space:]]/ { act="drop" }
      act != "" {
        s=$0; sub(/^[[:space:]]*/, "", s)
        n=split(s, w, /[[:space:]]+/); j=0
        for (i=1; i<=n; i++) if (toupper(w[i])=="PAGE") { j=i+1; break }
        if (act=="drop" && toupper(w[j])=="IF" && toupper(w[j+1])=="EXISTS") j+=2
        name=w[j]; sub(/[(;{].*$/, "", name); gsub(/"/, "", name)
        if (name ~ /^[A-Za-z0-9_]+\.[A-Za-z0-9_]+$/) last[name]=act
      }
      END { for (p in last) if (last[p]=="owe") print p }' 2>/dev/null | LC_ALL=C sort -u)"
    if [ -n "$_OB_BUILT_PAGES" ]; then _OB_BUILT_SRC="page statements in *.mdl scripts"; return 0; fi
  fi

  # 3. the model, as page-scope.sh recorded it — never for existing-app-change (header above)
  [ "$mode" = "existing-app-change" ] && roots=""
  for t in $roots; do
    f="$t/.claude/loop/page-scope.json"
    [ -s "$f" ] || continue
    _OB_BUILT_PAGES="$_OB_BUILT_PAGES$(tr -d '\r' < "$f" | awk '
      /"inScope"[[:space:]]*:/ { on=1 }
      on { s=$0; while (match(s, /"[A-Za-z0-9_]+\.[A-Za-z0-9_]+"/)) { print substr(s, RSTART+1, RLENGTH-2); s=substr(s, RSTART+RLENGTH) }
           if ($0 ~ /\]/) exit }')"$'\n'
  done
  _OB_BUILT_PAGES="$(printf '%s' "$_OB_BUILT_PAGES" | sed '/^$/d' | LC_ALL=C sort -u)"
  if [ -n "$_OB_BUILT_PAGES" ]; then _OB_BUILT_SRC=".claude/loop/page-scope.json (the model)"; return 0; fi

  # Nothing readable. A model on disk means pages may exist uncounted: say so, never "0 pages".
  for t in $_OB_BUILT_ROOTS; do
    for f in "$t"/*.mpr; do [ -f "$f" ] && { _OB_BUILT_MPR=1; break 2; }; done
  done
  return 0
}

# "<n> pages in <m> modules (A 30, B 12, ...)" for the built scope; modules on stdout via _OB_BUILT_MODS.
_OB_BUILT_MODS=""; _OB_BUILT_SUMMARY=""
_ob_built_scope() {
  _ob_built_pages "$1" "${2:-}"
  _OB_BUILT_MODS=""; _OB_BUILT_SUMMARY=""
  [ -n "$_OB_BUILT_PAGES" ] || return 0
  _OB_BUILT_MODS="$(printf '%s\n' "$_OB_BUILT_PAGES" | awk -F. '{print $1}' | LC_ALL=C sort -u)"
  # Sorted by module name before the count, so the line is the same on every run and platform.
  _OB_BUILT_SUMMARY="$(printf '%s\n' "$_OB_BUILT_PAGES" | awk -F. '{print $1}' | LC_ALL=C sort | uniq -c | awk '
    { t += $1; m++; o = o (m > 1 ? ", " : "") $2 " " $1 }
    END { printf "%d page(s) built in %d module(s) (%s)", t, m, o }')"
}

# Does the artifact exist for this unit? Echoes the file that discharges it, or nothing.
_ob_find() {
  local root="$1" match="$2" pattern="$3" unit="$4" resolved f
  if [ "$match" = "brief" ]; then
    # Any recognised brief form (gate-check.sh stage4_briefs_missing reads the same three):
    # <M>/module-brief.md, <M>-brief.md, or a `## Module brief — <M>` section in the plan.
    for f in "$root/architecture/modules/$unit/module-brief.md" "$root/architecture/modules/$unit-brief.md"; do
      [ -s "$f" ] && { printf '%s\n' "$f"; return 0; }
    done
    f="$root/architecture/build-plan.md"
    if [ -s "$f" ]; then
      local _bp_units; _bp_units="$(tr -d '\r' < "$f" | sed -nE 's/^#+[[:space:]]+Module brief[[:space:]]+(—|–|-|:)[[:space:]]*([A-Za-z0-9_]+).*/\2/p')"
      grep -qx -- "$unit" <<<"$_bp_units" && printf '%s\n' "$f"
    fi
    return 0
  fi
  if [ "$match" = "path" ]; then
    resolved="${pattern//<Module>/$unit}"
    [ -s "$root/$resolved" ] && printf '%s\n' "$root/$resolved"
    return 0
  fi
  # match=names: any non-empty file matching the glob that MENTIONS the unit — NEWEST FIRST.
  #
  # Glob order is alphabetical, which for `ui-review-<date>.html` means OLDEST first, and this
  # returned the first match. So a project that reviewed its module again — properly, with
  # PROOF-OF-LOOK citations and committed screenshots — still reported
  # `look FAULT: NO PROOF-OF-LOOK`, because a superseded report from an earlier date sorted
  # ahead of it and was the only one ever read. The remedy the message names (add the proof)
  # therefore could not clear the finding, which is the worst shape a guard can take: it points
  # at a fix that does not work.
  #
  # Newest-first is right for every obligation here, not just LOOK. These ask "has this pass
  # been performed on the model as it stands", and the newest evidence is the evidence;
  # `_ob_stale` already refuses a mark the model has been built past, so recency cannot smuggle
  # in a stale one. Sort by the filename's date when it has one (the modern schema names it),
  # falling back to mtime — a dateless file should not outrank a dated one by accident.
  #
  # Found 2026-09-01 on a dashboard-publishing migration: three review reports, the newest with
  # five citations and five committed captures, the oldest with none. The oldest won.
  local sorted f d mt
  # "$root" quoted, $pattern left bare so it still globs: a root holding a space ("My Project")
  # split into two words that are not files, and every report read as missing (#919).
  sorted="$(for f in "$root"/$pattern; do
              [ -s "$f" ] || continue
              d="$(basename "$f" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}' | head -1)"
              [ -n "$d" ] || d="0000-00-00"
              # SUB-SECOND mtime, GNU first then BSD — on GNU `stat -f` succeeds with the wrong
              # meaning, so GNU-first is mandatory here (bin/check-portability.sh enforces it).
              # Whole seconds are not enough: two reports written by the same session land in
              # the same second, tie, and fall through to the alphabetical last resort — which
              # is how a same-date pair was decided by a hyphen in the 2026-09-01 field case.
              mt="$(stat -c %.9Y "$f" 2>/dev/null || stat -f %Fm "$f" 2>/dev/null \
                    || stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null || echo 0)"
              printf '%s\t%s\t%s\n' "$d" "${mt:-0}" "$f"
            done | LC_ALL=C sort -k1,1r -k2,2nr -k3,3r | cut -f3)"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if [ "$unit" = "-" ] || grep -qF -- "$unit" "$f" 2>/dev/null; then printf '%s\n' "$f"; fi
  done <<OB_SORTED
$sorted
OB_SORTED
  return 0
}

# _ob_journeys_ran <summary.tsv> → 0 if verify-module.sh recorded that the journeys actually ran.
#
# The journeys obligation's artifact is .claude/loop/verify/<Module>/summary.tsv, and
# verify-module.sh writes that file's header on EVERY run — runtime down, journeys skipped by
# flag, runner faulted. So "the file exists" proved only that verify-module.sh was started, and a
# module whose journeys never ran read as discharged (#709). Evidence is the journeys row itself:
#   PASS / FINDING            the runner ran (whether it went green is the gate's question, not this one)
#   SKIPPED "(N/A: …"         the module has 0 pages in the page scope — nothing to journey
# Anything else — no journeys row, FAULT, SKIPPED by flag / dependency — is no run. The positive
# control row ("journeys (positive control …)") proves the runner can fail, not that the module's
# journeys passed, so it never counts.
_ob_journeys_ran() {
  awk -F'\t' '
    $1 ~ /^journeys( |$)/ && $1 !~ /positive control/ {
      if ($2 == "PASS" || $2 == "FINDING") { ok = 1 }
      else if ($2 == "SKIPPED" && $5 ~ /^\(N\/A/) { ok = 1 }
    }
    END { exit ok ? 0 : 1 }' "$1" 2>/dev/null
}

# _ob_negative_verdict <obligation> <mark> → prints "FAIL:<why>" or "INCOMPLETE:<why>" and returns 0
# when the mark discharges the row by presence but states a negative verdict itself; returns 1
# otherwise. Field regression run, 2026-11-17: `skeleton` read "PASS — 1 of 1 discharged" over a
# docs/skeleton-proof.md that said "3 of 6 rows - row 2 NOT MET ... Skeleton NOT proven", and
# `journeys` read PASS over a summary.tsv whose positive-control row was FINDING.
#   skeleton  the line that states the denominator (walking-skeleton.md completion 6): an explicit
#             NOT MET / NOT proven / unproven is FAIL; a plain "N of M" with N<M is INCOMPLETE (the
#             skill's own `4 of 5 — <row> NOT RUN`: honest, but the skeleton is not proven).
#             Deliberately NOT keyed on the word "fail": the prescribed line contains "fail-control".
#   journeys  the positive-control row of summary.tsv: FINDING is FAIL. PASS passes. No row (--quick,
#             a summary from before the row existed) or a FAULT/SKIPPED row is no verdict: NOT
#             negative; _ob_control_unrecorded says so out loud instead.
_ob_negative_verdict() {
  case "$1" in
    skeleton)
      local line frag n m
      # The verdict line is the one walking-skeleton.md prescribes ("Skeleton proven …" / "Skeleton
      # NOT proven …"); only without one, the first line that states a denominator.
      # LC_ALL=C: the 4 KB cut can split a multibyte character; a UTF-8 grep/sed then drops the line.
      local txt; txt="$(LC_ALL=C head -c 4000 "$2" 2>/dev/null | LC_ALL=C tr -d '\r\0')"
      line="$(printf '%s\n' "$txt" | LC_ALL=C grep -iE -m1 -- 'skeleton[[:space:]]+(not[[:space:]]+)?proven')"
      [ -n "$line" ] || line="$(printf '%s\n' "$txt" \
        | LC_ALL=C grep -iE -m1 -- '[0-9]+[[:space:]]+of[[:space:]]+[0-9]+|[0-9]+[[:space:]]*/[[:space:]]*[0-9]+')" || return 1
      if grep -qiE -- 'not[[:space:]]+met|not[[:space:]]+proven|unproven' <<<"$line"; then
        printf 'FAIL:%s' "$(printf '%s' "$line" | cut -c1-120)"; return 0
      fi
      # "N of M" first: a slash form can be a date (2026/11/17).
      frag="$(printf '%s' "$line" | grep -oiE -m1 '[0-9]+[[:space:]]+of[[:space:]]+[0-9]+' | head -1)"
      [ -n "$frag" ] || frag="$(printf '%s' "$line" | grep -oE -m1 '[0-9]+[[:space:]]*/[[:space:]]*[0-9]+' | head -1)"
      n="${frag%%[!0-9]*}"; m="${frag##*[!0-9]}"
      if [ -n "$n" ] && [ -n "$m" ] && [ "$n" -lt "$m" ]; then
        printf 'INCOMPLETE:%s of %s rows' "$n" "$m"; return 0
      fi
      return 1 ;;
    demo-data)  # skills/fixture-seeding.md "Demo data per role": one `NOT DONE: <Role> — <why>` line per unproven role
      local nd_roles="" nd_n=0 nd_line nd_role
      while IFS= read -r nd_line; do
        nd_role="$(printf '%s\n' "$nd_line" | sed -E 's/^[[:space:]]*[Nn][Oo][Tt][[:space:]]+[Dd][Oo][Nn][Ee][[:space:]]*:?[[:space:]]*//; s/[[:space:]]+(—|-|:).*$//; s/[[:space:]]+$//')"
        [ -n "$nd_role" ] || continue
        # a role the register waives is accounted for; any other is owed
        _ob_waiver "${reg:-}" demo-data "$nd_role" >/dev/null 2>&1 && continue
        nd_n=$((nd_n+1)); nd_roles="$nd_roles${nd_roles:+, }$nd_role"
      done <<< "$(tr -d '\r' < "$2" 2>/dev/null | grep -iE '^[[:space:]]*NOT[[:space:]]+DONE')"
      if [ "$nd_n" -eq 0 ]; then
        # "N of N roles" over a file that names no role proves nothing: PASS needs a `role:` line per proven role
        # (or a waived NOT DONE line standing in for one).
        grep -qiE '^[[:space:]]*(role[[:space:]]*:|NOT[[:space:]]+DONE)' "$2" 2>/dev/null && return 1
        printf 'INCOMPLETE:no `role:` lines — a stated denominator with no role named'; return 0
      fi
      printf 'INCOMPLETE:%s role(s) with no seeded records and no waiver: %s' "$nd_n" "$nd_roles"; return 0 ;;
    journeys)
      [ "$(_ob_control_row "$2")" = FINDING ] || return 1
      printf 'FAIL:positive control FINDING — the runner could not prove every rung able to go red (21-journeys-control.log)'
      return 0 ;;
  esac
  return 1
}

# _ob_control_row <summary.tsv> → the verdict cell of the journeys positive-control row, or empty.
_ob_control_row() {
  awk -F'\t' '$1 ~ /^journeys/ && $1 ~ /positive control/ { v = $2 } END { print v }' "$1" 2>/dev/null
}

# _ob_control_unrecorded <summary.tsv> → 0 when no control verdict was recorded (PASS/FINDING absent).
_ob_control_unrecorded() {
  case "$(_ob_control_row "$1")" in PASS|FINDING) return 1 ;; *) return 0 ;; esac
}

# A denominator is a first line that counts something out of something: "12 of 12 pages reviewed".
# Deliberately loose — the wording belongs to the skill, only the shape is mechanical.
# _ob_denom_head <mark> -> the first 4 KB, CR/NUL stripped, without the UX rubric counts: "RUBRIC: 1 of 2
# screens pass" counts screens that passed, never what the pass covered. The text is stripped, not
# the line, so a minified one-line report keeps its headline. LC_ALL=C: a split or non-UTF-8 byte
# must neither stop `[^<]*` nor make BSD sed/tr abort.
_ob_denom_head() {
  LC_ALL=C head -c 4000 "$1" 2>/dev/null | LC_ALL=C tr -d '\r\0' \
    | LC_ALL=C sed -E 's#RUBRIC-FAIL:[^<]*##g; s#RUBRIC:[^0-9]{0,40}[0-9]+[[:space:]]*([Oo][Ff]|/)[[:space:]]*[0-9]+##g'
}
_ob_has_denominator() {
  grep -qiE -- '[0-9]+[[:space:]]+of[[:space:]]+[0-9]+|[0-9]+[[:space:]]*/[[:space:]]*[0-9]+' \
    <<<"$(_ob_denom_head "$1")"
}

# _ob_denom_shortfall <mark> [<obligation>] -> prints "N of M" (plus the NOT DONE count when there is one) and
# returns 0 when the stated denominator is NOT met; returns 1 when N = M, when no denominator can
# be read, or when the shortfall is accounted for (#898). "3 of 8 pages looked at" used to
# discharge the look because _ob_has_denominator only asked that SOME "N of M" appear.
# Met = N equals M, or the mark lists each missing item as a `NOT DONE` line (`NOT DONE: <item>`
# or `<#> NOT DONE — <reason>`, the shapes must-haves.md prescribes) and those lines number M - N.
# N greater than M is a shortfall too: a count that cannot be read is not a covered one.
# Same 4 KB window and "N of M" before "N/M" rule as the rest of this file; a slash form that is
# part of a date (2026/11/17) is skipped. Only the stated numbers are compared: the real page or
# element count is not cross-checked, because no obligations.tsv column names a source for it
# (the look report may cover several modules; the sweep's M is the DOM at sweep time).
_ob_denom_shortfall() {
  local txt frag n m nd
  # must-haves: its N already counts rows "ticked or NOT DONE" (skills/must-haves.md), so a NOT DONE
  # line is never a second way to account for a gap there: N = M only.
  txt="$(_ob_denom_head "$1")"
  frag="$(printf '%s\n' "$txt" | grep -oiE -m1 '[0-9]+[[:space:]]+of[[:space:]]+[0-9]+' | head -1)"
  [ -n "$frag" ] || frag="$(printf '%s\n' "$txt" | grep -oE '(^|[^0-9/])[0-9]+[[:space:]]*/[[:space:]]*[0-9]+($|[^0-9/])' | head -1 | grep -oE '[0-9]+[[:space:]]*/[[:space:]]*[0-9]+')"
  [ -n "$frag" ] || return 1
  n="${frag%%[!0-9]*}"; m="${frag##*[!0-9]}"
  [ -n "$n" ] && [ -n "$m" ] || return 1
  [ "$n" -eq "$m" ] && return 1
  nd=0
  if [ "$n" -lt "$m" ] && [ "${2:-}" != "must-haves" ]; then
    nd="$(tr -d '\r' < "$1" 2>/dev/null | grep -ciE 'NOT[[:space:]]+DONE[[:space:]]*[:—-]' || true)"
    [ "${nd:-0}" -eq $((m - n)) ] && return 1
  fi
  printf '%s of %s%s' "$n" "$m" "$([ "$nd" -gt 0 ] && printf ', %s NOT DONE line(s) for %s missing' "$nd" $((m - n)))"
  return 0
}

# _ob_stale <project-root> <artifact>  → prints "<hash>+<n>" and returns 0 if the mark has
# expired; returns 1 if current, unstamped, or unmeasurable.
#
# A review artifact may stamp the commit it was true at: "VALID AT: <short-hash>"
# (module-review.md stage 5 — the LOOK report headline). If commits touching the model (*.mpr,
# mdlsource/) exist after that hash, the artifact describes a model that no longer exists and
# the pass is owed again. Measured consequence, 2026-08-22: a month-old green LOOK report was
# cited for a page several later build sessions had changed underneath it — no page title, an
# unstyled nav bar, a missing field, none of it in the report.
#
# Opt-in by the artifact itself carrying the stamp: reports that predate the rule are left
# alone (this check must never retro-brick a project — the reverse, a stamped report going
# quietly stale, is the failure being retired). Unmeasurable (no git, hash unknown here) also
# returns 1: an instrument reports what it measured, and "could not measure" must not read as
# "expired".
#
# "Newest" is by COMMIT TIME, not by position (#155). A report kept as one dated file with an
# addendum per build row carries several stamps; whether the author appends addenda at the
# bottom or prepends them under the headline, the stamp that says the most recent thing is the
# one whose commit is newest. If ANY stamp does not resolve here (history rewritten by a squash
# or rebase, a shallow clone), the order of the stamps cannot be measured, so the last stamp in
# the file is returned, as before: picking an older resolvable stamp instead would report STALE
# on a report this checker cannot actually date (review of #321).
_ob_valid_at_stamps() {
  tr -d '\r' < "$1" 2>/dev/null \
    | grep -oiE 'VALID[[:space:]]+AT:?[[:space:]]*[0-9a-f]{7,40}' \
    | grep -oiE '[0-9a-f]{7,40}$'
}
_ob_newest_stamp() {
  local root="$1" hit="$2" h t best="" best_t=-1 last="" unresolved=0
  while IFS= read -r h; do
    [ -n "$h" ] || continue
    last="$h"
    t="$(git -C "$root" show -s --format=%ct "${h}^{commit}" 2>/dev/null || true)"
    if [ -z "$t" ]; then unresolved=1; continue; fi
    if [ "$t" -ge "$best_t" ]; then best="$h"; best_t="$t"; fi
  done <<< "$(_ob_valid_at_stamps "$hit")"
  [ "$unresolved" = 1 ] && best=""
  printf '%s' "${best:-$last}"
}
_ob_stale() {
  local root="$1" hit="$2" hash n
  hash="$(_ob_newest_stamp "$root" "$hit")"
  [ -n "$hash" ] || return 1
  git -C "$root" cat-file -e "${hash}^{commit}" 2>/dev/null || return 1
  n="$(git -C "$root" log --oneline "${hash}..HEAD" -- '*.mpr' mdlsource 2>/dev/null | wc -l | tr -d ' ')"
  [ "${n:-0}" -gt 0 ] || return 1
  printf '%s+%s' "$hash" "$n"
  return 0
}

# _ob_stale_by <project-root> <stamp-hash> → ", newest <sha> <subject>" naming the latest model commit
# past the stamp (what made the mark stale), or nothing. Same pathspec as _ob_stale. Subject is cut
# to 60 chars and stripped of non-printable characters so it cannot break the one-line verdict.
_ob_stale_by() {
  local line
  line="$(git -C "$1" log -1 --format='%h %s' "${2}..HEAD" -- '*.mpr' mdlsource 2>/dev/null | tr -cd '[:print:]' | cut -c1-60)"
  [ -n "$line" ] && printf ', newest %s' "$line"
  return 0
}

# _ob_proto_sha <project-root> → prints the SHA-256 of the assembled prototype (CR-stripped), or nothing when
# there is none / no hash tool (unmeasurable, never "expired"). Looked up at design/ then app/design/
# (the two layouts). Memoized: one hash per run, not one per candidate report.
_OB_PROTO_SHA=""; _OB_PROTO_SHA_DONE=""
_ob_proto_sha() {
  local root="$1" f
  if [ "$_OB_PROTO_SHA_DONE" != "$root" ]; then
    _OB_PROTO_SHA_DONE="$root"; _OB_PROTO_SHA=""
    for f in "$root/design/prototype.html" "$root/app/design/prototype.html"; do
      [ -s "$f" ] || continue
      # CR stripped before hashing, as assemble-prototype.js does: a Windows autocrlf checkout of
      # an LF-assembled prototype must not read STALE.
      _OB_PROTO_SHA="$(tr -d '\r' < "$f" | { sha256sum 2>/dev/null || shasum -a 256 2>/dev/null; } | awk '{print $1; exit}')"
      break
    done
  fi
  printf '%s' "$_OB_PROTO_SHA"
}
# _ob_proto_stamp <report> → the report's "PROTOTYPE-SHA: <hex>" stamp (the FIRST one — the headline, right after the first line per design-artifacts.md Step 3 — wins; a later sentence quoting the LOOK it replaces never decides, #922), or nothing.
_ob_proto_stamp() {
  tr -d '\r' < "$1" 2>/dev/null | grep -oiE 'PROTOTYPE-SHA:?[[:space:]]*[0-9a-f]{8,64}' | head -1 | grep -oiE '[0-9a-f]{8,64}$' | tr 'A-F' 'a-f'
}
# _ob_proto_stale <project-root> <report> → prints the stamp and returns 0 when the prototype the
# report looked at is not the one on disk now; returns 1 when it matches or cannot be measured.
#
# WHY A CONTENT HASH (#632). The prototype went to the product owner twice, v1 and v2, both
# overflowing at phone width. A LOOK of v1 must not discharge v2. assemble-prototype.js is
# deterministic (same wireframes, same bytes) and prints this hash, so the stamp changes exactly
# when what the user clicks changes, and survives a fresh clone (mtimes do not).
_ob_proto_stale() {
  local root="$1" hit="$2" cur stamp
  cur="$(_ob_proto_sha "$root")"; [ -n "$cur" ] || return 1
  stamp="$(_ob_proto_stamp "$hit")"; [ -n "$stamp" ] || return 1
  case "$cur" in "$stamp"*) return 1 ;; esac
  printf '%s' "$stamp"; return 0
}

# _ob_look_proof_broken <project-root> <report>  → prints WHY the proof is broken and returns 0;
# returns 1 when the proof holds or the report predates the rule.
#
# THE PROOF-OF-LOOK RULE (module-review.md stage 5). A LOOK verdict is only evidence if the
# reviewer actually looked at rendered pixels. The 2026-08-22 escape proved a report can cite
# CSS declarations page after page ("grid-template-columns: repeat(4,1fr) — matches wireframe")
# while the render is ragged, a field is missing and the page has no title. Prose rules did not
# stop it, because nothing mechanical distinguished a pixel review from a CSS read. This does:
#
#   Each reviewed page cites its screenshot, one line, greppable inside the HTML:
#       PROOF-OF-LOOK: <Module.PageName> = <path relative to the report>
#   and the checker verifies what a citation cannot fake:
#     1. at least as many citations as the headline's reviewed-page count;
#     2. every cited file EXISTS on disk and is ≥ 10 KB — a real full-page PNG is hundreds of
#        KB; a blank capture or a placeholder is not (base64 embeds in the report are display,
#        not proof: they cannot be checked for freshness);
#     3. every cited file is NEWER than the VALID AT commit OF ITS OWN SECTION — shots are
#        taken during the review, after the last model commit; citing last month's screenshots
#        fails here. "Its section" = the nearest VALID AT stamp above the citation (a citation
#        above every stamp belongs to the first stamp: the headline's).
#
#   Why per-section and not "one report per pass" (#155, field run 2026-09-26): projects keep
#   one dated review file and append an addendum per build row, each with its own VALID AT and
#   its own PROOF-OF-LOOK lines. Judging every citation against the single newest stamp made the
#   first section's honest proofs "older than VALID AT", so the only way back to green was to
#   re-shoot every page and delete the earlier proof lines — erasing the review history to
#   satisfy the checker. Each section is a pass; each pass is judged by its own stamp. Staleness
#   of the report as a whole is still decided by the newest stamp (_ob_stale).
#   A report that fails is treated exactly like no report (FAULT): a visual verdict with no
#   verifiable screenshot behind it is a CSS review wearing a LOOK report's clothes.
#
# Adoption boundary: reports whose filename date (ui-review-<YYYY-MM-DD>*.html) is on/after
# 2026-08-23 owe the proof; older reports are left alone (never retro-brick, same stance as
# _ob_stale). A dateless filename that matched the artifact glob owes it too — the modern
# schema names its date. Freshness (rule 3) is checked only when VALID AT resolves in git and
# the mtime is measurable; an instrument reports what it measured, and "could not measure"
# must not read as "broken".
_OB_LOOK_PROOF_SINCE="2026-08-23"
_ob_look_proof_broken() {
  local root="$1" hit="$2" fdate reldir entries n_cited=0 missing="" small="" oldshots=""
  fdate="$(basename "$hit" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}' | head -1)"
  if [ -n "$fdate" ] && [[ "$fdate" < "$_OB_LOOK_PROOF_SINCE" ]]; then return 1; fi

  # One ordered token stream of stamps and citations, so each citation knows its section.
  # grep -o emits matches left to right within a line, lines in order: a minified one-line
  # report sections the same way as a pretty-printed one.
  local tokens
  tokens="$(tr -d '\r' < "$hit" | grep -oiE 'VALID[[:space:]]+AT:?[[:space:]]*[0-9a-f]{7,40}|PROOF-OF-LOOK:[[:space:]]*[^=<]+=[[:space:]]*[^<>[:space:]]+')"
  entries="$(printf '%s\n' "$tokens" | grep -E '^PROOF-OF-LOOK:' || true)"
  if [ -z "$entries" ]; then
    printf 'no PROOF-OF-LOOK citations — verdicts with no screenshot on disk are a CSS review'
    return 0
  fi

  # Headline denominator: first number of "N of M pages" is how many pages claim review.
  local claimed
  claimed="$(_ob_denom_head "$hit" \
    | grep -oiE '[0-9]+[[:space:]]+of[[:space:]]+[0-9]+' | head -1 | awk '{print $1}')"

  # Section stamp for freshness: starts at the FIRST stamp in the file (so citations above
  # every stamp belong to the headline's), then each stamp met in the stream opens a section.
  # Unresolvable stamp → that section's freshness is unmeasured, not failed.
  local vhash="" vtime="" first_stamp
  first_stamp="$(printf '%s\n' "$tokens" | grep -iE '^VALID' | head -1 | grep -oiE '[0-9a-f]{7,40}$')"
  vhash="$first_stamp"
  [ -n "$vhash" ] && vtime="$(git -C "$root" show -s --format=%ct "${vhash}^{commit}" 2>/dev/null || true)"

  reldir="$(dirname "$hit")"
  local line page shot f sz mt
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    case "$line" in
      PROOF-OF-LOOK:*) ;;
      [Vv][Aa][Ll][Ii][Dd]*)
         line="$(printf '%s' "$line" | grep -oiE '[0-9a-f]{7,40}$')"
         if [ "$line" != "$vhash" ]; then
           vhash="$line"; vtime=""
           [ -n "$vhash" ] && vtime="$(git -C "$root" show -s --format=%ct "${vhash}^{commit}" 2>/dev/null || true)"
         fi
         continue ;;
      *) continue ;;   # a lower-case "proof-of-look:" was never a citation (case-sensitive, as before)
    esac
    page="$(printf '%s' "$line" | sed 's/^PROOF-OF-LOOK:[[:space:]]*//;s/[[:space:]]*=.*$//')"
    shot="$(printf '%s' "$line" | sed 's/^.*=[[:space:]]*//')"
    n_cited=$((n_cited+1))
    case "$shot" in /*) f="$shot" ;; *) f="$reldir/$shot" ;; esac
    if [ ! -f "$f" ]; then missing="$missing $page"; continue; fi
    sz="$(wc -c < "$f" 2>/dev/null | tr -d ' ')"
    if [ "${sz:-0}" -lt 10240 ]; then small="$small $page"; continue; fi
    if [ -n "$vtime" ]; then
      mt="$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null || true)"
      [ -n "$mt" ] && [ "$mt" -lt "$vtime" ] && oldshots="$oldshots $page"
    fi
  done <<< "$tokens"

  local why=""
  [ -n "$missing" ] && why="cited screenshots not on disk:$missing"
  [ -n "$small" ] && why="${why:+$why; }cited screenshots under 10KB (blank/placeholder):$small"
  # The remedy is named in the message (#357): after a partial re-take, agents read this FAULT as
  # "re-shoot the whole module" or "accept the FAULT", because nothing pointed at the addendum form.
  [ -n "$oldshots" ] && why="${why:+$why; }screenshots older than their section's VALID AT (a previous review's shots):$oldshots — partial re-take? keep the old section and its original stamp (restore it if bumped); append an addendum (VALID AT: <model commit the shots were taken on> + PROOF-OF-LOOK for the re-shot pages) — module-review.md stage 5"
  if [ -n "$claimed" ] && [ "$n_cited" -lt "$claimed" ]; then
    why="${why:+$why; }$n_cited citation(s) for $claimed reviewed page(s)"
  fi
  [ -z "$why" ] && return 1
  printf '%s' "$why"
  return 0
}

# _ob_build_evidence <current-stage-rank> → prints what shows the model has been BUILT ON, or
# nothing. A .mpr alone is not that: init-project.sh scaffolds projects that have one from day
# one, and an existing app arrives with one. The "pages could not be counted" FAULT fires only
# with this evidence; with none, the honest reading is "no module has been opened" (review of
# #787: every Stage P project with a .mpr read FAULT on six rows, and bin/status.sh's
# "modules opened: 0" turned into "≥1"). Evidence, any of:
#   - an exec row in docs/BUILD-LOG.md (exec.sh's "| <ISO date> | `script` |" table rows)
#   - *.mdl build scripts on disk (counted by _ob_built_pages)
#   - gate-check's derived Current stage at 5 or later
# Not the register's stage alone as the switch: the field run had no Current stage line at all.
_ob_build_evidence() {
  local cur_rank="$1" t f
  local IFS=$'\n'
  for t in $_OB_BUILT_ROOTS; do
    f="$t/docs/BUILD-LOG.md"
    [ -s "$f" ] && grep -qE '^\| [0-9]{4}-[0-9]{2}-[0-9]{2}T[^|]*\| `' "$f" 2>/dev/null \
      && { printf 'exec rows in %s' "${f#"$t"/}"; return 0; }
  done
  [ "${_OB_BUILT_SCRIPTS:-0}" -gt 0 ] && { printf '%s *.mdl script(s) with no page statement' "$_OB_BUILT_SCRIPTS"; return 0; }
  [ "$cur_rank" -ge 6 ] && [ "$cur_rank" -lt 99 ] && { printf 'derived Current stage is 5 or later'; return 0; }
  return 1
}

# ── the forward check ───────────────────────────────────────────────────────
# mxtk_obligations_report <project-dir> [register-path]
# Prints one line per obligation. Sets MXTK_OB_STATUS to the worst verdict seen.
mxtk_obligations_report() {
  local root="$1" reg="${2:-$1/PROJECT.md}"
  MXTK_OB_STATUS="PASS"; MXTK_OB_LINES=""
  # Counts for the run summary. The verdict lines are printed here, far above the
  # summary a reader actually quotes; without these the summary said "0 need
  # attention" over three passes nobody had performed.
  MXTK_OB_N_PENDING=0; MXTK_OB_N_FAULT=0; MXTK_OB_N_FAIL=0

  if [ ! -f "$OBLIGATIONS_TSV" ]; then
    # The table is the thing this check IS. Missing table is a fault in the check, and it says so
    # rather than printing a clean sheet — the exact failure mode the table exists to retire.
    printf 'Obligations: FAULT — %s not found; no pass was checked (this is the checker failing, not the project)\n' \
      "$OBLIGATIONS_TSV"
    MXTK_OB_STATUS="FAULT"; return 0
  fi

  # A-la-carte: no register and no module briefs means no pipeline. Say "does not apply" out loud
  # rather than printing nothing; silence is the failure mode this whole file exists to remove.
  if [ ! -f "$reg" ] && [ ! -d "$root/architecture/modules" ]; then
    printf 'Obligations: N/A — no PROJECT.md and no architecture/modules/; this is not a pipeline project (existing-app-assurance.md)\n'
    return 0
  fi

  local adopted; adopted="$(_ob_adopted_stage "$reg" || true)"
  local adopted_rank=0
  [ -n "$adopted" ] && adopted_rank="$(_ob_rank "$adopted")"

  # Entry mode, in the manifest's tokens, via artifact-check.sh's own reader (see the source line
  # at the top). Unknown or absent = every row owed; reader missing = every row owed, never N/A.
  local mode=""
  if command -v _art_entry_mode >/dev/null 2>&1; then
    mode="$(_art_entry_mode "$reg" 2>/dev/null || true)"
  fi

  local current; current="$(_ob_current_stage "$reg")"
  local current_rank=99
  [ -n "$current" ] && current_rank="$(_ob_rank "$current")"

  local modules; modules="$(_ob_modules "$root")"
  # The floor (see _ob_built_pages): an empty planned scope falls back to the built one.
  local floor=0 floor_fault_counted=0 build_ev="" brief_floor=0
  if [ -z "$modules" ]; then
    _ob_built_scope "$root" "$mode"
    if [ -n "$_OB_BUILT_MODS" ]; then modules="$_OB_BUILT_MODS"; floor=1
    # existing-app-change never takes the FAULT: its sources are this change's own writes, so
    # "none found" is a measured zero for the change, and page-scope.sh would not be the remedy.
    elif [ "$_OB_BUILT_MPR" = 1 ] && [ "$mode" != "existing-app-change" ]; then
      build_ev="$(_ob_build_evidence "$current_rank" || true)"
    fi
  fi
  local ob performer scope match artifact denom degradable from_stage skill
  local _ob_fh=""   # format-hint ids owed by a FAULT (#821 point 1, bin/lib/format-hints.sh)

  # Stage limit (#583): rows owed from a stage AFTER the one asked about are not evaluated —
  # they cannot change the requested stage's verdict, and each one walks every module's
  # reports. gate-check.sh exports MXTK_ROWS_UPTO (a stage token); unset = every row.
  local limit_rank=99 skipped_n=0 from_rank
  [ -n "${MXTK_ROWS_UPTO:-}" ] && limit_rank="$(_ob_rank "$MXTK_ROWS_UPTO")"

  local modes
  while IFS=$'\t' read -r ob performer scope match artifact denom degradable from_stage skill modes; do
    case "$ob" in ''|'#'*|obligation) continue ;; esac

    # _ob_rank inline: it was a command substitution (a fork) three times per row.
    case "$from_stage" in P|p) from_rank=0 ;; [0-7]) from_rank=$(( from_stage + 1 )) ;; *) from_rank=99 ;; esac
    if [ "$from_rank" -gt "$limit_rank" ]; then skipped_n=$((skipped_n+1)); continue; fi

    # Entry mode (column 10): a row the declared mode does not owe is said out loud, never PASS.
    if [ -n "$mode" ] && [ -n "$modes" ]; then
      case ",$modes," in
        *",$mode,"*) ;;
        *) printf 'Obligation %-10s N/A — not owed (entry mode %s; row modes: %s) (%s)\n' "$ob" "$mode" "$modes" "$skill"
           continue ;;
      esac
    fi

    if [ "$from_rank" -lt "$adopted_rank" ]; then
      printf 'Obligation %-10s ADOPTED — project joined at stage %s, above this pass'"'"'s stage %s (%s)\n' \
        "$ob" "$adopted" "$from_stage" "$skill"
      continue
    fi

    # Not yet due: final-look ONLY, the one row that by definition runs last. Every other row
    # keeps its verdict whatever the readout says — an early stale FAIL holds the derived
    # readout back while the build goes on, and a general rule would hide owed passes behind it
    # (review of #321).
    # demo-data is the second such row: it is proven against the running demo start, Stage 6.
    if { [ "$ob" = "final-look" ] || [ "$ob" = "demo-data" ]; } && [ "$from_rank" -gt "$current_rank" ]; then
      printf 'Obligation %-10s NOT YET DUE — owed from stage %s; the register'"'"'s Current stage is %s (%s)\n' \
        "$ob" "$from_stage" "$current" "$skill"
      continue
    fi

    # prototype-look with no assembled prototype in either layout: nothing to look at, so N/A, not
    # PENDING — a Stage 5+ project with no UI must not carry an owed pass it cannot perform.
    if [ "$ob" = "prototype-look" ] && [ ! -s "$root/design/prototype.html" ] && [ ! -s "$root/app/design/prototype.html" ]; then
      printf 'Obligation %-10s N/A — no design/prototype.html assembled (%s)\n' "$ob" "$skill"
      continue
    fi

    local units
    case "$scope" in
      module)  if [ "$match" = brief ]; then
                 # No applied-script evidence but pages were built (the floor): the built modules are owed.
                 units="$(_ob_brief_units "$root")"; brief_floor=0
                 case "$units" in *'?'*) # could not measure: PENDING out loud, never an empty scope read as PASS
                   printf 'Obligation %-10s PENDING — NOT MEASURED: %s; the scope of modules built could not be read (%s)\n' "$ob" "$(printf '%s\n' "$units" | sed -n 's/^?//p' | head -1)" "$skill"
                   MXTK_OB_N_PENDING=$((MXTK_OB_N_PENDING+1)); [ "$MXTK_OB_STATUS" = "PASS" ] && MXTK_OB_STATUS="PENDING"
                   continue ;;
               esac
                 [ -z "$units" ] && [ "$floor" = 1 ] && { units="$modules"; brief_floor=1; }
               else units="$modules"; fi ;;
      cluster|project) units="$scope" ;;
      *) printf 'Obligation %-10s FAULT — unknown scope "%s" in %s\n' "$ob" "$scope" "$OBLIGATIONS_TSV"
         MXTK_OB_STATUS="FAULT"; continue ;;
    esac

    if [ -z "$units" ]; then
      if [ "$scope" = "module" ] && [ -n "$build_ev" ]; then
        # The model has been built on (build_ev) and nothing could count its pages: "could not
        # measure" is FAULT, never "0 pages built". Counted once for all module rows, not per row.
        printf 'Obligation %-10s FAULT — no module brief or verify run, and the built pages could not be counted (no look ledger, no page statements in *.mdl, no .claude/loop/page-scope.json) though the model has been built on (%s); run bin/page-scope.sh (%s)\n' "$ob" "$build_ev" "$skill"
        if [ "$floor_fault_counted" = 0 ]; then
          MXTK_OB_STATUS="FAULT"; MXTK_OB_N_FAULT=$((MXTK_OB_N_FAULT+1)); floor_fault_counted=1
        fi
      else
        # "no module has been opened" is parsed by bin/status.sh (MOD_OPENED): keep that phrase.
        printf 'Obligation %-10s PASS — no module has been opened for work yet; nothing owed (%s)\n' "$ob" "$skill"
      fi
      continue
    fi

    # The two LOOK rows share the pixel rule: module-review.md's per-module LOOK and its "final
    # LOOK" both require PROOF-OF-LOOK lines, and the final one must also be stamped (VALID AT is
    # what makes it "final" — an unstamped whole-app report could never go stale, so it would
    # discharge the pass forever after any later change). Review of #303, 2026-10-13.
    # prototype-look (#632) is the third: the same pixel rule, and instead of VALID AT (there is no
    # model yet at Stage 3) a PROTOTYPE-SHA stamp naming the exact assembled page it looked at.
    local is_look=0 needs_stamp=0 needs_proto=0
    case "$ob" in look|final-look|prototype-look) is_look=1 ;; esac
    [ "$ob" = "final-look" ] && needs_stamp=1
    [ "$ob" = "prototype-look" ] && needs_proto=1
    local short total=0 done_n=0 waived_n=0 failed="" incomplete="" noctl="" negv pending="" faulted="" stale="" noproof="" unstamped="" noproto="" norun="" u reason stale_at proof_why candidates c newest="" hit=""
    while IFS= read -r u; do
      [ -n "$u" ] || continue
      total=$((total+1))
      if reason="$(_ob_waiver "$reg" "$ob" "$u")"; then
        waived_n=$((waived_n+1)); continue
      fi
      # For cluster/project scope the unit name is the scope word itself; nothing to match on.
      if [ "$scope" = "module" ]; then
        hit="$(_ob_find "$root" "$match" "$artifact" "$u")"
      else
        hit="$(_ob_find "$root" "$match" "$artifact" "-")"
      fi
      # Walk the candidates NEWEST FIRST and take the first that satisfies every rule.
      #
      # Not "judge the newest and stop". The three disqualifiers below (no denominator, broken
      # LOOK proof, stale) each turn one report into no-report, and if only the newest is ever
      # examined then a perfectly good earlier report — one whose denominator IS stated, whose
      # screenshots ARE on disk — is invisible behind it. Trying them in order is also what
      # makes the ordering safe: ties between same-date reports stop mattering, because a tie
      # no longer discards anyone. And an OLD report can only win here if `_ob_stale` clears
      # it, which means the model has not been built past it — in which case it is current
      # evidence whatever its filename says. Nothing is gamed by keeping old reports around.
      candidates="$hit"
      hit=""; newest=""
      while IFS= read -r c; do
        [ -n "$c" ] || continue
        [ -n "$newest" ] || newest="$c"
        if [ "$denom" = "yes" ] && ! _ob_has_denominator "$c"; then continue; fi
        if [ "$ob" = "journeys" ] && ! _ob_journeys_ran "$c"; then continue; fi
        if [ "$needs_stamp" = 1 ] && [ -z "$(_ob_valid_at_stamps "$c")" ]; then continue; fi
        if [ "$needs_proto" = 1 ] && [ -z "$(_ob_proto_stamp "$c")" ]; then continue; fi
        if [ "$needs_proto" = 1 ] && _ob_proto_stale "$root" "$c" >/dev/null; then continue; fi
        if [ "$is_look" = 1 ] && _ob_look_proof_broken "$root" "$c" >/dev/null; then continue; fi
        if _ob_stale "$root" "$c" >/dev/null; then continue; fi
        hit="$c"; break
      done <<< "$candidates"

      if [ -n "$hit" ]; then
        if negv="$(_ob_negative_verdict "$ob" "$hit")"; then
          # Present and states a negative verdict itself: not discharged (#835, #836).
          case "$negv" in
            FAIL:*)       failed="$failed $u(${negv#FAIL:})" ;;
            INCOMPLETE:*) pending="$pending $u"; incomplete="$incomplete $u(${negv#INCOMPLETE:})" ;;
          esac
        elif [ "$denom" = "yes" ] && [ "$ob" != "skeleton" ] && [ "$ob" != "design-reaches-app" ] && short="$(_ob_denom_shortfall "$hit" "$ob")"; then
          # The stated denominator is not met (#898). Owed, not FAULT: the mark is honest, the pass
          # is partial. skeleton has its own reading of its verdict line (above).
          pending="$pending $u"; incomplete="$incomplete $u($short)"
        else
          done_n=$((done_n+1))
          [ "$ob" = "journeys" ] && _ob_control_unrecorded "$hit" && noctl="$noctl $u"
        fi
      elif [ -z "$newest" ]; then
        pending="$pending $u"
      # Nothing qualified: report why the NEWEST one failed. It is the report the author most
      # recently wrote and the one they will go and fix, so naming an older file's problem
      # would send them to the wrong place.
      elif [ "$denom" = "yes" ] && ! _ob_has_denominator "$newest"; then
        faulted="$faulted $u"
      elif [ "$needs_stamp" = 1 ] && [ -z "$(_ob_valid_at_stamps "$newest")" ]; then
        unstamped="$unstamped $u"
      elif [ "$needs_proto" = 1 ] && [ -z "$(_ob_proto_stamp "$newest")" ]; then
        noproto="$noproto $u"
      elif [ "$needs_proto" = 1 ] && stale_at="$(_ob_proto_stale "$root" "$newest")"; then
        # The prototype was re-assembled after the LOOK: the user would click a page nobody looked at.
        pending="$pending $u"
        stale="$stale $u(prototype-sha ${stale_at:0:12} is not the current design/prototype.html)"
      elif [ "$is_look" = 1 ] && proof_why="$(_ob_look_proof_broken "$root" "$newest")"; then
        # A LOOK whose screenshots cannot be verified is a CSS review — treated as no report.
        noproof="$noproof $u($proof_why)"
      elif [ "$ob" = "journeys" ] && ! _ob_journeys_ran "$newest"; then
        # verify-module.sh ran but the journeys did not (#709): owed, with the reason on its own line.
        pending="$pending $u"
        norun="$norun $u"
      elif stale_at="$(_ob_stale "$root" "$newest")"; then
        # A stamped mark the model has been built past is not a mark — the pass is owed again.
        pending="$pending $u"
        stale="$stale $u(valid-at ${stale_at%%+*}, ${stale_at##*+} model commit(s) since$(_ob_stale_by "$root" "${stale_at%%+*}"))"
      else
        pending="$pending $u"
      fi
    done <<< "$units"

    local scoped=$((total - waived_n)) tail=""
    # prototype-look only: a report with no UX rubric line (design-artifacts.md Step 3d) is warned
    # about below. Warn only — never part of the verdict, and reports written before the rule stay valid.
    local norubric=""
    if [ "$needs_proto" = 1 ] && [ -n "${hit:-$newest}" ] && ! grep -q 'RUBRIC:' "${hit:-$newest}" 2>/dev/null; then
      norubric="${hit:-$newest}"
    fi
    [ "$waived_n" -gt 0 ] && tail=" ($waived_n waived)"
    local advisory=""
    if [ "$ob" = "must-haves" ] && { [ -n "$pending" ] || [ -n "$faulted" ]; } \
       && advisory="$(_ob_must_haves_advisory "$reg")"; then
      # Reported, not counted: the module list stays visible, the pending total does not move.
      printf 'Obligation %-10s ADVISORY — %d of %d discharged%s; NOT DONE:%s%s — register: Must-haves: %s (%s)\n' \
        "$ob" "$done_n" "$scoped" "$tail" "$pending" "${faulted:+; NO DENOMINATOR:$faulted}" "$advisory" "$skill"
    elif [ -n "$failed" ]; then
      printf 'Obligation %-10s FAIL — %d of %d discharged%s; THE MARK SAYS NO:%s — present and wrong, not absent (%s)\n' \
        "$ob" "$done_n" "$scoped" "$tail" "$failed" "$skill"
      MXTK_OB_STATUS="FAIL"; MXTK_OB_N_FAIL=$((MXTK_OB_N_FAIL+1))
      # Other units still owed must not vanish behind the FAIL.
      if [ -n "$pending" ]; then
        printf 'Obligation %-10s   ALSO NOT DONE:%s\n' "$ob" "$pending"
        MXTK_OB_N_PENDING=$((MXTK_OB_N_PENDING+1))
      fi
    elif [ -n "$faulted" ] || [ -n "$noproof" ] || [ -n "$unstamped" ] || [ -n "$noproto" ]; then
      local why_bits=""
      [ -n "$faulted" ] && why_bits="NO DENOMINATOR:$faulted — a pass that cannot say what it covered has not covered it"
      [ -n "$unstamped" ] && why_bits="${why_bits:+$why_bits; }NO VALID AT:$unstamped — an unstamped final LOOK can never go stale, so it is treated as no report (stamp it with the commit it was true at)"
      [ -n "$noproto" ] && why_bits="${why_bits:+$why_bits; }NO PROTOTYPE-SHA:$noproto — a prototype LOOK must name the assembled page it looked at (copy the sha256 assemble-prototype.js prints)"
      [ -n "$noproof" ] && why_bits="${why_bits:+$why_bits; }NO PROOF-OF-LOOK — a visual verdict with no verifiable screenshot is a CSS review, treated as no report"
      printf 'Obligation %-10s FAULT — %d of %d discharged%s; %s (%s)\n' \
        "$ob" "$done_n" "$scoped" "$tail" "$why_bits" "$skill"
      MXTK_OB_STATUS="FAULT"; MXTK_OB_N_FAULT=$((MXTK_OB_N_FAULT+1))
      # The whole accepted report shape, once per run (#821 point 1, bin/lib/format-hints.sh): a
      # prototype LOOK took five gate runs to learn one requirement at a time.
      # Printed after the obligation lines (below), not between a row and its detail lines.
      case "$ob" in
        prototype-look) _ob_fh="$_ob_fh prototype-look" ;;
        look|final-look) _ob_fh="$_ob_fh look-report" ;;
      esac
    elif [ -n "$pending" ]; then
      printf 'Obligation %-10s PENDING — %d of %d discharged%s; NOT DONE:%s — owner: %s-agent, governed by %s\n' \
        "$ob" "$done_n" "$scoped" "$tail" "$pending" "$performer" "$skill"
      MXTK_OB_N_PENDING=$((MXTK_OB_N_PENDING+1))
      [ "$MXTK_OB_STATUS" = "PASS" ] && MXTK_OB_STATUS="PENDING"
    else
      printf 'Obligation %-10s PASS — %d of %d discharged%s (%s)\n' "$ob" "$done_n" "$scoped" "$tail" "$skill"
    fi
    # The floor's denominator, under whichever verdict won: what the scope was taken from.
    if [ "$floor" = 1 ] && [ "$scope" = "module" ] && { [ "$match" != brief ] || [ "$brief_floor" = 1 ]; }; then
      printf 'Obligation %-10s   OWED BY WHAT WAS BUILT: %s, %d of %d module(s) discharged — no module brief or verify run exists, so the scope is the modules that hold pages (source: %s)\n' \
        "$ob" "$_OB_BUILT_SUMMARY" "$done_n" "$scoped" "$_OB_BUILT_SRC"
    fi
    # Printed under whichever verdict won: a stale unit is counted in NOT DONE above, and this
    # line says WHY it is owed again rather than letting it read as never-reviewed.
    if [ -n "$stale" ] && [ "$needs_proto" = 1 ]; then
      printf 'Obligation %-10s   STALE:%s — the prototype was re-assembled after the LOOK; look again (design-artifacts.md Step 3d)\n' \
        "$ob" "$stale"
    elif [ -n "$stale" ]; then
      printf 'Obligation %-10s   STALE:%s — the model was built past the report; re-run the pass (module-review.md stage 5, VALID AT)\n' \
        "$ob" "$stale"
    fi
    if [ -n "$incomplete" ]; then
      local inc_why="its own stated denominator is not met (N of M, N not equal M, and no NOT DONE line per missing item); finish the pass or list each missing item as NOT DONE: <reason>"
      [ "$ob" = "skeleton" ] && inc_why="the proof states fewer rows proven than rows owed; a skeleton with a NOT RUN row is not proven"
      [ "$ob" = "must-haves" ] && inc_why="its own stated denominator is not met (N of M, N not equal M; N already counts NOT DONE rows); finish every row"
      printf 'Obligation %-10s   INCOMPLETE:%s — %s (%s)\n' "$ob" "$incomplete" "$inc_why" "$skill"
    fi
    [ -n "$noctl" ] && printf 'Obligation %-10s   NO CONTROL VERDICT RECORDED:%s — summary.tsv has no positive-control PASS/FINDING row (--quick, or the control rung did not run); the journeys ran, but nothing shows they can fail\n' \
      "$ob" "$noctl"
    [ -n "$norun" ] && printf 'Obligation %-10s   NOT RUN:%s — summary.tsv has no journeys PASS/FINDING row (runtime down, skipped, or the runner faulted); run bin/verify-module.sh with the app up\n' \
      "$ob" "$norun"
    [ -n "$norubric" ] && printf 'Obligation %-10s   WARN: %s has no "RUBRIC: N of M screens pass" line — score each screen against its brief (design-artifacts.md Step 3d); warn only\n' \
      "$ob" "${norubric##*/}"
    [ -n "$noproof" ] && printf 'Obligation %-10s   NO PROOF-OF-LOOK:%s — the pixel rule, made mechanical (module-review.md stage 5, PROOF-OF-LOOK)\n' \
      "$ob" "$noproof"
  done < "$OBLIGATIONS_TSV"
  if [ -n "$_ob_fh" ] && type mxtk_format_hint_once >/dev/null 2>&1; then
    local _h; for _h in $_ob_fh; do mxtk_format_hint_once "$_h"; done
  fi

  if [ "$skipped_n" -gt 0 ]; then
    printf 'Obligations: %s row(s) owed from stages after %s not evaluated — a stage query reads its own stage and earlier; run without a stage for every row\n' \
      "$skipped_n" "$MXTK_ROWS_UPTO"
  fi
  return 0
}

# ── the reverse check ───────────────────────────────────────────────────────
# Every skill routed per-module that no obligation names is either a pass nobody will notice
# skipping, or a deliberate non-pass that belongs in MXTK_OBLIGATIONS_NOROUTE. WARNING ONLY, for
# the reason install-manifest.sh's own reverse check documents: a check that can brick the run
# gets disabled, and a disabled check is worse than a noisy one.
mxtk_obligations_reverse_check() {
  local tsv="${1:-${SKILL_ROUTING_TSV:-$_OB_LIB_DIR/skill-routing.tsv}}"
  # A check that cannot find its input must SAY so. Caught 2026-08-21 by running this file from
  # a copy in /tmp: the routing table resolved to a path that did not exist, the function
  # returned 0, and a deliberately-unlisted skill produced no warning at all. That is the
  # absence-renders-green bug this whole file exists to retire, sitting inside the retirement.
  if [ ! -f "$tsv" ]; then
    printf '⚠ Obligations reverse check: FAULT — routing table not found at %s; no skill was checked\n' "$tsv" >&2
    return 0
  fi
  [ -f "$OBLIGATIONS_TSV" ] || {
    printf '⚠ Obligations reverse check: FAULT — %s not found; no skill was checked\n' "$OBLIGATIONS_TSV" >&2
    return 0; }
  local named unnamed="" name path when agents stages tier group noroute
  named="$(awk -F'\t' '!/^#/ && NF>=9 && $1!="obligation"{print $9}' "$OBLIGATIONS_TSV")"
  # Both lists once, tested with case below — two grep processes per routing row before (#583).
  noroute="$(awk '{print $1}' <<<"$MXTK_OBLIGATIONS_NOROUTE")"
  named=$'\n'"$named"$'\n'; noroute=$'\n'"$noroute"$'\n'
  while IFS=$'\t' read -r name path when agents stages tier group; do
    case "$name" in ''|'#'*) continue ;; esac
    # Per-module passes live in the `verify` group. Filtering on stage 5/6 alone caught 46
    # skills — an MDL cookbook and a datagrid note among them — and a warning listing 46
    # names is one nobody reads, which is the same as no check at all.
    [ "$group" = "verify" ] || continue
    case "$named" in *$'\n'"$path"$'\n'*) continue ;; esac
    case "$noroute" in *$'\n'"$name"$'\n'*) continue ;; esac
    unnamed="$unnamed $name"
  done < "$tsv"
  if [ -n "$unnamed" ]; then
    printf '⚠ Obligations reverse check: routed per-module but owed by nothing:%s\n' "$unnamed" >&2
    printf '  Either give it an obligation row in %s, or list it in MXTK_OBLIGATIONS_NOROUTE with a reason.\n' \
      "$OBLIGATIONS_TSV" >&2
  fi
  return 0
}

# Direct invocation: run both checks against a project dir.
if [ "${BASH_SOURCE[0]:-$0}" = "${0}" ]; then
  mxtk_obligations_report "${1:-$(pwd)}"
  mxtk_obligations_reverse_check
fi
