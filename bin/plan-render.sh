#!/usr/bin/env bash
# plan-render.sh — PROTOTYPE for the #956 A/B: render coverage-ledger Table 1 from the build plan's `claims:`.
#
#   bin/plan-render.sh <project-dir> [--plan F] [--keep DIR]          read-only: render, compare, judge
#   bin/plan-render.sh <project-dir> --write [--check]                A/B arm only: write marker blocks
#
# STATUS. A prototype, not a shipped step: no skill routes to it, no gate calls it, and
# skills/coverage-ledger.md is unchanged — there the ledger's Table 1 is still authored, and a DERIVED
# ledger goes to docs/coverage/, never architecture/ (:61-79). #956's A/B decides whether generating
# Table 1 should become the rule; until it passes, use the read-only mode to measure, and --write only
# in the A/B's tool arm. (Owner decision, 2026-12-16: port the generic core only.)
#
# WHY (#956). Agents in 4 of 5 HAM-fork builds wrote a throwaway generator so their plan, `claims:`
# and ledgers would agree; each one hard-coded its project and drifted from what the gates parse.
# skills/coverage-ledger.md already says Table 1 is the join of the BRDs and the plan's `claims:`;
# this renders that join once, generically. Ported from the HAM fork's reviewed bin/plan-render.sh
# (ham-toolkit PR #78, head 5701286e) — its ledger half only. Its TEST-PLAN stubs are HAM-only
# (upstream's requirement → test gap is bin/uc-coverage.sh) and its per-row briefs wait for #952.
#
# WHAT IT PRINTS, per ledger file (the per-BRD `architecture/modules/*/coverage-ledger/<BRD>.md` when
# that file exists, else `architecture/coverage-ledger.md`, as the HAM version routes):
#   - leaves claimed, split into EXACT pointers and WILDCARD-only (`/useCases/3/* (41)` makes
#     "0 unclaimed" true while checking no acceptance criterion one by one), bad claims (phantom,
#     container, malformed) and wildcard count mismatches;
#   - compare: when the file holds a Table 1 not written by this script (every such table), how many of
#     its (pointer, row) pairs the generated table reproduces — recall only; pairs the generated table adds
#     are not counted. On the HAM captures those tables came from the builds' own generators, so "50 of 50"
#     means agreement with them, not with a hand-authored ledger;
#   - engine: bin/coverage-check.sh --summary run on a COPY of the ledger with Table 1 replaced by the
#     generated block. The verdict is always the engine's; this script judges nothing.
#   --keep DIR keeps those copies (DIR/<ledger path>) for inspection.
#
# NOT ROUTED (as in the HAM source): the canonical architecture/modules/<M>/coverage-ledger.md and the flat
# <M>-coverage-ledger.md forms. When one exists it is named, nothing is compared against it, --write is refused.
#
# --write (A/B arm) splices the generated block between
#   <!-- plan-render:ledger BEGIN … -->  and  <!-- plan-render:ledger END -->
# and never touches text outside the markers. A file whose hand Table 1 lies outside the markers is
# refused and named — replacing hand rows is the reviewer's call, not this script's. --check with
# --write writes nothing and exits 1 when a block would change.
#
# INPUTS and their mandatory producers (CLAUDE.md "a producer for every consumer"):
#   architecture/build-plan.md  Stage 4, skills/brd-to-build-plan.md — the `| # | Kind | … |` row table
#                               and Step 5b `claims:` blocks, read by project-bin/_claims.sh (all five shapes)
#   *.brd.json                  Stage 2, any entry mode, found by bin/lib/discover-brds.sh
#
# Exit: 0 rendered · 1 --check found drift · 2 could not run (no plan, no BRD, no Python 3, bad JSON).
# Field input: tests/wave2/fixtures/plan-render/ — two HAM builds captured verbatim (CAPTURE.md); a third (no claims:) ran but is not committed.
# Bash 3.2 + Python 3 (bin/lib/portable.sh); every path to Python goes through native_path (Git Bash).
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TK="$(cd "$HERE/.." && pwd)"
# shellcheck disable=SC1091
. "$HERE/lib/discover-brds.sh"
# shellcheck disable=SC1091
. "$HERE/lib/portable.sh"
# shellcheck disable=SC1091
. "$TK/project-bin/_claims.sh"

