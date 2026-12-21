#!/usr/bin/env bash
# mxcli-reports.sh — run mxcli's own `report <kind>` pages at the three moments the toolkit owns,
# keep the JSON in a fixed folder, say in one line what they found, and (pre-release only) say
# what blocks the release. Skill: skills/mxcli-reports.md (WHEN, what to do with the result).
#
#   bin/mxcli-reports.sh stage4                       end of Stage 4: architecture, traceability, dependencies
#   bin/mxcli-reports.sh module <Module>              module close: quality, architecture, security, tests, traceability
#   bin/mxcli-reports.sh prerelease --against <git-rev|.mpr> [--milestone M] [--offline]
#                                                     Stage 6-7: every kind in one `report all` run, then the verdicts
#   bin/mxcli-reports.sh check [--dir D] [--project P]   re-read the stored prerelease JSON: print the verdicts,
#                                                     exit 1 only on a BLOCK (gate-check.sh Stage 6 calls this)
#
# Output: docs/reports/stage4/<date>/, docs/reports/<Module>/<date>/, docs/reports/prerelease/<date>/
#   <kind>.json per report, run.tsv (kind, rc, seconds), summary.md (first line is machine-read:
#   `<!-- mxtk-reports: moment=… ran=R of N -->`, the denominator). Re-running on the same day replaces the folder.
#   Sign-offs live in docs/reports/prerelease/<kind>-annotations.yaml (mxcli reads them; they survive new dates).
#
# WHAT BLOCKS (prerelease `check` only — never stage4, never a module, so readiness's "security is off /
# demo users" on a test build is never a block before release):
#   readiness   verdict "not ready" (an open blocking item); a sign-off in the annotations file clears an item.
#               "not assessed in full" is a NOTE naming the reports that did not run, never a pass.
#   release     a change that DESTROYS production data and is not signed off in readiness's accepted list.
#   dependencies  a high/critical vulnerability on a library whose own `checked` is true. The summary
#               `vulnChecked` is NOT read (it said true while the advisory lookup was refused); a library with
#               checked:false is a NOTE naming the fix (allow api.osv.dev), not a pass.
#   configuration / quality / architecture / security / tests / traceability: reported, never block here
#               (readiness already rolls the blocking parts up).
# An mxcli without `report <kind>` is a NOTE with the upgrade, never a FAIL. The quality score is not a ship signal.
#
# Cost (mxcli v0.35.0, 3-module scaffold): quality ~9 s warm / 47 s cold (mx check), the rest 0.1-5 s, `report all` ~45 s.
# Catalog mode: quality/architecture/tests/traceability read a full catalog, security a source one, so security
# runs LAST in a module run (one refresh, not two). Module close reuses the score metrics-ledger.sh already took
# (--quality-from) instead of running quality twice.
#
# Exit: 0 ran / no block · 1 prerelease BLOCK (check) · 2 usage / no model.
# Golden input: tests/wave2/fixtures/mxcli-reports-0.35.0/ — verbatim `report … --format json` captures.
set -uo pipefail
_d="${BASH_SOURCE[0]%/*}"; [ "$_d" != "${BASH_SOURCE[0]}" ] || _d=.
# --project must be known before _common.sh resolves the root.
_args=("$@"); _i=0
while [ $_i -lt ${#_args[@]} ]; do [ "${_args[$_i]}" = "--project" ] && export PROJECT_ROOT="${_args[$((_i+1))]:-}"; _i=$((_i+1)); done
. "$_d/_common.sh"
require_py
cd "${PROJECT_ROOT:-.}" 2>/dev/null || { echo "mxcli-reports: no project root" >&2; exit 2; }

moment="${1:-}"; [ $# -gt 0 ] && shift
mod=""; against=""; milestone=""; offline=0; qfrom=""; dir=""
if [ "$moment" = module ]; then mod="${1:-}"; [ -n "$mod" ] && shift; fi
while [ $# -gt 0 ]; do
  case "$1" in
    --against) against="${2:-}"; shift ;;
    --milestone) milestone="${2:-}"; shift ;;
    --offline) offline=1 ;;
    --quality-from) qfrom="${2:-}"; shift ;;
    --dir) dir="${2:-}"; shift ;;
    --project) shift ;;
    *) echo "mxcli-reports: unknown argument $1" >&2; exit 2 ;;
  esac
  shift
