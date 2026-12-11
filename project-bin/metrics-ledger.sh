#!/usr/bin/env bash
# metrics-ledger.sh — one row per exec (outcome, speed, lint total) plus one per module close (quality score).
#
# WHY. The toolkit measured its own OUTPUT (lint findings per rule, gate verdicts) but never
# its OUTCOME: is the app getting better, and is the build getting faster, as the rules and
# skills change. BUILD-LOG.md has the verdict per exec but as prose in a markdown table;
# lint-ledger.tsv has findings per rule but no score and no timing; `mxcli report` scores the
# model 0-100 but nobody stored the number, so no project can say what its score was a month
# ago. This file joins the three on the only event every build goes through — an exec — so
# "did the score move, did gate failures fall, did execs get faster" is a `metrics-trend.sh`
# call, per project and (via bin/harvest-learnings.sh) across projects.
#
# PRODUCES .claude/loop/metrics-ledger.tsv (append-only). Read with project-bin/metrics-trend.sh.
# PRODUCERS: project-bin/exec.sh calls `exec` from log_build on EVERY outcome, so a row exists
# for blocked and failed execs too — a ledger of only the good runs would show a rising score and
# hide the ten restores it cost. project-bin/module-close.sh (mandatory: bin/row-groups.sh holds
# the next module's scripts until its report exists) calls `record --module <M>` once per module:
# that row carries the score. Since 2026-11-05 exec.sh no longer scores each exec (≈5-7 s each,
# 211 s over ~40 execs on a Windows laptop); `Score: every exec` in PROJECT.md or
# MXTK_SCORE=exec brings back the per-exec score (exec.sh then calls `score` after a clean gate).
#
#   ts  script  gate  result  elapsed_s  mxbuild_errors  lint_rc  lint_total  restored
#   score  security  quality  architecture  performance  naming  design  other  violations  model_commit
#   platform  step_s  builds  mx_errors  mx_warnings
#
# `builds` / `mx_errors` / `mx_warnings` (appended at the END, same rule as platform/step_s): from the same
# `mxcli report --format json` the score comes from (`builds` true|false, mx check error/warning counts), empty
# when the report predates mxcli 0.35 or mx check did not run. A 19- or 21-column ledger gets the header rewrite once.
#
# `platform` and `step_s` (#841, appended at the END so a reader of the first 19 columns is unchanged):
# platform is one of macos | linux | windows-gitbash | cygwin | wsl — never a hostname, user or path — and
# step_s is the per-step seconds of that exec as one field, `lint=1;check=3;exec=14;gate=2` (exec.sh
# passes it in MXTK_STEP_KV; `theme=N` is the SCSS compile, split out of the baseline/gate). Both
# are empty on module-close / score-only rows (platform is still set; step_s is not). A ledger that
# predates them keeps its 19-column header until the first new-format row is appended; that append
# rewrites ONLY the header line (the two names added, via a per-pid temp file and an atomic replace, under
# a lock directory every append takes; a CRLF header stays CRLF and the file keeps its mode), so the old
# rows stay short and the new rows are as long as the header. Readers key on the header names.
#
# `result` is a short class, not the BUILD-LOG wording: applied · applied-lint-rose · applied-lint-blind ·
# applied-dirty · applied-unverified · partial · gate-failed · gate-not-run · rolled-back ·
# blocked · refused · patch-failed · other — and two rows that are NOT execs: module-close (written
# by `record --module`) and score-only (`record` with no module, on demand). Readers count execs
# without those two and read the score from every row that has one. Score columns are empty when
# no score was taken for the row: every exec row by default, and a failed or blocked write always.
# `lint_total` is read from .claude/loop/lint-last.json, which lint-gate.sh rewrites every run,
# only when the caller says lint ran (--lint-rc 0|1|3); otherwise empty, never 0.
#
# Usage:
#   bin/metrics-ledger.sh score            runs ./mxcli report --format json (≈7 s on an 876-flow
#                                          model, 2026-10-12; it refreshes the catalog) and writes
#                                          .claude/loop/report-last.json. Exit 0 wrote · 3 no mxcli
#                                          or report failed (the exec row then has empty scores).
#   bin/metrics-ledger.sh record [--module M]
#                                          `score`, then appends a non-exec row that carries it:
#                                          result module-close (script "module-close: M", what
#                                          module-close.sh writes) or, with no module, score-only
#                                          — the on-demand project score. Prints the score line
#                                          last. Exit as `score` (the row lands either way).
#   bin/metrics-ledger.sh exec --script NAME --gate STATE --result 'BUILD-LOG status' \
#        --elapsed SECONDS [--mxbuild-errors N] [--lint-rc N] [--restored 0|1] [--scored 0|1]
#                                          appends the row. Exit 0 · 2 bad invocation.
#   Score: every exec (PROJECT.md) or MXTK_SCORE=exec
#                                          exec.sh also scores after each clean gate (the pre-
#                                          2026-11-05 default). MXTK_SCORE=module forces the default.
#   MXTK_NO_SCORE=1                        exec.sh never scores, even with the opt-in (slow machine,
#                                          CI); rows still land. module-close.sh still scores.
#
# Golden input: tests/wave2/fixtures/mxcli-report-0.26.0.json is a redacted verbatim capture
# of `mxcli report --format json` (0.26.0): 7 categories, "Other" included, scores are
# integers, overallScore a float, JSON starts at byte 0 (banner goes to stderr, unlike lint's
# text mode). Keep bash-3.2 compatible.