usage() { sed -n '4,5p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }

PROJECT_DIR=""; WRITE=0; CHECK=0; PLAN=""; KEEP=""
while [ $# -gt 0 ]; do
  case "$1" in
    --write) WRITE=1 ;;
    --check) CHECK=1 ;;
    --plan) PLAN="${2:-}"; shift ;;
    --keep) KEEP="${2:-}"; shift ;;
    -h|--help) usage ;;
    -*) echo "plan-render: unknown option $1" >&2; usage ;;
    *) PROJECT_DIR="$1" ;;
  esac
  shift
done
[ -n "$PROJECT_DIR" ] && [ -d "$PROJECT_DIR" ] || usage
[ "$CHECK" = 1 ] && [ "$WRITE" = 0 ] && { echo "plan-render: --check goes with --write (the read-only mode writes nothing anyway)" >&2; exit 2; }
PROJECT_DIR="$(cd "$PROJECT_DIR" && pwd)"
[ -n "$PLAN" ] || PLAN="$PROJECT_DIR/architecture/build-plan.md"
[ -f "$PLAN" ] || { echo "plan-render: no build plan at $PLAN (Stage 4, skills/brd-to-build-plan.md)" >&2; exit 2; }
BRD_FILES="$(discover_brds "$PROJECT_DIR")"
[ -n "$BRD_FILES" ] || { echo "plan-render: no *.brd.json under $PROJECT_DIR (bin/lib/discover-brds.sh paths)" >&2; exit 2; }
require_py

TMPD="$(mktemp -d "${TMPDIR:-/tmp}/plan-render.XXXXXX")" || exit 2
trap 'rm -rf "$TMPD"' EXIT
# _claims.sh reads the plan line by line and does not strip \r: a CRLF plan read as "no claims" (review of #962)
tr -d '\r' < "$PLAN" > "$TMPD/plan.lf.md"
mxtk_extract_claims_tsv "$TMPD/plan.lf.md" > "$TMPD/claims.tsv" 2> "$TMPD/claims-diag.tsv"
if [ -n "$KEEP" ]; then
  mkdir -p "$KEEP" && KEEP="$(cd "$KEEP" && pwd)"
  # the copies land at KEEP/<ledger path>: KEEP = the project would overwrite the real ledgers (review of #962)
  [ "$KEEP" = "$PROJECT_DIR" ] && { echo "plan-render: --keep must not be the project folder (the copies would overwrite its ledgers)" >&2; exit 2; }
fi
OUTD="${KEEP:-$TMPD/rendered}"; mkdir -p "$OUTD"

# MSYS converts only the first line of a multi-line env value, so each BRD path is converted alone.
NATIVE_BRDS="$(printf '%s\n' "$BRD_FILES" | while IFS= read -r _f; do [ -n "$_f" ] && native_path "$_f"; done)"
PROJECT_DIR="$(native_path "$PROJECT_DIR")" PLAN="$(native_path "$PLAN")" BRD_FILES="$NATIVE_BRDS" \
CLAIMS_TSV="$(native_path "$TMPD/claims.tsv")" CLAIMS_DIAG="$(native_path "$TMPD/claims-diag.tsv")" \
PAIRS="$(native_path "$TMPD/pairs.tsv")" OUTD="$(native_path "$OUTD")" \
WRITE="$WRITE" CHECK="$CHECK" "$PY" - <<'PY'
import json, os, re, sys

P = os.environ["PROJECT_DIR"]; PLAN = os.environ["PLAN"]; OUTD = os.environ["OUTD"]
WRITE = os.environ["WRITE"] == "1"; CHECK = os.environ["CHECK"] == "1"
rel = lambda p: os.path.relpath(p, P).replace(os.sep, "/")

def read(p):
    try:
        with open(p, encoding="utf-8") as f: return f.read().replace("\r\n", "\n")
    except FileNotFoundError: return None

