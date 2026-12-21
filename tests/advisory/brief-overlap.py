#!/usr/bin/env python3
"""brief-overlap.py — how much of a project's module briefs restates other artifacts (#952, #957).

    python3 tests/advisory/brief-overlap.py <project-root> [--threshold 0.6] [--n 5] [--tsv]

MEASUREMENT ONLY. Advisory, never a gate; nothing in bin/ or a project calls it. It produces the
numbers the #952 A/B (slim vs full brief) and the #957 measurement (does the brief's domain text
repeat definition.md) ask for, the same way on every project.

WHAT IT READS (each found the way the gate finds it):
  briefs      architecture/modules/<M>/module-brief.md, architecture/modules/<M>-brief.md, and
              `## Module brief — <M>` sections of architecture/build-plan.md (the three forms
              gate-check.sh stage4_briefs_missing accepts; heading regex kept equal to it).
  references  the rest of build-plan.md (brief sections cut out), design/interaction-model.md,
              architecture/blueprint.md, architecture/modules/<M>/definition.md (every module),
              journeys/*.journey.json (steps' names and text; journeys/ only — a configured
              JOURNEY_DIR elsewhere is not read, so restated text is undercounted there), and
              BRDs (*.brd.json) in the three knowledge-base paths of bin/lib/discover-brds.sh.
              Each also probed under analysis/*/ (the two-tree layout).

WHAT IT COUNTS, per brief section (a markdown heading below the brief's own):
  words       whitespace-split words.
  restated    words in paragraphs whose word-<n>-gram containment in ONE reference reaches the
              threshold (default 5-grams, 0.6 — the #957 bar). Containment = share of the
              paragraph's n-grams that occur in that reference. The best reference is named.
  Paragraphs shorter than n words cannot be judged and count as unique (a conservative bias:
  the restated share is a floor). Tables count row by row, as paragraphs.

OUTPUT: one line per brief with words, restated words and share, then the plan's word count and
the brief/plan ratio, then per-section rows. --tsv prints machine rows instead:
  brief<TAB>section<TAB>words<TAB>restated_words<TAB>best_reference<TAB>best_containment
Exit 0, or 2 when the project has no brief at all (an absent number, never 0%).
"""
import argparse, glob, json, os, re, sys

BRIEF_HEAD = re.compile(r"^#+[ \t]+Module brief[ \t]+(?:—|–|-|:)[ \t]*([A-Za-z0-9_]+)", re.M)
HEAD = re.compile(r"^(#+)[ \t]+(.*)$")
WORD = re.compile(r"[A-Za-z0-9_]+")


def read(p):
    try:
        with open(p, encoding="utf-8", errors="replace") as f:
            return f.read().replace("\r", "")
    except OSError:
        return ""


def bases(root):
    return [root] + sorted(d for d in glob.glob(os.path.join(root, "analysis", "*")) if os.path.isdir(d))


def words(t):
    return WORD.findall(t.lower())


def grams(ws, n):
    return {tuple(ws[i:i + n]) for i in range(len(ws) - n + 1)}


def paragraphs(text):
    """Blank-line separated blocks; table rows and list items are their own paragraphs."""
    out, cur = [], []
    for line in text.split("\n"):
        s = line.strip()
        if not s or HEAD.match(s):
            if cur: out.append(" ".join(cur)); cur = []
            continue
        if s.startswith("|") or re.match(r"^([-*+]|\d+[.)])\s", s):
            if cur: out.append(" ".join(cur)); cur = []
            if not re.match(r"^\|[\s:|-]+\|?$", s): out.append(s)
            continue
        cur.append(s)
    if cur: out.append(" ".join(cur))
    return out


def split_plan(plan):
    """(brief sections {module: text}, plan text with those sections cut out)."""
    lines = plan.split("\n"); briefs = {}; rest = []; cur = None; level = 0
    for line in lines:
        h = HEAD.match(line)
        if h:
            m = BRIEF_HEAD.match(line)
            if m:
                cur = m.group(1); level = len(h.group(1)); briefs[cur] = ""; continue
            if cur and len(h.group(1)) <= level: cur = None
        if cur: briefs[cur] += line + "\n"
        else: rest.append(line)
    return briefs, "\n".join(rest)


def sections(text):
    """[(heading, body)] — text before the first heading is '(preamble)'."""
    out = [["(preamble)", ""]]
    for line in text.split("\n"):
        h = HEAD.match(line)
        if h and not BRIEF_HEAD.match(line): out.append([h.group(2).strip(), ""]); continue
        out[-1][1] += line + "\n"
    return [(h, b) for h, b in out if any(words(p) for p in paragraphs(b))]