set -uo pipefail
_mld="${BASH_SOURCE[0]%/*}"; [ "$_mld" != "${BASH_SOURCE[0]}" ] || _mld=.   # dirname without a process
ROOT="$(cd "$_mld/.." && pwd)"
PROJECT_ROOT="$ROOT"
LOOP="$ROOT/.claude/loop"
LEDGER="$LOOP/metrics-ledger.tsv"
REPORT_LAST="$LOOP/report-last.json"
LINT_LAST="$LOOP/lint-last.json"

if [ -f "$_mld/_common.sh" ]; then
  . "$_mld/_common.sh"
fi
if ! type require_py >/dev/null 2>&1; then
  require_py() {
    _c=""
    for _c in python3 python py; do  # portability-ok: this IS the interpreter probe
      case "$(command -v "$_c" 2>/dev/null)" in *[Ww]indows[Aa]pps*) continue ;; esac
      if "$_c" -c 'import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1; then
        PY="$_c"; export PY; return 0
      fi
    done
    echo "metrics-ledger: Python 3 is required and was not found (tried python3, python, py)." >&2  # portability-ok: names in a diagnostic
    exit 2
  }
fi
if ! type find_mpr >/dev/null 2>&1; then
  find_mpr() { ls "$PROJECT_ROOT"/*.mpr "$PROJECT_ROOT"/app/*.mpr "$PROJECT_ROOT"/apps/*/*.mpr 2>/dev/null | head -1; }
fi
if ! type find_project_mxcli >/dev/null 2>&1; then
  find_project_mxcli() { [ -x "$PROJECT_ROOT/mxcli" ] && echo "$PROJECT_ROOT/mxcli"; }
fi
require_py
# Machine-neutral platform label (#841). mxtk_platform (_common.sh) says macos | windows | linux;
# "windows" is Git Bash here (Node-side rules say so), and a Linux that is WSL is told apart because
# its disk and process-start costs are the slow ones users report. An older, unsynced _common.sh
# has no mxtk_platform: fall back to $OSTYPE. No process is started on the common paths.
ledger_platform() {
  local _p=""
  # $OSTYPE answers linux without mxtk_platform's `uname -s` fallback: one process start per exec saved
  # (tests/wave2/test-exec-process-budget.sh counted it).
  if [ -n "${MXTK_PLATFORM:-}" ]; then _p="$MXTK_PLATFORM"   # the override _common.sh native_path also honours
  elif [[ "${OSTYPE:-}" == linux* ]]; then _p=linux
  elif type mxtk_platform >/dev/null 2>&1; then _p="$(mxtk_platform)"
  else case "${OSTYPE:-}" in darwin*) _p=macos ;; msys*|cygwin*|win*) _p=windows ;; *) _p=linux ;; esac; fi
  case "$_p" in
    windows) case "${OSTYPE:-}" in cygwin*) echo cygwin ;; *) echo windows-gitbash ;; esac ;;
    linux) if [ -n "${WSL_DISTRO_NAME:-}${WSL_INTEROP:-}" ] || [ -e /proc/sys/fs/binfmt_misc/WSLInterop ]; then echo wsl; else echo linux; fi ;;
    *) echo "$_p" ;;
  esac
}
PLATFORM="$(ledger_platform)"

MODE="${1:-}"; shift 2>/dev/null || true
case "$MODE" in
  -h|--help|"") sed -n '2,60p' "$0"; [ "$MODE" = "" ] && exit 2; exit 0 ;;
  score|exec|record) ;;
  *) echo "metrics-ledger: unknown mode '$MODE' (score|exec|record)" >&2; exit 2 ;;
esac