# ---------------------------------------------------------------- BRDs
brds = []
for f in [l.strip() for l in os.environ["BRD_FILES"].splitlines() if l.strip()]:
    try: data = json.loads(read(f))
    except Exception as e: print("plan-render: %s is not valid JSON (%s)" % (f, e), file=sys.stderr); sys.exit(2)
    stem = os.path.basename(f)[:-len(".brd.json")]
    fpart = stem.split("-")[0]
    did = data.get("id") if isinstance(data, dict) and isinstance(data.get("id"), str) else None
    primary = fpart if re.match(r"^F\d+$", fpart) else (did or stem)
    # Leaves: the rule of bin/coverage-check.sh — every scalar (false/null included); an empty container is not.
    lv = []
    def walk(v, path):
        if isinstance(v, dict):
            for k in v: walk(v[k], path + [str(k)])
        elif isinstance(v, list):
            for i, x in enumerate(v): walk(x, path + [str(i)])
        else: lv.append("/" + "/".join(path))
    walk(data, [])
    brds.append(dict(file=f, primary=primary, ids={stem, fpart} | ({did} if did else set()), data=data, leaves=lv, leafset=set(lv)))

def brd_by_id(x):
    for b in brds:
        if x in b["ids"]: return b
    return None

def getpath(data, segs):
    v = data
    for s in segs:
        if isinstance(v, list):
            if not s.isdigit() or int(s) >= len(v): return None
            v = v[int(s)]
        elif isinstance(v, dict):
            if s not in v: return None
            v = v[s]
        else: return None
    return v

def label(el):
    if isinstance(el, dict):
        for k in ("id", "name", "title"):
            if isinstance(el.get(k), str) and el[k].strip():
                t = el[k].strip()
                if k == "id" and isinstance(el.get("title") or el.get("name"), str): t += " " + (el.get("title") or el.get("name"))
                return t
    if isinstance(el, str): return el[:60]
    return ""

# ---------------------------------------------------------------- markdown tables
def cells(line):
    s = line.strip()
    if not s.startswith("|"): return None
    out, cur, tick = [], "", False
    for ch in s[1:]:
        if ch == "`": tick = not tick
        if ch == "|" and not tick: out.append(cur.strip()); cur = ""
        else: cur += ch
    if cur.strip(): out.append(cur.strip())
    return out
clean = lambda c: re.sub(r"[`*]", "", c).strip()
is_sep = lambda cs: all(re.match(r"^:?-{2,}:?$", c.strip()) for c in cs if c.strip()) and any(c.strip() for c in cs)
norm_row = lambda r: str(int(r)) if r.isdigit() else r

# ---------------------------------------------------------------- plan rows
plan_lines = read(PLAN).splitlines()
rows, order, hdr, cols = {}, [], None, None
for ln in plan_lines:
    cs = cells(ln)
    if cs is None: hdr = None; continue
    if hdr is None:
        low = [clean(c).lower() for c in cs]
        if "kind" in low and low[0] in ("#", "id", "row", "nr", "no", "step"):
            cols = {"kind": low.index("kind")}
            for i, h in enumerate(low):
                if h.startswith("step") and "step" not in cols: cols["step"] = i
            hdr = ln
        continue
    if is_sep(cs): continue
    rid = clean(cs[0]); kind = clean(cs[cols["kind"]]) if cols["kind"] < len(cs) else ""
    if not rid or not re.match(r"^[A-Z][A-Z-]*$", kind): continue
    if rid not in rows: order.append(rid)
    rows[rid] = dict(id=rid, kind=kind, step=cs[cols["step"]] if "step" in cols and cols["step"] < len(cs) else "", claims=[])

def find_row(t):
    t = clean(t)
    if t.startswith("|"):
        cs = cells(t); t = clean(cs[0]) if cs else t
    t = re.sub(r"^(rows?|step)\s*[:#]?\s*", "", t, flags=re.I)
    m = re.match(r"[A-Za-z0-9][A-Za-z0-9._-]*", t)
    t = m.group(0) if m else t
    if t in rows: return t
    for r in order:
        if r.lower() == t.lower() or (r.isdigit() and t.isdigit() and int(r) == int(t)): return r
    return None