def journey_text(p):
    try: j = json.loads(read(p))
    except ValueError: return ""
    parts = [str(j.get("title", ""))]
    for s in j.get("steps", []) or []:
        if isinstance(s, dict): parts.append(json.dumps(s, ensure_ascii=False))
    return "\n".join(parts)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("root"); ap.add_argument("--threshold", type=float, default=0.6)
    ap.add_argument("--n", type=int, default=5); ap.add_argument("--tsv", action="store_true")
    a = ap.parse_args(); root = os.path.abspath(a.root)

    briefs, refs, plan_words = {}, {}, 0
    for b in bases(root):
        arch = os.path.join(b, "architecture")
        for f in sorted(glob.glob(os.path.join(arch, "modules", "*", "module-brief.md"))):
            briefs[os.path.relpath(f, root)] = read(f)
        for f in sorted(glob.glob(os.path.join(arch, "modules", "*-brief.md"))):
            briefs[os.path.relpath(f, root)] = read(f)
        plan = read(os.path.join(arch, "build-plan.md"))
        if plan:
            sec, rest = split_plan(plan)
            for m, t in sec.items(): briefs["%s#Module brief — %s" % (os.path.relpath(os.path.join(arch, "build-plan.md"), root), m)] = t
            refs[os.path.relpath(os.path.join(arch, "build-plan.md"), root) + " (outside brief sections)"] = rest
            plan_words += len(words(rest))
        for name in ("blueprint.md",):
            t = read(os.path.join(arch, name))
            if t: refs[os.path.relpath(os.path.join(arch, name), root)] = t
        for f in sorted(glob.glob(os.path.join(arch, "modules", "*", "definition.md"))):
            refs[os.path.relpath(f, root)] = read(f)
        t = read(os.path.join(b, "design", "interaction-model.md"))
        if t: refs[os.path.relpath(os.path.join(b, "design", "interaction-model.md"), root)] = t
        for f in sorted(glob.glob(os.path.join(b, "journeys", "*.journey.json"))):
            refs[os.path.relpath(f, root)] = journey_text(f)

    # BRDs: the three knowledge-base paths of bin/lib/discover-brds.sh discover_kbs, *.brd.json
    # only — the same files every bin/ reader sees (review of #961).
    for kb in sorted(glob.glob(os.path.join(root, "analysis", "*", "knowledge-base"))) + \
              [os.path.join(root, "analysis", "knowledge-base"), os.path.join(root, "knowledge-base")]:
        for f in sorted(glob.glob(os.path.join(kb, "brd", "*.brd.json"))):
            refs[os.path.relpath(f, root)] = read(f)

    if not briefs:
        print("brief-overlap: NOT MEASURED — no module brief found (file or plan section) under %s" % root)
        return 2
    ref_grams = {k: grams(words(v), a.n) for k, v in refs.items() if v}

    tsv = []; tot_w = tot_r = 0; summary = []
    for bname, text in briefs.items():
        bw = br = 0
        for head, body in sections(text):
            sw = sr = 0; best_ref, best_c = "", 0.0
            for p in paragraphs(body):
                ws = words(p); sw += len(ws)
                g = grams(ws, a.n)
                if not g: continue
                c, r = max(((len(g & rg) / len(g), k) for k, rg in ref_grams.items()), default=(0.0, ""))
                if c > best_c: best_c, best_ref = c, r
                if c >= a.threshold: sr += len(ws)
            tsv.append((bname, head, sw, sr, best_ref or "-", round(best_c, 2)))
            bw += sw; br += sr
        summary.append((bname, bw, br)); tot_w += bw; tot_r += br

    if a.tsv:
        print("brief\tsection\twords\trestated_words\tbest_reference\tbest_containment")
        for r in tsv: print("\t".join(str(x) for x in r))
        return 0
    print("brief-overlap (%d-grams, containment >= %.2f): %d brief(s), %d words, %d restated (%d%%); plan outside briefs %d words; brief/plan %s"
          % (a.n, a.threshold, len(briefs), tot_w, tot_r, round(100 * tot_r / tot_w) if tot_w else 0, plan_words,
             ("%.1fx" % (tot_w / plan_words)) if plan_words else "n/a (no plan)"))
    for b, w, r in summary:
        print("  %-60s %6d words  %6d restated (%d%%)" % (b, w, r, round(100 * r / w) if w else 0))
    print("  per section (words / restated / best reference @ containment):")
    for b, h, w, r, ref, c in tsv:
        print("    %s :: %s — %d / %d / %s @ %.2f" % (os.path.basename(b.split("#")[0]) + ("#" + b.split("#")[1] if "#" in b else ""), h, w, r, ref, c))
    return 0


if __name__ == "__main__":
    sys.exit(main())