done
case "$moment" in
  stage4|prerelease|check) ;;
  module) [ -n "$mod" ] || { sed -n '2,9p' "$0" >&2; exit 2; } ;;
  *) sed -n '2,9p' "$0" >&2; exit 2 ;;
esac

# ---- the reader: summary lines and verdicts, from stored JSON only ---------------------------------
# $1 = mode (headline|verdict) $2 = folder. Prints `KIND|text` lines; verdict mode prints
# `BLOCK|…`, `NOTE|…`, `PENDING|…`, `OK|…`.
read_reports() {
  "$PY" - "$1" "$(native_path "$2")" <<'PYEOF'
import json, os, sys
mode, d = sys.argv[1], sys.argv[2]
def load(k):
    try:
        x = json.load(open(os.path.join(d, k + ".json")))
        return x if isinstance(x, dict) else None
    except (OSError, ValueError):
        return None
def data(x): return (x or {}).get("data") or {}
def n(x): return len(x) if isinstance(x, list) else 0
out = []
def say(tag, text): out.append("%s|%s" % (tag, text))

if mode == "headline":
    q = load("quality")
    if q:
        c = q.get("consistency") or {}
        b = q.get("builds")
        say("quality", "score %s, builds=%s%s (not a ship signal)" % (q.get("overallScore"), "unknown" if b is None else str(bool(b)).lower(),
            (", mx check %s error(s) %s warning(s)" % (c.get("errors"), c.get("warnings"))) if c.get("ran") else ", mx check not run"))
    a = data(load("architecture"))
    if load("architecture"):
        say("architecture", "%d domain cycle(s), %d unused document(s), %d god node(s)" % (n(a.get("cycles")), n(a.get("unused")), n(a.get("godNodes"))))
    s = data(load("security"))
    if load("security"):
        f = s.get("findings") or []
        hi = sum(1 for x in f if str(x.get("severity", "")).lower() in ("high", "critical"))
        say("security", "%d finding(s), %d high" % (len(f), hi))
    t = data(load("tests"))
    if load("tests"):
        tot = t.get("totals") or {}
        say("tests", "%s of %s microflows reached by no test or journey" % (tot.get("neither", 0), tot.get("total", 0)))
    tr = load("traceability")
    if tr:
        st = {}
        for m in data(tr).get("milestones") or []:
            for r in m.get("requirements") or []:
                st[r.get("status", "?")] = st.get(r.get("status", "?"), 0) + 1
        say("traceability", ", ".join("%d %s" % (v, k) for k, v in sorted(st.items())) or "no requirements")
    dp = data(load("dependencies"))
    if load("dependencies"):
        mods = dp.get("modules") or []
        behind = sum(1 for m in mods if m.get("latest") and m.get("latest") != m.get("installed"))
        say("dependencies", "%d of %d Marketplace module(s) behind, %d librar%s" % (behind, len(mods), n(dp.get("libraries")), "y" if n(dp.get("libraries")) == 1 else "ies"))
    cf = data(load("configuration"))
    if load("configuration"):
        say("configuration", "%d constant(s) need a value or a change" % n(cf.get("constants")))
    r = data(load("release"))
    if load("release"):
        say("release", "%d change(s), %d destroy data" % (n(r.get("changes")), sum(1 for c in r.get("changes") or [] if c.get("effect") == "destroys")))
    rd = data(load("readiness"))
    if load("readiness"):
        say("readiness", "%s (%d blocking, %d risk(s))" % (rd.get("verdict"), n(rd.get("blocking")), n(rd.get("risks"))))
else:
    rd_all = load("readiness"); rd = data(rd_all)
    if not rd_all:
        say("PENDING", "no readiness.json in %s: run `bin/mxcli-reports.sh prerelease --against <deployed>`" % d)
    else:
        v = rd.get("verdict")
        if v == "not ready":
            for b in (rd.get("blocking") or [])[:6]:
                say("BLOCK", "readiness: %s (%s report; sign off with readiness:%s in docs/reports/prerelease/readiness-annotations.yaml, or fix it)" % (b.get("text"), b.get("source"), b.get("key")))
        elif v == "not assessed in full":
            miss = [s.get("kind") for s in rd.get("sources") or [] if s.get("decides") and not s.get("assessed")]
            say("NOTE", "readiness: not assessed in full; did not run: %s. Not a pass: run them (skills/mxcli-reports.md)" % ", ".join(miss))
        elif v:
            say("OK", "readiness: %s" % v)
        else:
            say("PENDING", "readiness.json has no verdict")
    accepted = {a.get("key") for a in rd.get("accepted") or []}
    rel = load("release")
    if not rel:
        say("PENDING", "no release.json: `report release` needs --against <deployed git revision or .mpr>; tag what is deployed first")
    else:
        for c in data(rel).get("changes") or []:
            if c.get("effect") == "destroys":
                key = "release:%s:%s" % (c.get("kind"), c.get("name"))
                if key not in accepted:
                    say("BLOCK", "release: destroys %s %s (%s); sign off readiness:%s or keep the entity's GUID" % (c.get("kind"), c.get("name"), c.get("what"), key))
    dep = load("dependencies")
    if not dep:
        say("PENDING", "no dependencies.json")
    else:
        unchecked = 0; hits = []
        for lib in data(dep).get("libraries") or []:
            if lib.get("checked") is not True:
                unchecked += 1; continue
            for vv in lib.get("vulns") or []:
                if str(vv.get("severity", "")).lower() in ("high", "critical"):
                    hits.append("%s %s: %s (%s)" % (lib.get("name"), lib.get("version"), vv.get("id", "?"), vv.get("severity")))
        for h in hits: say("BLOCK", "dependencies: " + h + "; upgrade the jar, or sign off the advisory in dependencies-annotations.yaml")
        if unchecked: say("NOTE", "dependencies: %d librar%s not checked for vulnerabilities (advisory database unreachable or no pom.properties); allow api.osv.dev or run without --offline. Not a pass" % (unchecked, "y" if unchecked == 1 else "ies"))
        if not unchecked and not hits: say("OK", "dependencies: %d librar%s checked, no high or critical vulnerability" % (n(data(dep).get("libraries")), "y" if n(data(dep).get("libraries")) == 1 else "ies"))
    if load("configuration"):
        cs = data(load("configuration")).get("constants") or []
        if cs: say("NOTE", "configuration: %d constant(s) the administrator must set or change (report only; see configuration.json)" % len(cs))
print("\n".join(out))
PYEOF
}