if [ "$MODE" = "score" ]; then
  MXCLI="${MXCLI_BIN:-$(find_project_mxcli 2>/dev/null || true)}"
  MPR="$(find_mpr 2>/dev/null || true)"
  if [ -z "$MXCLI" ] || [ ! -x "$MXCLI" ] || [ -z "$MPR" ]; then
    echo "metrics-ledger: no ./mxcli or no .mpr — score not taken" >&2; exit 3
  fi
  [ -d "$LOOP" ] || mkdir -p "$LOOP"
  _tmp="$LOOP/.report-last.tmp"
  if ! "$MXCLI" report -p "$MPR" --format json >"$_tmp" 2>/dev/null; then
    rm -f "$_tmp"; echo "metrics-ledger: mxcli report failed — score not taken" >&2; exit 3
  fi
  # Accept a banner-prefixed body too (lint's text mode does that; report 0.26.0 does not).
  if ! "$PY" - "$_tmp" "$REPORT_LAST" <<'PYEOF'
import json, sys
raw = open(sys.argv[1]).read()
try:
    d = json.loads(raw[raw.index("{"):])
except (ValueError, IndexError):
    sys.exit(1)
if "overallScore" not in d or "categories" not in d:
    sys.exit(1)
d.pop("violations", None)            # per-finding rows live in lint-last.json; keep this small
json.dump(d, open(sys.argv[2], "w"), indent=2); open(sys.argv[2], "a").write("\n")
print("score=%s categories=%d violations=%d builds=%s" % (d["overallScore"], len(d["categories"]), d.get("summary", {}).get("total", 0), {True: "true", False: "false"}.get(d.get("builds"), "unknown")))
PYEOF
  then
    rm -f "$_tmp"; echo "metrics-ledger: report output was not the expected JSON — score not taken" >&2; exit 3
  fi
  rm -f "$_tmp"; exit 0
fi

# ---- record: take the score, then append a non-exec row carrying it ----------------------
SCRIPT=""; GATE=""; RESULT=""; ELAPSED=""; MXB_ERR=""; LINT_RC=""; RESTORED="0"; SCORED="0"
REC_RC=0; REC_OUT=""
if [ "$MODE" = "record" ]; then
  REC_MOD=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --module) REC_MOD="${2:-}"; shift ;;
      *) echo "metrics-ledger: unknown argument $1" >&2; exit 2 ;;
    esac
    shift
  done
  REC_OUT="$(bash "${BASH_SOURCE[0]}" score 2>&1)"; REC_RC=$?
  [ "$REC_RC" = 0 ] && SCORED=1
  if [ -n "$REC_MOD" ]; then SCRIPT="module-close: $REC_MOD"; RESULT="module-close"
  else SCRIPT="score (on demand)"; RESULT="score-only"; fi
  GATE="none"
fi

# ---- exec: append the row ----------------------------------------------------------------
[ "$MODE" = "exec" ] && while [ $# -gt 0 ]; do
  case "$1" in
    --script) SCRIPT="${2:-}"; shift ;;
    --gate) GATE="${2:-}"; shift ;;
    --result) RESULT="${2:-}"; shift ;;
    --elapsed) ELAPSED="${2:-}"; shift ;;
    --mxbuild-errors) MXB_ERR="${2:-}"; shift ;;
    --lint-rc) LINT_RC="${2:-}"; shift ;;
    --restored) RESTORED="${2:-0}"; shift ;;
    --scored) SCORED="${2:-0}"; shift ;;
    *) echo "metrics-ledger: unknown argument $1" >&2; exit 2 ;;
  esac
  shift
done
[ "$MODE" = "record" ] || { [ -n "$SCRIPT" ] && [ -n "$GATE" ] && [ -n "$RESULT" ] && [ -n "$ELAPSED" ]; } || {
  echo "metrics-ledger: exec needs --script --gate --result --elapsed" >&2; exit 2; }

STEPS_ARG=""; [ "$MODE" != exec ] || STEPS_ARG="${MXTK_STEP_KV:-}"
MODEL_COMMIT="$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo "")"
[ -d "$LOOP" ] || mkdir -p "$LOOP"
"$PY" - "$LEDGER" "$SCRIPT" "$GATE" "$RESULT" "$ELAPSED" "$MXB_ERR" "$LINT_RC" "$RESTORED" \
       "$SCORED" "$REPORT_LAST" "$LINT_LAST" "$MODEL_COMMIT" "$PLATFORM" \
       "$STEPS_ARG" <<'PYEOF'
import datetime, json, os, re, shutil, sys, time
(ledger, script, gate, result, elapsed, mxb_err, lint_rc, restored,
 scored, report_last, lint_last, commit, platform, steps) = sys.argv[1:15]
if not re.fullmatch(r"[a-z-]+", platform): platform = ""      # a label, never free text
if not re.fullmatch(r"([a-z_]+=[0-9]+)(;[a-z_]+=[0-9]+)*", steps): steps = ""