# ---------------------------------------------------------------- claims (project-bin/_claims.sh TSV)
claims, orphan, unresolved = [], [], []
for ln in open(os.environ["CLAIMS_TSV"], encoding="utf-8"):
    f = ln.rstrip("\n").split("\t")
    if len(f) < 8: continue
    rowtxt, ptr, cnt = f[3], f[4], (None if f[5] == "-" else int(f[5]))
    rid = find_row(rowtxt)
    c = dict(row=rid, rowtxt=rowtxt, ptr=ptr, count=cnt, brd=None, path=None, kind="", n=0, leaves=[], note="")
    if ptr.startswith("/"):
        if len(brds) == 1: c["brd"], c["path"] = brds[0], ptr
        else: c["note"] = "bare pointer with %d BRDs: prefix it with the BRD id" % len(brds)
    else:
        b = brd_by_id(ptr.split("/")[0])
        if b: c["brd"], c["path"] = b, "/" + ptr.split("/", 1)[1]
        else: c["note"] = "names no BRD of this project"
    if ".." in ptr: c["kind"], c["note"] = "range", "range: not expanded here, and coverage-check.sh reads it as one literal pointer"
    elif c["brd"]:
        p, lv = c["path"], c["brd"]["leaves"]
        if p.endswith("/*"):
            base = p[:-2]; c["leaves"] = [x for x in lv if x.startswith(base + "/")]; c["kind"] = "wildcard"
        elif "*" in p: c["kind"] = "malformed"
        elif p in c["brd"]["leafset"]: c["leaves"] = [p]; c["kind"] = "leaf"
        elif any(x.startswith(p + "/") for x in lv): c["kind"] = "container"; c["note"] = "a container is not a claim"
        else: c["kind"] = "phantom"
        c["n"] = len(c["leaves"])
        if c["kind"] == "wildcard" and not c["leaves"]: c["kind"] = "phantom"
    claims.append(c)
    if rid is None: orphan.append(c)
    else: rows[rid]["claims"].append(c)
    if c["brd"] is None: unresolved.append(c)

def elem_of(c):
    segs = [s for s in (c["path"].strip("/").split("/") if c["path"] else []) if s != "*"]
    return segs[:2] if len(segs) >= 2 else segs

# ---------------------------------------------------------------- blocks
BEG = "<!-- plan-render:ledger BEGIN"; END = "<!-- plan-render:ledger END -->"
def block(body):
    return "%s (bin/plan-render.sh prototype, #956; generated, edits inside are overwritten) -->\n%s%s\n" % (BEG, body, END)
def splice(text, blk, insert_at=None):
    i = text.find(BEG); j = text.find(END)
    if i >= 0 and j >= 0:
        j2 = j + len(END) + (1 if text[j + len(END):j + len(END) + 1] == "\n" else 0)
        return text[:i] + blk + text[j2:]
    if insert_at is None: return text + ("" if text.endswith("\n") else "\n") + "\n" + blk
    return text[:insert_at] + blk + text[insert_at:]

def marker_state(text):
    """none | ok | broken — broken unless exactly one BEGIN and one END, END after BEGIN (review of #962:
    a dangling BEGIN let a later run splice from it to a new END and delete hand rows)."""
    nb, ne = text.count(BEG), text.count(END)
    if nb == 0 and ne == 0: return "none"
    if nb == 1 and ne == 1 and text.find(BEG) < text.find(END): return "ok"
    return "broken"

def hand_tables(text):
    """Every hand 7-column `| pointer | …` table outside the markers — the engine reads each one as BUILDABLE
    (coverage-check.sh), so the compare and the rendered copy must too. Returns (spans, first line no, pairs)."""
    spans, first, pairs, pos = [], None, set(), 0
    while True:
        h = hand_table1(text, pos)
        if not h: break
        spans.append((h[0], h[1])); pairs |= h[3]; pos = h[1]
        if first is None: first = h[2]
    return (spans, first, pairs) if spans else None

