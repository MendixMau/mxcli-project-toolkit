#!/usr/bin/env bash
# phase-timing.sh — where a project's build wall-clock went, read from what the project already records.
#
#   bin/phase-timing.sh [<project-root>] [--gap MIN] [--release-at <sha|epoch|ISO>] [--json]
#
# Read-only: it writes nothing and never commits. Exit 0 always (a readout, never a gate); 2 only
# for usage errors or no Python 3.
#
# WHY (#953 step 1, roadmap #579). Over half of a build's wall-clock was reported to fall AFTER the
# first release, mostly in LOOK/fix rounds, but nothing upstream could say so for a given project:
# bin/token-burn.sh counts tokens and agent time inside Claude transcripts, not the build's own
# clock. This reads the project's own records, so it works for any entry mode and any agent.
# It decides whether a hot-apply fix loop (mxcli run --local --watch) is worth building: that
# loop only pays for post-release writes that touch pages/microflows, not entities.
#
# SOURCES (all produced by mandatory steps; each is named in the output when absent):
#   git log                          commit time, subject, `Row:` trailer (bin/row-trailers.sh)
#   docs/BUILD-LOG.md                one row per exec.sh write: time, script, result, `steps: exec 1s gate 15s`
#                                    (project-bin/exec.sh log_build)
#   .claude/loop/verify|review/<M>/summary.tsv   per-instrument elapsed seconds (verify-module.sh);
#                                    dated by the file's mtime (it is untracked)
#   .claude/loop/look/seen.tsv|owed.tsv          pages opened / owed a LOOK (look-ledger.sh)
#   design/ui-reviews/final-look-*.html, docs/progress/module-close/<M>.md
#                                    the LOOK / module-review stamps (count; no start time, so no duration)
#   architecture/build-plan.md       row -> module, for commits that carry a `Row:` trailer
#   the mdl scripts exec applied     statement kinds, for the hot-apply share
#
# HOW TIME IS ATTRIBUTED. Every record above is an event with a time. Events are sorted; the gap
# before each event is charged to that event's kind:
#   exec        the BUILD-LOG row's own `steps:` seconds, ending at its time: applied rows -> "exec",
#               rolled-back rows -> "rework"; the rest of the gap -> "authoring"
#   boot/test   the verify summary's instrument seconds, ending at its mtime (no timed instrument: skipped)
#   look        a seen-screenshot read only (a LOOK stamp or module-close report has no start time: its gap is authoring)
#   authoring   any other commit or blocked exec: agent work between the measured steps
#   (a measured event occupies [time - its seconds, time]; where that would overlap the previous
#   event it is clipped, so no second is charged twice.)
# A gap longer than --gap minutes (default 30) is "waiting on a person" and charged to no kind.
# The three phases split at the first applied exec (Stages P-4 end there) and at the first release
# marker: the first commit whose subject matches $MXTK_RELEASE_PATTERN (default: release, stage 6,
# deploy; "model:" commits never match) or --release-at. No marker -> the before/after split says
# NOT AVAILABLE and names why; it is never guessed.
#
# HOT-APPLY SHARE. Each applied exec after the release is classified from its script's statements:
# `domain` (create/alter/drop entity|association|enumeration|module: a runtime restart), `hot`
# (only page|microflow|nanoflow|snippet|layout|rule|fragment: a ~1 s hot reload), `other`
# (security, settings, seed, scheduled events), `unknown` (script not found). hot/N is the number
# that decides whether a hot-apply loop pays off; the denominator N is always printed.
#
# Layouts: everything resolves from <project-root> (single tree, or the .mpr under app/); git is
# asked with -C <project-root>. Bash 3.2 safe; Python 3 standard library only.
set -u
_PT_DIR="$(cd "$(dirname "$0")" && pwd)"
USAGE="usage: bin/phase-timing.sh [<project-root>] [--gap MIN] [--release-at <sha|epoch|ISO>] [--json]"
ROOT_ARG=""; GAP=30; RELEASE_AT=""; JSON=0
while [ $# -gt 0 ]; do
  case "$1" in
    --gap) [ $# -ge 2 ] || { echo "$USAGE" >&2; exit 2; }; GAP="$2"; shift ;;
    --release-at) [ $# -ge 2 ] || { echo "$USAGE" >&2; exit 2; }; RELEASE_AT="$2"; shift ;;
    --json) JSON=1 ;;
    -h|--help) echo "$USAGE"; exit 0 ;;
    -*) echo "$USAGE" >&2; exit 2 ;;
    *) ROOT_ARG="$1" ;;
  esac
  shift