def classify(s):
    t = s.lower()
    if t in ("module-close", "score-only"): return t   # `record` rows, not execs
    if "patch failed" in t: return "patch-failed"
    if "rolled back" in t: return "rolled-back"
    if "gate could not run" in t: return "gate-not-run"
    if "gate failed" in t: return "gate-failed"
    if "blocked" in t: return "blocked"
    if "refused" in t: return "refused"
    if "partial" in t: return "partial"
    if "lint rose" in t: return "applied-lint-rose"
    if "lint blind" in t: return "applied-lint-blind"   # a rule inspected nothing: not a clean pass
    if "dirty" in t: return "applied-dirty"
    if "unverified" in t: return "applied-unverified"
    if "applied" in t: return "applied"
    return "other"

lint_total = ""
if lint_rc in ("0", "1", "3") and os.path.exists(lint_last):   # 3 = ran, a rule was blind
    try:
        lint_total = str(json.load(open(lint_last)).get("total", ""))
    except (OSError, ValueError):
        lint_total = ""

CATS = ["Security", "Quality", "Architecture", "Performance", "Naming", "Design", "Other"]
score = ""; cats = {c: "" for c in CATS}; violations = ""; builds = mx_err = mx_warn = ""
if scored == "1" and os.path.exists(report_last):
    try:
        d = json.load(open(report_last))
        score = str(d.get("overallScore", ""))
        for c in d.get("categories", []):
            if c.get("name") in cats:
                cats[c["name"]] = str(c.get("score", ""))
        violations = str(d.get("summary", {}).get("total", ""))
        # `builds` and the mx check counts (mxcli >= 0.35): empty when the report did not carry them or
        # mx check did not run, never false/0 by default ("not run" is not "builds")
        cons = d.get("consistency") or {}
        if isinstance(d.get("builds"), bool): builds = "true" if d["builds"] else "false"
        if cons.get("ran"): mx_err, mx_warn = str(cons.get("errors", "")), str(cons.get("warnings", ""))
    except (OSError, ValueError):
        pass

ts = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
header = ("ts\tscript\tgate\tresult\telapsed_s\tmxbuild_errors\tlint_rc\tlint_total\trestored\t"
          "score\tsecurity\tquality\tarchitecture\tperformance\tnaming\tdesign\tother\tviolations\tmodel_commit\t"
          "platform\tstep_s\tbuilds\tmx_errors\tmx_warnings\n")
OLD_HEADERS = (header.replace("\tplatform\tstep_s\tbuilds\tmx_errors\tmx_warnings", ""),
               header.replace("\tbuilds\tmx_errors\tmx_warnings", ""))
row = [ts, script.replace("\t", " "), gate, classify(result), elapsed, mxb_err, lint_rc, lint_total, restored,
       score] + [cats[c] for c in CATS] + [violations, commit, platform, steps, builds, mx_err, mx_warn]
# Every append takes a lock directory, so the one-time header rewrite below can never run between
# another writer's append and the replace (12 parallel writers on an old ledger lost 2 rows in 1 of 5
# trials without it, #842 review). No lock within ~5 s (or none creatable): append only, no rewrite.
lock = ledger + ".lock"; got = False
for _ in range(100):
    try:
        os.mkdir(lock); got = True; break
    except FileExistsError:
        try:
            if time.time() - os.path.getmtime(lock) > 30: os.rmdir(lock)      # a crashed writer's lock
        except OSError:
            pass
        time.sleep(0.05)
    except OSError:
        break
try:
    new = not os.path.exists(ledger)
    if got and not new:
        # Mixed ledger: an existing project's file has the 19-column header (LF, or CRLF when written on
        # Windows). Add the two names to the header line only, keeping its line ending and the file's
        # mode; rows are never touched, so the new rows below it have named columns.
        tmp = "%s.tmp%d" % (ledger, os.getpid())
        try:
            with open(ledger, newline="") as f: first = f.readline()
            eol = "\r\n" if first.endswith("\r\n") else "\n"
            if first in [h[:-1] + eol for h in OLD_HEADERS]:
                with open(ledger, newline="") as f: body = f.read()[len(first):]
                with open(tmp, "w", newline="") as f: f.write(header[:-1] + eol + body)
                shutil.copymode(ledger, tmp)
                os.replace(tmp, ledger)
        except OSError:
            pass
        finally:
            try: os.remove(tmp)
            except OSError: pass
    with open(ledger, "a") as f:
        if new: f.write(header)
        f.write("\t".join(row) + "\n")
finally:
    if got:
        try: os.rmdir(lock)
        except OSError: pass
PYEOF
_app=$?
[ "$MODE" = "record" ] || exit "$_app"
# The score line last: module-close.sh keeps `tail -1` of this for its report.
echo "ledger: $RESULT row appended ($SCRIPT)"
printf '%s\n' "${REC_OUT:-score not taken}"
exit "$REC_RC"
