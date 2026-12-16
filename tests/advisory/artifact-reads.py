#!/usr/bin/env python3
"""artifact-reads.py — is an artifact ever READ after it is written? Counted from transcripts (#957).

    python3 tests/advisory/artifact-reads.py <transcript-dir-or-jsonl>... \
        [--pattern 'architecture/modules/[^/]+/definition\\.md' --pattern 'module-design\\.html'] \
        [--after-stage 3 | --after 2026-12-01T00:00:00Z] [--tsv]

MEASUREMENT ONLY. Advisory, never a gate. It answers #957's question ("are definition.md and
module-design.html read after the Stage 3 gate, and by which role?") and works for any artifact:
pass --pattern (a Python regex over the path) once per artifact; the default is the #957 pair.

INPUT. Claude Code transcripts: `~/.claude/projects/<slug>/<session>.jsonl` for the lead and
`<slug>/<session>/subagents/agent-<id>.jsonl` for Agent-tool workers, each worker's role in the
sibling `agent-<id>.meta.json` (`agentType`: ba-agent, mdl-agent, … as the toolkit's agent stubs
name them; record shapes captured from a real 2026-12-16 session, see
tests/advisory/fixtures/artifact-reads/CAPTURE.md). Pass a slug directory (every session and
worker under it), a session directory, or single .jsonl files. The token-burn.sh header documents
the same tree; only Claude Code writes it — other agents leave no transcript, and this prints
NOT AVAILABLE rather than 0.

WHAT IS A READ. An assistant `tool_use` block that names a matching path:
  Read        input.file_path matches                         → kind "read"
  Grep/Glob   input.path or input.glob/pattern matches        → kind "search"
  Bash        input.command contains a match AND a reading verb
              (cat, sed -n, head, tail, less, grep, awk, jq, python…open)  → kind "shell"
Writes (Write, Edit, `>` into the file, and a shell command that also edits in place: sed -i, tee,
Python open(…,'w')) are counted apart as "write" and never as reads — a heuristic that leans
towards "write", the safe side for "is it ever read".
Each tool_use id is counted once (the harness repeats records per streamed block).

CUT-OFF. --after-stage N starts counting at the FIRST tool_result anywhere in the input whose text
has a line `Stage N … PASS` (the gate-check.sh stage line); --after takes an ISO time instead.
Without either, everything is counted and the header says so. If --after-stage finds no such
line it says so and counts nothing as "after" — an absent cut-off is never silently "the start".

OUTPUT: per artifact match, per role: reads/searches/shell reads after the cut-off, writes, and the
distinct files touched. --tsv prints: role<TAB>kind<TAB>file<TAB>count
Exit 0, or 2 when no transcript was found.
"""
import argparse, collections, glob, json, os, re, sys

DEFAULT = [r"architecture/modules/[^/\s\"']+/definition\.md", r"module-design\.html"]
# A shell command that names the file and also edits in place (sed -i, tee, a Python open(…, 'w'),
# the patchers agents write) is counted as a write, never a read — over-counting writes is the
# safe side for a "nobody reads it" question.
SHELL_WRITE = re.compile(r"\bsed\s+-i|\btee\b|open\([^)]*,\s*['\"][wa]['\"]")
READ_VERB = re.compile(r"(^|[\s;|&(])(cat|sed|head|tail|less|more|grep|rg|awk|jq|bat|wc|python3?|node)\b")


def files_of(args):
    out = []
    for a in args:
        if os.path.isfile(a): out.append(a)
        elif os.path.isdir(a): out += sorted(glob.glob(os.path.join(a, "**", "*.jsonl"), recursive=True))
    return out


def role_of(path):
    if os.sep + "subagents" + os.sep not in path: return "lead"
    meta = re.sub(r"\.jsonl$", ".meta.json", path)
    try:
        with open(meta, encoding="utf-8") as f: return json.load(f).get("agentType") or "subagent"
    except (OSError, ValueError):
        return "subagent"