def hand_table1(text, start_at=0):
    """(start, end, first line no, pairs) of a hand 7-column `| pointer | …` table outside the markers,
    plus a directly preceding BUILDABLE heading; None when there is none."""
    lines = text.splitlines(True); offs = [0]
    for l in lines: offs.append(offs[-1] + len(l))
    inblk = False
    for k, ln in enumerate(lines):
        if offs[k] < start_at: continue
        if BEG in ln: inblk = True
        if END in ln: inblk = False; continue
        if inblk: continue
        cs = cells(ln)
        if cs and len(cs) == 7 and clean(cs[0]).lower() == "pointer":
            e = k
            while e + 1 < len(lines) and lines[e + 1].strip().startswith("|"): e += 1
            s, p = k, k - 1
            while p >= 0 and not lines[p].strip(): p -= 1
            hd = lines[p].strip() if p >= 0 else ""
            if hd.startswith("#") and re.search(r"\bBUILDABLE\b", hd, re.I) and not re.search(r"NON-BUILDABLE", hd, re.I): s = p
            pairs = set()
            for l in lines[k + 1:e + 1]:
                c2 = cells(l)
                if not c2 or is_sep(c2): continue
                # pointer cell: backticks and **bold** off, but a wildcard `*` kept; the (N) count off
                ptr = re.sub(r"\s*\(\d+\)\s*$", "", c2[0].replace("`", "").replace("**", "")).strip()
                m = None
                for cc in c2[1:]:
                    m = re.search(r"\brows?\s*[:#]?\s*([A-Za-z0-9][A-Za-z0-9._-]*)", clean(cc), re.I)
                    if m: break
                rr = norm_row(m.group(1)) if m else None
                if rr is None:   # a cell that IS a non-numeric plan row id (`CR-02`); bare numbers are slices, not rows
                    rr = next((clean(cc) for cc in c2[1:] if clean(cc) in rows and not clean(cc).isdigit()), "?")
                pairs.add((ptr, rr))
            end = offs[e + 1]
            while end < len(text) and text[end] == "\n": end += 1
            return (offs[s], end, k + 1, pairs)
    return None

cell = lambda s: str(s).replace("|", "\\|").replace("\n", " ")

# ---------------------------------------------------------------- ledger targets (HAM routing)
per_brd = {}
mods = os.path.join(P, "architecture", "modules")
if os.path.isdir(mods):
    for m in sorted(os.listdir(mods)):
        d = os.path.join(mods, m, "coverage-ledger")
        if not os.path.isdir(d): continue
        for fn in sorted(os.listdir(d)):
            if not fn.endswith(".md"): continue
            b = brd_by_id(fn[:-3]) or brd_by_id(fn[:-3].split("-")[0])
            if b and b["primary"] not in per_brd: per_brd[b["primary"]] = os.path.join(d, fn)
proj_ledger = os.path.join(P, "architecture", "coverage-ledger.md")
# The canonical per-module and flat forms (skills/coverage-ledger.md "Where the ledger lives") are NOT routed by
# this prototype (the HAM source's own caveat). A project that has one is named, compared against nothing, and
# --write is refused, so a second ledger the gate would also measure is never created (review of #962).
unrouted = []
if os.path.isdir(mods):
    for m in sorted(os.listdir(mods)):
        for cand in (os.path.join(mods, m, "coverage-ledger.md"),):
            if os.path.isfile(cand): unrouted.append(cand)
    for fn in sorted(os.listdir(mods)):
        if fn.endswith("-coverage-ledger.md") and os.path.isfile(os.path.join(mods, fn)): unrouted.append(os.path.join(mods, fn))
targets = {}
for b in brds: targets.setdefault(per_brd.get(b["primary"], proj_ledger), []).append(b)