# ---- check: verdicts only --------------------------------------------------------------------------
latest_dir() { ls -d "$1"/*/ 2>/dev/null | sort | tail -1 | sed 's:/$::'; }
if [ "$moment" = check ]; then
  dir="${dir:-$(latest_dir docs/reports/prerelease)}"
  if [ -z "$dir" ] || [ ! -d "$dir" ]; then
    echo "PENDING|no pre-release reports yet: bin/mxcli-reports.sh prerelease --against <deployed git revision or .mpr> [--milestone M]"; exit 0
  fi
  res="$(read_reports verdict "$dir")"; printf '%s\n' "$res"
  case "$res" in "BLOCK|"*|*"
BLOCK|"*) exit 1 ;; esac
  exit 0
fi

# ---- run -------------------------------------------------------------------------------------------
MPR=$(find_mpr 2>/dev/null) || MPR=""
[ -n "$MPR" ] || { echo "mxcli-reports: no .mpr under $PWD" >&2; exit 2; }
MX=$(find_project_mxcli 2>/dev/null || command -v mxcli) || MX=""
if [ -z "$MX" ]; then echo "mxcli-reports NOTE: no mxcli (project root or PATH); nothing run. Install or sync it (mxcli-reports is advisory)"; exit 0; fi
# Output into a variable first: `grep -q` closes the pipe early and pipefail then fails a healthy mxcli.
_rh=$("$MX" report --help 2>&1 < /dev/null)
case "$_rh" in *'mxcli report'*) ;; *)
  echo "mxcli-reports NOTE: $("$MX" version 2>/dev/null | head -1) has no \`report\` command; nothing run. Upgrade mxcli (mxcli update) to get the reports"; exit 0 ;;
esac
supports() { [ "$1" = quality ] && return 0; local h; h=$("$MX" report "$1" --help 2>&1 < /dev/null); case "$h" in *"mxcli report $1"*) return 0 ;; esac; return 1; }

case "$moment" in
  stage4) tag=stage4; kinds="architecture traceability dependencies" ;;
  module) tag="$mod"; kinds="quality architecture tests traceability security" ;;
  prerelease)
    tag=prerelease; kinds="all"
    [ -n "$against" ] || { echo "mxcli-reports: prerelease needs --against <the deployed git revision or .mpr>: release is a blocking report and compares with what is deployed" >&2; exit 2; }
    # a folder is neither: `report release` would find no deployed model and the release verdict would sit PENDING for good
    [ -d "$against" ] && { echo "mxcli-reports: --against takes the deployed .mpr or a git revision, not a folder ($against)" >&2; exit 2; } ;;
esac
final="docs/reports/$tag/$(date +%F)"
# Build into a hidden folder (the `*/` globs that read reports skip it) and replace today's folder
# only when something ran: a failing re-run must not wipe the evidence an earlier run left.
out="docs/reports/$tag/.partial-$$"
rm -rf "$out"; mkdir -p "$out"; : > "$out/run.tsv"
t_all=$(date +%s); ran=0; want=0
step() { # step <kind> <args…>: runs `report <kind>`; json goes to $out/<kind>.json
  local k="$1"; shift; want=$((want+1)); local t0 rc
  if ! supports "$k"; then echo "NOTE: this mxcli has no \`report $k\`; skipped (upgrade mxcli)" >> "$out/notes.txt"; printf '%s\t%s\t%s\n' "$k" skipped 0 >> "$out/run.tsv"; return; fi
  t0=$(date +%s)
  if [ "$k" = quality ]; then "$MX" report -p "$MPR" --format json -o "$out/quality.json" "$@" >/dev/null 2>"$out/quality.err" < /dev/null; rc=$?
  else "$MX" report "$k" -p "$MPR" --format json -o "$out/$k.json" "$@" >/dev/null 2>"$out/$k.err" < /dev/null; rc=$?; fi
  printf '%s\t%s\t%s\n' "$k" "$rc" "$(( $(date +%s) - t0 ))" >> "$out/run.tsv"
  if [ "$rc" = 0 ]; then ran=$((ran+1))
  elif grep -q 'no requirements' "$out/$k.err" 2>/dev/null; then :   # the traceability note below says it, with the fix
  else
    echo "NOTE: report $k exited $rc: $(grep -v -i 'warning\|^$' "$out/$k.err" | head -2 | cut -c1-200 | tr '\n' ' ')" >> "$out/notes.txt"
  fi
}
if [ "$moment" = prerelease ]; then
  # the kinds `report all --skip map` writes (the v0.35.0 capture in tests/wave2/fixtures/mxcli-reports-0.35.0/prerelease/): `ran` counts these, not the one `all` call
  pre_kinds="architecture configuration dependencies quality readiness release security tests traceability"
  want=$(set -- $pre_kinds; echo $#); t0=$(date +%s)
  if ! supports all; then echo "NOTE: this mxcli has no \`report all\`" >> "$out/notes.txt"
  else
    mkdir -p docs/reports/prerelease
    # annotations (person sign-offs) live one level up so they survive the next date's folder
    set -- all -p "$MPR" -o "$out" --against "$against" --skip map --annotations-dir docs/reports/prerelease
    [ -n "$milestone" ] && set -- "$@" --milestone "$milestone"
    [ "$offline" = 1 ] && set -- "$@" --offline
    "$MX" report "$@" >/dev/null 2>"$out/all.err" < /dev/null; rc=$?
    printf '%s\t%s\t%s\n' all "$rc" "$(( $(date +%s) - t0 ))" >> "$out/run.tsv"
    if [ "$rc" = 0 ]; then
      miss=""; for k in $pre_kinds; do if [ -s "$out/$k.json" ]; then ran=$((ran+1)); else miss="$miss $k"; fi; done
      [ -n "$miss" ] && echo "NOTE: report all wrote no JSON for:$miss" >> "$out/notes.txt"
    else echo "NOTE: report all exited $rc: $(grep -v -i 'warning\|^$' "$out/all.err" | tail -2 | tr '\n' ' ')" >> "$out/notes.txt"; fi
  fi
else
  for k in $kinds; do
    case "$k" in
      quality)
        if [ -n "$qfrom" ] && [ -s "$qfrom" ]; then cp "$qfrom" "$out/quality.json"; want=$((want+1)); ran=$((ran+1)); printf '%s\t%s\t%s\n' quality reused 0 >> "$out/run.tsv"
        else step quality; fi ;;
      dependencies) step dependencies ${offline:+$([ "$offline" = 1 ] && echo --offline)} ;;
      *) step "$k" ;;
    esac
  done
  # traceability refuses without a brain plan: that is a missing input, said with its fix, not a fault
  if [ -s "$out/traceability.err" ] && [ ! -s "$out/traceability.json" ] && grep -q 'no requirements' "$out/traceability.err"; then
    echo "NOTE: traceability has no requirements to read: convert the BRDs, then a person promotes them: mxcli brain init; <toolkit>/bin/brd-to-brain.sh <project> > docs/brain-import.json; mxcli brain capture --from-json docs/brain-import.json -p $MPR; mxcli brain promote <ids>" >> "$out/notes.txt"
  fi
fi

if [ "$ran" -gt 0 ] || [ ! -d "$final" ]; then rm -rf "$final"; mv "$out" "$final"
else echo "mxcli-reports NOTE: nothing ran; kept the earlier $final (this attempt's notes follow)" >&2
  [ -s "$out/notes.txt" ] && sed 's/^/  /' "$out/notes.txt" >&2; rm -rf "$out"; exit 0; fi
out="$final"
heads="$(read_reports headline "$out")"
{
  echo "<!-- mxtk-reports: moment=$moment tag=$tag ran=$ran of $want -->"
  echo "# mxcli reports: $moment${mod:+ $mod} ($(date +%F), $(( $(date +%s) - t_all )) s)"
  if [ "$moment" = prerelease ]; then echo; echo "report all: $ran of $want kinds wrote JSON. Report only; read them with skills/mxcli-reports.md."
  else echo; echo "$ran of $want report run(s) wrote JSON. Report only; read them with skills/mxcli-reports.md."; fi
  echo; echo "| Report | Found |"; echo "|---|---|"
  printf '%s\n' "$heads" | awk -F'|' 'NF>1{printf "| %s | %s |\n",$1,$2}'
  [ -s "$out/notes.txt" ] && { echo; sed 's/^/- /' "$out/notes.txt"; }
  echo; echo "| Kind | rc | seconds |"; echo "|---|---|---|"; awk -F'\t' '{printf "| %s | %s | %s |\n",$1,$2,$3}' "$out/run.tsv"
  if [ "$moment" = prerelease ]; then echo; echo "## Verdicts"; echo; read_reports verdict "$out" | sed 's/^/- /'; fi
} > "$out/summary.md"
oneline=$(printf '%s\n' "$heads" | awk -F'|' 'NF>1{printf "%s%s: %s", (n++?"; ":""),$1,$2}')
unit=ran; [ "$moment" = prerelease ] && unit="kinds wrote JSON (report all)"
echo "mxcli-reports $moment${mod:+ $mod}: $ran of $want $unit in $(( $(date +%s) - t_all )) s -> $out/ | ${oneline:-nothing to read}"
[ -s "$out/notes.txt" ] && sed 's/^/  /' "$out/notes.txt"
if [ "$moment" = prerelease ]; then v=$(read_reports verdict "$out"); printf '%s\n' "$v" | sed 's/^/  /'; case "$v" in "BLOCK|"*|*"
BLOCK|"*) exit 1 ;; esac; fi
exit 0