def records(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            try: yield json.loads(line)
            except ValueError: continue


def text_of(content):
    if isinstance(content, str): return content
    out = []
    for c in content or []:
        if isinstance(c, dict):
            if c.get("type") == "text": out.append(c.get("text", ""))
            elif c.get("type") == "tool_result": out.append(text_of(c.get("content")))
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("inputs", nargs="+"); ap.add_argument("--pattern", action="append")
    ap.add_argument("--after-stage"); ap.add_argument("--after"); ap.add_argument("--tsv", action="store_true")
    a = ap.parse_args()
    pats = [re.compile(p) for p in (a.pattern or DEFAULT)]
    fs = files_of(a.inputs)
    if not fs:
        print("artifact-reads: NOT AVAILABLE — no .jsonl transcript under %s" % " ".join(a.inputs)); return 2

    cut, cut_src = None, "none (every record counted)"
    if a.after: cut, cut_src = a.after, "--after %s" % a.after
    elif a.after_stage:
        stage_pass = re.compile(r"^\s*Stage %s\b.*\bPASS\b" % re.escape(a.after_stage), re.M)
        hits = []
        for f in fs:
            for r in records(f):
                if r.get("type") == "user" and stage_pass.search(text_of((r.get("message") or {}).get("content"))):
                    hits.append(r.get("timestamp") or "")
        hits = sorted(h for h in hits if h)
        if hits: cut, cut_src = hits[0], "first 'Stage %s … PASS' tool result at %s" % (a.after_stage, hits[0])
        else: cut, cut_src = "9999", "NO 'Stage %s … PASS' line found — nothing counted as after the gate" % a.after_stage

    counts = collections.Counter(); seen = set(); before = collections.Counter()
    for f in fs:
        role = role_of(f)
        for r in records(f):
            if r.get("type") != "assistant": continue
            ts = r.get("timestamp") or ""
            for c in (r.get("message") or {}).get("content") or []:
                if not isinstance(c, dict) or c.get("type") != "tool_use": continue
                if c.get("id") in seen: continue
                seen.add(c.get("id"))
                name, inp = c.get("name"), c.get("input") or {}
                if name == "Read": hay, kind = str(inp.get("file_path", "")), "read"
                elif name in ("Grep", "Glob"): hay, kind = " ".join(str(inp.get(k, "")) for k in ("path", "glob", "pattern")), "search"
                elif name in ("Write", "Edit", "MultiEdit", "NotebookEdit"): hay, kind = str(inp.get("file_path", "")), "write"
                elif name == "Bash":
                    hay = str(inp.get("command", ""))
                    kind = "shell" if READ_VERB.search(hay) else "shell-other"
                else: continue
                for p in pats:
                    for m in p.finditer(hay):
                        k = kind
                        if kind.startswith("shell") and (re.search(r">\s*\S*" + re.escape(m.group(0)), hay)
                                                         or SHELL_WRITE.search(hay)): k = "write"
                        target = before if (cut and ts < cut and k != "write") else counts
                        target[(role, k, m.group(0))] += 1
                        break

    if a.tsv:
        print("role\tkind\tfile\tcount")
        for (role, k, fn), n in sorted(counts.items()): print("%s\t%s\t%s\t%d" % (role, k, fn, n))
        return 0
    print("artifact-reads: %d transcript file(s); patterns: %s; cut-off: %s" % (len(fs), ", ".join(p.pattern for p in pats), cut_src))
    by = collections.defaultdict(lambda: collections.Counter()); files = collections.defaultdict(set)
    for (role, k, fn), n in counts.items(): by[role][k] += n; files[role].add(fn)
    if not by: print("  no matching tool call after the cut-off")
    for role in sorted(by):
        c = by[role]
        print("  %-16s read %d · search %d · shell read %d · write %d · other shell %d — %d distinct file(s)"
              % (role, c["read"], c["search"], c["shell"], c["write"], c["shell-other"], len(files[role])))
    if before: print("  (before the cut-off, not counted above: %d read-kind call(s))" % sum(before.values()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