done
case "$GAP" in ''|*[!0-9]*) echo "phase-timing.sh: --gap wants whole minutes" >&2; exit 2 ;; esac
[ -n "$ROOT_ARG" ] && PROJECT_ROOT="$(cd "$ROOT_ARG" 2>/dev/null && pwd)" && export PROJECT_ROOT
# shellcheck disable=SC1091
. "$_PT_DIR/_common.sh"
[ -n "${PROJECT_ROOT:-}" ] && [ -d "$PROJECT_ROOT" ] || { echo "phase-timing.sh: no project root found. $USAGE" >&2; exit 2; }
require_py

"$PY" - "$PROJECT_ROOT" "$GAP" "$RELEASE_AT" "$JSON" "${MXTK_RELEASE_PATTERN:-}" <<'PYEOF'
import sys, os, re, json, subprocess, glob, datetime

root, gap_min, release_at, as_json, rel_pat = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4] == "1", sys.argv[5]
GAP = gap_min * 60
if not rel_pat:
    rel_pat = r"(^|[^a-z])(release|stage 6|deploy)"
notes = []   # one line each: a source that was absent or a figure that is not measured

def git(*a):
    try:
        return subprocess.run(["git", "-C", root] + list(a), capture_output=True, text=True, timeout=120).stdout
    except Exception:
        return ""