report, changed, refused = [], [], []
pairs_out = open(os.environ["PAIRS"], "w", encoding="utf-8", newline="\n")
broken = []
for path in sorted(targets):
    tb = targets[path]
    summary, gen_pairs = [], set()
    for b in tb:
        cl = [c for c in claims if c["brd"] is b]
        exact, wild = set(), set()
        for c in cl: (wild if c["kind"] == "wildcard" else exact).update(c["leaves"])
        nclaimed = len(exact | wild)
        bad = [c for c in cl if c["kind"] in ("phantom", "container", "malformed")]
        mism = [c for c in cl if c["kind"] == "wildcard" and c["count"] is not None and c["count"] != c["n"]]
        summary.append("%s: %d leaves · %d claimed by %d claim(s) · **%d by an exact pointer, %d only through %d wildcard(s)** · "
                       "%d claimed by no row%s%s" % (b["primary"], len(b["leaves"]), nclaimed, len(cl), len(exact), len(wild - exact),
                       sum(1 for c in cl if c["kind"] == "wildcard"), len(b["leaves"]) - nclaimed,
                       " · %d bad claim(s): %s" % (len(bad), ", ".join("%s (%s)" % (c["ptr"], c["kind"]) for c in bad[:5])) if bad else "",
                       " · %d count mismatch(es): %s" % (len(mism), ", ".join("%s declared %d, actual %d" % (c["ptr"], c["count"], c["n"]) for c in mism[:5])) if mism else ""))
    body = "## BUILDABLE (generated from %s `claims:`)\n\n" % rel(PLAN) + "\n".join("- " + l for l in summary) + "\n\n"
    body += "| pointer | type | title | slice | writeMode | acceptance | status |\n|---|---|---|---|---|---|---|\n"
    for c in claims:
        if c["brd"] not in tb: continue
        e = elem_of(c); el = getpath(c["brd"]["data"], e) if e else None
        typ = {"wildcard": "WILDCARD %d leaves" % c["n"], "leaf": "leaf"}.get(c["kind"], c["kind"].upper())
        r = rows.get(c["row"]) if c["row"] else None
        sm = re.search(r"scripts/[A-Za-z0-9_./-]+", r["step"]) if r else None
        body += "| `%s` | %s | %s | %s | %s | - | CLAIMED |\n" % (
            cell(c["ptr"] + (" (%d)" % c["count"] if c["count"] is not None else "")), typ, cell((label(el) or (e[0] if e else ""))[:70]),
            cell("row " + c["row"] if c["row"] else "no row: " + c["rowtxt"][:30]), cell(sm.group(0) if sm else "-"))
        ptr_local = "/" + c["ptr"].split("/", 1)[1] if not c["ptr"].startswith("/") and len(tb) == 1 and "/" in c["ptr"] else c["ptr"]
        gen_pairs.add((ptr_local, norm_row(c["row"]) if c["row"] else "?"))
        gen_pairs.add((c["ptr"], norm_row(c["row"]) if c["row"] else "?"))
    blk = block(body)
    text = read(path)
    if text is not None and marker_state(text) == "broken":
        broken.append(rel(path)); report.append((rel(path), summary, "")); continue
    h = hand_tables(text) if text is not None else None
    # compare: how much of the hand Table 1 rows the plan's claims reproduce (recall only: generated pairs the hand
    # tables lack are not counted)
    cmp = ""
    if h:
        hp = h[2]; hit = {x for x in hp if x in gen_pairs}
        miss = sorted(hp - hit)
        cmp = "compare: %d of %d hand (pointer, row) pair(s) reproduced (%d table(s))%s" % (len(hit), len(hp), len(h[0]),
              "; not reproduced: " + ", ".join("%s @ row %s" % m for m in miss[:5]) + (" …" if len(miss) > 5 else "") if miss else "")
        if not claims: cmp += " — not comparable: the plan has no claims:, so the hand table is not a join of the plan"
    # the rendered copy the engine judges: every hand Table 1 removed, the generated block where the first one was
    if text is None:
        rendered = "# Coverage ledger\n\n" + blk + "\n## NON-BUILDABLE\n\n| pointer | category | reason |\n|---|---|---|\n"
    elif h:
        t2 = text
        for a, z in reversed(h[0]): t2 = t2[:a] + t2[z:]
        rendered = splice(t2, blk + "\n", insert_at=h[0][0][0]) if BEG not in t2 else splice(t2, blk)
    elif BEG in text:
        rendered = splice(text, blk)   # in place: re-running with unchanged inputs changes nothing
    else:
        nb = re.search(r"^#+\s*NON-BUILDABLE", text, re.M | re.I)
        rendered = splice(text, blk + "\n" if nb else blk, insert_at=nb.start() if nb else None)
    copy = os.path.join(OUTD, rel(path)); os.makedirs(os.path.dirname(copy), exist_ok=True)
    with open(copy, "w", encoding="utf-8", newline="\n") as f: f.write(rendered)
    for b in tb: pairs_out.write("%s\t%s\t%s\n" % (copy, b["file"], rel(path)))
    if WRITE:
        if h:
            refused.append("%s: %d hand Table 1 table(s), the first at line %d, outside the markers — not overwritten (replace them by review, then --write)" % (rel(path), len(h[0]), h[1]))
        elif unrouted:
            refused.append("%s: not written — this project keeps a ledger in a form the prototype does not route (%s); a second ledger would be measured too" % (rel(path), ", ".join(rel(u) for u in unrouted[:3])))
        elif rendered != text:
            changed.append(rel(path))
            if not CHECK:
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with open(path, "w", encoding="utf-8", newline="\n") as f: f.write(rendered)
    report.append((rel(path), summary, cmp))