def rd(p):
    try:
        with open(p, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return None

def to_epoch(s):
    s = s.strip()
    if re.fullmatch(r"\d{9,11}", s):
        return int(s)
    s = s.replace("Z", "+00:00")
    for fmt in ("%Y-%m-%dT%H:%M:%S%z", "%Y-%m-%dT%H:%M:%S"):
        try:
            d = datetime.datetime.strptime(re.sub(r"([+-]\d\d):(\d\d)$", r"\1\2", s), fmt)
            if d.tzinfo is None:
                d = d.replace(tzinfo=datetime.timezone.utc)
            return int(d.timestamp())
        except ValueError:
            pass
    return None

def iso(t):
    return datetime.datetime.fromtimestamp(t, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

def mins(s):
    return round(s / 60.0, 1)

# ---- build plan: row -> module -------------------------------------------------------------
row_mod = {}
plan = rd(os.path.join(root, "architecture", "build-plan.md"))
if plan is None:
    notes.append("architecture/build-plan.md absent: commits with a Row: trailer are not attributed to a module")
else:
    cur = None
    for ln in plan.splitlines():
        m = re.match(r"^#{2,3}\s+.*?[\u2014\u2013-]\s*([A-Za-z_][\w]*)\s*$", ln)
        if m:
            cur = m.group(1)
        m = re.match(r"^\|\s*(\d+)\s*\|", ln)
        if m and cur:
            row_mod[int(m.group(1))] = cur

def module_of_rows(txt):
    mods = set()
    for part in re.split(r"[,\s]+", txt or ""):
        a = re.fullmatch(r"(\d+)(?:-(\d+))?", part)
        if a:
            lo, hi = int(a.group(1)), int(a.group(2) or a.group(1))
            for n in range(lo, min(hi, lo + 200) + 1):
                if n in row_mod:
                    mods.add(row_mod[n])
    return mods.pop() if len(mods) == 1 else None

# ---- git commits ---------------------------------------------------------------------------
commits = []
out = git("log", "--reverse", "--format=%H%x1f%ct%x1f%s%x1f%(trailers:key=Row,valueonly,separator=%x2c)%x1e", "--", ".")
for rec in out.split("\x1e"):
    rec = rec.strip("\n")
    if not rec:
        continue
    f = rec.split("\x1f")
    if len(f) < 4:
        continue
    commits.append({"sha": f[0], "t": int(f[1]), "subject": f[2], "rows": f[3].strip().strip(","), })
if not commits:
    notes.append("git log: no commits under the project root (or not a git checkout): commit events and the release marker are not available")

# ---- BUILD-LOG ------------------------------------------------------------------------------
execs = []
bl = rd(os.path.join(root, "docs", "BUILD-LOG.md"))
if bl is None:
    notes.append("docs/BUILD-LOG.md absent: no exec rows, so build time and the hot-apply share are not measured")
else:
    for ln in bl.splitlines():
        if not ln.startswith("| 20"):
            continue
        c = [x.strip() for x in re.split(r"(?<!\\)\|", ln.strip().strip("|"))]
        if len(c) < 5:
            continue
        t = to_epoch(c[0])
        if t is None:
            continue
        detail = c[4]
        res = c[3].lower()
        kind = "applied" if "applied" in res else ("failed" if ("fail" in res or "rolled back" in detail) else "blocked")
        sm = re.search(r"steps: (.*)$", detail)
        steps = {}
        if sm:
            for k, v in re.findall(r"(\w+) (\d+)s", sm.group(1)):
                steps[k] = steps.get(k, 0) + int(v)
        rm = re.search(r"\brow: ([\d,\-]+)", detail)
        execs.append({"t": t, "script": c[1].strip("`"), "kind": kind, "steps": steps,
                      "steps_s": sum(steps.values()), "rows": rm.group(1) if rm else "",
                      "change": (re.search(r"change: (\S+)", detail) or [None, ""])[1]})

# ---- scripts: module and statement kinds -----------------------------------------------------
_script_cache = {}
def find_script(name):
    if name in _script_cache:
        return _script_cache[name]
    found = None
    for d in ("mdlsource", "scripts", "mdl", "."):
        p = os.path.join(root, d, name)
        if os.path.isfile(p):
            found = p
            break
    if not found:
        for dp, dn, fn in os.walk(root):
            dn[:] = [x for x in dn if x not in (".git", "node_modules", ".mxtk", ".mpr-snapshots", "mprcontents", "theme-cache")]
            if dp[len(root):].count(os.sep) > 3:
                dn[:] = []
            if name in fn:
                found = os.path.join(dp, name)
                break
    _script_cache[name] = found
    return found

DOMAIN = {"entity", "association", "enumeration", "module"}
HOT = {"page", "microflow", "nanoflow", "snippet", "layout", "rule", "fragment"}
def classify(path):
    txt = rd(path) if path else None
    if txt is None:
        return "unknown", None
    kinds, quals = set(), {}
    for ln in txt.splitlines():
        s = re.sub(r"--.*$", "", ln).strip().lower()
        m = re.match(r"^(create|alter|drop|modify)\s+(?:or\s+(?:modify|replace)\s+)?(?:(?:persistent|non-persistent|view|external)\s+)?(entity|association|enumeration|module(?!\s+role)|page|microflow|nanoflow|snippet|layout|rule|fragment)\b\s*([a-z_]\w*)?", s)
        if m:
            kinds.add(m.group(2))
            if m.group(2) != "module" and m.group(3) and m.group(3) not in ("if",):
                pass
            q = re.match(r"^(?:create|alter|drop|modify)\s+(?:or\s+(?:modify|replace)\s+)?(?:(?:persistent|non-persistent|view|external)\s+)?\w+\s+(\w+)\.", ln.strip(), re.I)
            if q and q.group(1).lower() not in ("system", "administration"):
                quals[q.group(1)] = quals.get(q.group(1), 0) + 1
        elif s and not s.startswith(("mdl ", "begin", "end", "return", "declare", "$", "retrieve", "if ", "commit", "change", "log", "else", "loop", "set ")):
            if re.match(r"^(grant|revoke|(create|alter|drop) module role|alter app|alter user|drop user|drop demo|create user|create or modify demo|create scheduled|create demo|alter settings|alter project)", s):
                kinds.add("other")
    if kinds & DOMAIN:
        cls = "domain"
    elif kinds & HOT and not (kinds - HOT):
        cls = "hot"
    elif kinds:
        cls = "other"
    else:
        cls = "other"
    mod = max(quals, key=quals.get) if quals else None
    hdr = re.search(r"^--\s*rows:\s*([\d,\-\s]+)", txt, re.M)
    if hdr and module_of_rows(hdr.group(1)):
        mod = module_of_rows(hdr.group(1))
    return cls, mod

for e in execs:
    p = find_script(e["script"])
    e["cls"], e["module"] = classify(p)
    if e["rows"] and module_of_rows(e["rows"]):
        e["module"] = module_of_rows(e["rows"])
    if not e["module"]:
        e["module"] = "(project frame)"

# ---- events ----------------------------------------------------------------------------------
events = []   # t, kind, module, own_s
for c in commits:
    mod = module_of_rows(c["rows"]) if c["rows"] else None
    events.append({"t": c["t"], "kind": "commit", "module": mod or "(project)", "own": 0})
for e in execs:
    events.append({"t": e["t"], "kind": "exec-" + e["kind"], "module": e["module"], "own": e["steps_s"]})

loop = os.path.join(root, ".claude", "loop")
verify_runs = 0
summaries = 0
for sub in ("verify", "review"):
    for sm in sorted(glob.glob(os.path.join(loop, sub, "*", "summary.tsv"))):
        txt = rd(sm) or ""
        secs = sum(int(x) for x in re.findall(r"\t(\d+)s\t", txt))
        summaries += 1
        if secs <= 0:
            continue   # a summary with no timed instrument carries no boot/test time
        events.append({"t": int(os.path.getmtime(sm)), "kind": "verify", "module": os.path.basename(os.path.dirname(sm)), "own": secs, "mtime": True})
        verify_runs += 1
if not verify_runs:
    notes.append("boot/test time: NOT MEASURED (%s; scratch-copy test runs by test-scratch.sh record no timing either)" % ("no .claude/loop/verify|review summary.tsv" if not summaries else "%d summary.tsv file(s) hold no timed instrument" % summaries))
else:
    notes.append("boot/test time is a LOWER BOUND: each summary.tsv holds only a module's latest verify run (a re-run overwrites it) and scratch-copy test runs record no timing")

# LOOK: seen clusters, stamps, module-close reports
owed_pages = []
ow = rd(os.path.join(loop, "look", "owed.tsv")) or ""
for ln in ow.splitlines():
    f = ln.split("\t")
    if len(f) >= 3:
        owed_pages.append(f[2])
def norm(s):
    return re.sub(r"[^a-z0-9]", "", s.lower())
seen_t = []
sn = rd(os.path.join(loop, "look", "seen.tsv"))
if sn is None:
    notes.append("LOOK time: NOT MEASURED (no .claude/loop/look/seen.tsv); only LOOK/review stamps are counted, and the gap before a stamp is charged to authoring")
else:
    for ln in sn.splitlines():
        f = ln.split("\t")
        if len(f) >= 3 and f[0].isdigit():
            mod = "(any)"
            for pg in owed_pages:
                if norm(pg.split(".")[-1]) and norm(pg.split(".")[-1]) in norm(f[2]):
                    mod = pg.split(".")[0]
                    break
            events.append({"t": int(f[0]), "kind": "look", "module": mod, "own": 0})
            seen_t.append(int(f[0]))

def file_time(p):
    """(time, tracked): a tracked file is dated by its last commit, an untracked one by mtime."""
    rel = os.path.relpath(p, root)
    t = git("log", "-1", "--format=%ct", "--", rel).strip()
    return (int(t), True) if t.isdigit() else (int(os.path.getmtime(p)), False)

stamps = []
for p in sorted(glob.glob(os.path.join(root, "design", "ui-reviews", "final-look-*.html")) +
                glob.glob(os.path.join(root, "docs", "**", "final-look*.html"), recursive=True)):
    t, tracked = file_time(p)
    txt = rd(p) or ""
    va = re.search(r"VALID AT:\s*([0-9a-f]{7,40})", txt)
    stamps.append({"kind": "final-look", "file": os.path.relpath(p, root), "t": t, "valid_at": va.group(1) if va else ""})
    events.append({"t": t, "kind": "stamp", "module": "(all)", "own": 0, "mtime": not tracked})
for p in sorted(glob.glob(os.path.join(root, "docs", "progress", "module-close", "*.md"))):
    t, tracked = file_time(p)
    stamps.append({"kind": "module-close", "file": os.path.relpath(p, root), "t": t, "valid_at": ""})
    events.append({"t": t, "kind": "stamp", "module": os.path.basename(p)[:-3], "own": 0, "mtime": not tracked})

# LOOK cycles: a cluster of screenshot reads (gaps <= GAP) is one cycle; every stamp is one
seen_t.sort()
clusters = []
for t in seen_t:
    if clusters and t - clusters[-1][1] <= GAP:
        clusters[-1][1] = t
    else:
        clusters.append([t, t])
look_cycles = len(clusters) + len(stamps)

# order by START: a measured event began `own` seconds before its time, so a zero-length stamp
# written at the end of the same run cannot clip it
# mtime-dated events (untracked verify summaries / module-close reports) are only as good as the file
# clock: a copy, clone or rsync resets it. Dated later than the last commit plus the gap they are dropped.
if commits:
    limit = max(c["t"] for c in commits) + GAP
    late = [e for e in events if e.get("mtime") and e["t"] > limit]
    if late:
        events = [e for e in events if e not in late]
        notes.append("%d mtime-dated event(s) dropped: dated after the last commit plus the gap (a copy or touch, not build time)" % len(late))
mt = sum(1 for e in events if e.get("mtime"))
if mt:
    notes.append("%d event(s) are dated by file mtime (untracked verify summaries / reports): their position in the timeline is approximate" % mt)
events.sort(key=lambda e: (e["t"] - (e["own"] if e["kind"] in ("exec-applied", "exec-failed", "verify") else 0), e["t"], 0 if e["kind"] == "look" else 1))
if not events:
    print("phase-timing: NOT AVAILABLE — no git commits, BUILD-LOG rows or ledgers under %s" % root)
    for n in notes:
        print("  - " + n)
    sys.exit(0)

# ---- boundaries -------------------------------------------------------------------------------
first_model = next((e["t"] for e in events if e["kind"] == "exec-applied"), None)
if first_model is None:
    first_model = next((c["t"] for c in commits if c["rows"]), None)
release = None
if release_at:
    hit = next((c for c in commits if c["sha"].startswith(release_at)), None)
    if hit:
        release = {"t": hit["t"], "sha": hit["sha"][:7], "subject": hit["subject"], "how": "--release-at"}
    elif to_epoch(release_at) is not None:
        release = {"t": to_epoch(release_at), "sha": "", "subject": "", "how": "--release-at"}
    else:
        notes.append("--release-at %s matches no commit and is not a time: no release marker" % release_at)
else:
    rx = re.compile(rel_pat, re.I)
    hit = next((c for c in commits if not c["subject"].lower().startswith("model:") and rx.search(c["subject"])), None)
    tags = [x for x in git("tag", "--list", "--sort=creatordate", "--format=%(creatordate:unix) %(refname:short)").splitlines() if x.strip()]
    if hit:
        release = {"t": hit["t"], "sha": hit["sha"][:7], "subject": hit["subject"], "how": "commit subject"}
    if tags:
        tt, tn = tags[0].split(" ", 1)
        if tt.isdigit() and (release is None or int(tt) < release["t"]):
            release = {"t": int(tt), "sha": "", "subject": "tag " + tn, "how": "git tag"}
if release is None and not release_at:
    notes.append("no release marker (no commit subject matching /%s/, no git tag): the before/after split is NOT AVAILABLE; pass --release-at <sha|epoch|ISO>" % rel_pat)

def phase_of(t):
    if first_model is not None and t <= first_model:
        return "P-4"
    if release is not None and t > release["t"]:
        return "after-release"
    return "build" if release is not None else "build"

CATS = ["exec", "rework", "boot_test", "look", "authoring", "waiting"]
def blank():
    return dict((c, 0) for c in CATS)
total = blank(); per_mod = {}; per_phase = {}
cursor = events[0]["t"]
def charge(c, s, t_end, mod):
    if s <= 0:
        return
    total[c] += s
    per_mod.setdefault(mod, blank())[c] += s
    ph = phase_of(t_end)
    per_phase.setdefault(ph, blank())[c] += s
for cur in events:
    # an event that carries its own measured seconds occupies [t - own, t]; the stretch before it
    # (back to the previous event) is the gap, charged by the usual rule
    k = cur["kind"]
    own = cur["own"] if k in ("exec-applied", "exec-failed", "verify") else 0
    own_cat = {"exec-applied": "exec", "exec-failed": "rework", "verify": "boot_test"}.get(k)
    start = cur["t"] - own
    if start < cursor:
        start = min(cursor, cur["t"]); own = cur["t"] - start
    gap = start - cursor
    if gap > GAP:
        charge("waiting", gap, cur["t"], cur["module"])
    elif gap > 0:
        charge("look" if k == "look" else "authoring", gap, cur["t"], cur["module"])
    if own_cat:
        charge(own_cat, own, cur["t"], cur["module"])
    cursor = max(cursor, cur["t"])

span = events[-1]["t"] - events[0]["t"]
active = span - total["waiting"]

# ---- hot-apply share ---------------------------------------------------------------------------
def share(sel):
    c = {"hot": 0, "domain": 0, "other": 0, "unknown": 0}
    for e in sel:
        c[e["cls"]] += 1
    return c
applied = [e for e in execs if e["kind"] == "applied"]
post = [e for e in applied if release is not None and e["t"] > release["t"]]
post_commits = [c for c in commits if release is not None and c["t"] > release["t"] and (c["subject"].lower().startswith("model:") or c["rows"])]

res = {
    "project": os.path.basename(root), "gap_minutes": gap_min,
    "span_s": span, "span_min": mins(span), "active_min": mins(active), "waiting_on_a_person_min": mins(total["waiting"]),
    "totals_min": dict((c, mins(total[c])) for c in CATS),
    "totals_s": dict((c, total[c]) for c in CATS),
    "release": release, "first_model_row_at": iso(first_model) if first_model else None,
    "phases_min": dict((p, dict((c, mins(v[c])) for c in CATS)) for p, v in per_phase.items()),
    "modules_min": dict((m, dict((c, mins(v[c])) for c in CATS)) for m, v in per_mod.items()),
    "exec_rows": {"applied": len(applied), "failed": sum(1 for e in execs if e["kind"] == "failed"), "blocked": sum(1 for e in execs if e["kind"] == "blocked")},
    "look": {"cycles": look_cycles, "screenshot_read_clusters": len(clusters), "stamps": len(stamps), "stamp_files": [s["file"] for s in stamps]},
    "verify_summaries": verify_runs,
    "hot_apply": {"post_release_applied_writes": len(post), "post_release": share(post) if release else None,
                  "post_release_model_commits": len(post_commits) if release else None,
                  "whole_build_applied_writes": len(applied), "whole_build": share(applied)},
    "not_measured": notes,
}
if as_json:
    print(json.dumps(res, indent=2, sort_keys=True))
    sys.exit(0)

def pct(a, b):
    return "%d%%" % round(100.0 * a / b) if b else "n/a"
print("phase-timing: %s  (idle gap > %d min = waiting on a person)" % (res["project"], gap_min))
print("  span %s min = active %s + waiting on a person %s" % (res["span_min"], res["active_min"], res["waiting_on_a_person_min"]))
print("  active time by kind (min): " + "  ".join("%s %s" % (c, res["totals_min"][c]) for c in CATS if c != "waiting"))
print("  exec rows: %d applied, %d rolled back, %d blocked" % (len(applied), res["exec_rows"]["failed"], res["exec_rows"]["blocked"]))
print("  LOOK/review cycles: %d (%d screenshot-read clusters + %d stamps; stamps carry no start time, so their time is not measured)" % (look_cycles, len(clusters), len(stamps)))
print("")
print("  per module (min)      %9s %9s %9s %9s %9s %9s" % tuple(["exec", "rework", "boot/test", "look", "authoring", "waiting"]))
for m in sorted(per_mod):
    v = per_mod[m]
    print("  %-20s %9s %9s %9s %9s %9s %9s" % (m[:20], mins(v["exec"]), mins(v["rework"]), mins(v["boot_test"]), mins(v["look"]), mins(v["authoring"]), mins(v["waiting"])))
print("")
if release is None:
    print("  before/after first release: NOT AVAILABLE (no release marker; see below)")
else:
    print("  first release marker: %s %s %s (%s)" % (iso(release["t"]), release["sha"], release["subject"], release["how"]))
    act = dict((p, sum(v[c] for c in CATS if c != "waiting")) for p, v in per_phase.items())
    wait = dict((p, v["waiting"]) for p, v in per_phase.items())
    tot_act = sum(act.values())
    for p, label in (("P-4", "Stages P-4 (to first applied exec)"), ("build", "build (to first release)"), ("after-release", "after first release")):
        a = act.get(p, 0)
        print("    %-36s active %7s min  %4s of active   waiting %7s min" % (label, mins(a), pct(a, tot_act), mins(wait.get(p, 0))))
print("")
print("  hot-apply share (what a post-release write changed; hot = pages/microflows only, domain = entity/association/enum):")
def line(label, n, c):
    print("    %-34s N=%d  hot %d (%s)  domain %d  other %d  unknown(script not found) %d" % (label, n, c["hot"], pct(c["hot"], n), c["domain"], c["other"], c["unknown"]))
if release is not None:
    line("post-release applied writes", len(post), share(post))
    print("    post-release model commits (model: subject or Row: trailer): %d" % len(post_commits))
else:
    print("    post-release: NOT AVAILABLE (no release marker)")
line("whole build, for reference only", len(applied), share(applied))
if notes:
    print("")
    print("  not measured / absent:")
    for n in notes:
        print("    - " + n)
PYEOF