pairs_out.close()

nb = sum(1 for r in rows.values() if r["kind"] == "BUILD")
nocl = [rid for rid in order if rows[rid]["kind"] == "BUILD" and not rows[rid]["claims"]]
print("plan-render (prototype, #956): %s" % P)
print("  plan: %s · %d rows (%d BUILD) · %d claim pointer(s) on %d row(s)" % (rel(PLAN), len(rows), nb, len(claims), sum(1 for r in rows.values() if r["claims"])))
if nocl: print("  BUILD rows with no claims: %d of %d (%s)" % (len(nocl), nb, ", ".join(nocl[:20]) + (" …" if len(nocl) > 20 else "")))
if orphan: print("  claims under no plan row: %d (first: %s)" % (len(orphan), orphan[0]["rowtxt"][:50]))
if unresolved: print("  claims with no BRD: %d (%s)" % (len(unresolved), "; ".join("%s: %s" % (c["ptr"], c["note"]) for c in unresolved[:3])))
diag = [l for l in open(os.environ["CLAIMS_DIAG"], encoding="utf-8") if l.strip()]
if diag: print("  claims lines not read: %d (project-bin/_claims.sh diagnostics)" % len(diag))
for path, summary, cmp in report:
    print("  ledger %s" % path)
    for s in summary: print("    " + s.replace("**", ""))
    if cmp: print("    " + cmp)
for u in unrouted: print("  ledger %s: NOT ROUTED — the per-module canonical/flat ledger form is not handled by this prototype; compared nothing" % rel(u))
for r in refused: print("  refused: " + r)
for b in broken: print("  refused: %s has broken plan-render markers (need exactly one BEGIN and one END, END after BEGIN) — nothing rendered or written for it" % b)
if broken: sys.exit(2)
if WRITE:
    if CHECK:
        print("  --check: %s" % ("would change: " + ", ".join(changed) if changed else "up to date"))
        sys.exit(1 if changed else 0)
    print("  written: %s" % (", ".join(changed) if changed else "nothing (up to date)"))
else:
    print("  read-only: nothing written in the project (--write is for the #956 A/B tool arm)")
PY
rc=$?
[ "$rc" = 0 ] || exit "$rc"
[ "$CHECK" = 1 ] && exit 0

# The verdict is the engine's: bin/coverage-check.sh on each rendered copy, per BRD.
while IFS="$(printf '\t')" read -r copy brd led; do
  [ -n "$copy" ] || continue
  out="$(bash "$HERE/coverage-check.sh" --summary "$brd" "$copy" 2>&1)"
  printf '  engine %s on rendered %s: %s\n' "$(basename "$brd")" "$led" \
    "$(printf '%s\n' "$out" | awk '/^  [A-Za-z-]+: *[0-9]/ { gsub(/^  /, ""); gsub(/: */, " "); printf "%s · ", $0 }' | sed 's/ · $//')"
done < "$TMPD/pairs.tsv"
[ -n "$KEEP" ] && printf '  rendered copies kept under %s\n' "$KEEP"
exit 0
