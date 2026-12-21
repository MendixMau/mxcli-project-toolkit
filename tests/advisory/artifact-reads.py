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
  Grep/Glob   input.path or input.glob matches                → kind "search"
              input.pattern matches (searching FOR the name)  → kind "name-search", not a read
  Bash        input.command contains a match AND a reading verb
              (cat, sed -n, head, tail, less, grep, awk, jq, python…open)  → kind "shell";
              a grep/rg whose match sits inside quotes (the search term)  → "name-search";
              a heredoc body fed to cat > / tee (text being written)     → "mention";
              a heredoc body fed to an interpreter is judged as a script.
              Backslash paths (Windows transcripts) are normalised to / first.
              Every distinct match in a call counts (A/definition.md and B/definition.md are two).
Writes (Write, Edit, `>` into the file, and a shell command that also edits in place: sed -i, tee,
Python open(…,'w')) are counted apart as "write" and never as reads — a heuristic that leans
towards "write", the safe side for "is it ever read".
Each tool_use id is counted once (the harness repeats records per streamed block).

CUT-OFF. --after-stage N starts counting at the FIRST tool_result anywhere in the input whose text
has a gate-check.sh stage line with status PASS (`Stage N (title): PASS` or `Stage N: PASS`). The
cut-off is one timestamp over ALL inputs: measure one project per run; --after takes an ISO time instead.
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


HEREDOC = re.compile(r"<<-?\s*['\"]?([A-Za-z_][A-Za-z0-9_]*)['\"]?")
INTERP = re.compile(r"(^|[\s;|&(])(python3?|node|bash|sh|ruby|perl)\b[^\n<]*<<")


def split_heredocs(cmd):
    """(head, [(feeder_line, body)]) — the command with heredoc bodies cut out, and each body
    with the line that feeds it. A body fed to `cat > f` / `tee` is text being WRITTEN (a PR body
    naming the artifact is not a read of it, review of #961); a body fed to an interpreter is a
    script and is judged as one."""
    lines = cmd.split("\n"); head, bodies, i = [], [], 0
    while i < len(lines):
        line = lines[i]; head.append(line); m = HEREDOC.search(line); i += 1
        if not m: continue
        body = []
        while i < len(lines) and lines[i].strip() != m.group(1):
            body.append(lines[i]); i += 1
        i += 1   # the delimiter line
        bodies.append((line, "\n".join(body)))
    return "\n".join(head), bodies




def separators(text):
    """[(start, end)] of the shell command separators | ; && || and newline in text, skipping any
    inside '…' or "…" and a backslash-escaped one (grep 'a\\|b' is one command, re-review of #961)."""
    out, i, q = [], 0, None
    while i < len(text):
        ch = text[i]
        if q:
            if ch == "\\" and q == '"': i += 2; continue
            if ch == q: q = None
            i += 1; continue
        if ch == "\\": i += 2; continue
        if ch in "'\"": q = ch; i += 1; continue
        if text.startswith("&&", i) or text.startswith("||", i): out.append((i, i + 2)); i += 2; continue
        if ch in "|;\n": out.append((i, i + 1))
        i += 1
    return out


def segment_of(text, start):
    """(segment, offset of start inside it): the one shell command (split on unquoted | ; && ||
    and newlines) that holds position start, leading blanks stripped."""
    seg_start, seg_end = 0, len(text)
    for a, b in separators(text):
        if b <= start: seg_start = b
        elif a >= start: seg_end = a; break
    seg = text[seg_start:seg_end]
    lead = len(seg) - len(seg.lstrip())
    return seg.lstrip(), start - seg_start - lead


def is_search_term(text, start):
    """Is the match at `start` the SEARCH TERM of a grep/rg command — its own command segment
    starts with grep/rg/egrep/fgrep, and the match is that command's first non-option argument
    (quoted or not)? A path piped into grep, or a pathspec after a multi-line commit message, is
    not (re-review of #961)."""
    seg, off = segment_of(text, start)
    w = re.match(r"(grep|rg|egrep|fgrep)\b", seg)
    if not w: return False
    # walk the arguments after the command word; skip options (and -e/-f's value? -e IS the term)
    pos = w.end()
    for t in re.finditer(r"'[^']*'|\"[^\"]*\"|\S+", seg[pos:]):
        tok = t.group(0); a, b = pos + t.start(), pos + t.end()
        if tok.startswith("-") and tok not in ("-e", "--regexp"):
            continue
        if tok in ("-e", "--regexp"):
            continue   # the next token is the term
        return a <= off < b
    return False


def classify(name, inp, pats):
    """[(kind, matched name)] for one tool call — every distinct match, not only the first."""
    out = []
    def hits(hay, kind, raw=False):
        if not raw: hay = hay.replace("\\", "/")   # Windows transcripts record C:\\…\\definition.md (review of #961)
        for p in pats:
            for m in sorted({m.group(0): m for m in p.finditer(hay)}.values(), key=lambda m: m.start()):
                out.append((kind(hay, m) if callable(kind) else kind, m.group(0)))
    if name == "Read": hits(str(inp.get("file_path", "")), "read")
    elif name in ("Grep", "Glob"):
        hits(" ".join(str(inp.get(k, "")) for k in ("path", "glob")), "search")
        hits(str(inp.get("pattern", "")), "name-search", raw=True)   # a regex: \\. is not a path separator   # searching FOR the name reads nothing
    elif name in ("Write", "Edit", "MultiEdit", "NotebookEdit"): hits(str(inp.get("file_path", "")), "write")
    elif name == "Bash":
        head, bodies = split_heredocs(str(inp.get("command", "")))
        def shell_kind(hay, m):
            # judged by the match's OWN command segment, not the whole command line: a pathspec
            # in `git commit -- f` after an unrelated `grep` elsewhere is not a read
            seg, _ = segment_of(hay, m.start())
            if re.search(r">\s*\S*" + re.escape(m.group(0)), hay) or SHELL_WRITE.search(seg): return "write"
            if is_search_term(hay, m.start()): return "name-search"
            return "shell" if READ_VERB.match(" " + seg) else "shell-other"
        hits(head, shell_kind)
        for feeder, body in bodies:
            if INTERP.search(feeder):
                hits(body, lambda hay, m: "write" if SHELL_WRITE.search(hay) else "shell")
            else:
                hits(body, "mention")   # text written into another file (cat > f <<EOF, tee)
    seen, uniq = set(), []
    for k, n in out:
        if (k, n) not in seen: seen.add((k, n)); uniq.append((k, n))
    return uniq


def files_of(args):
    out = []
    for a in args:
        if os.path.isfile(a): out.append(a)
        elif os.path.isdir(a): out += sorted(glob.glob(os.path.join(a, "**", "*.jsonl"), recursive=True))
    return out


def role_of(path):
    if "/subagents/" not in path.replace("\\", "/"): return "lead"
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
        # gate-check.sh prints "Stage N (title): STATUS — note" and "Stage N: STATUS — note"; only
        # a STATUS of PASS counts — a FAIL whose note mentions PASS does not (review of #961).
        stage_pass = re.compile(r"^\s*Stage %s(\s*\([^)]*\))?:\s*PASS\b" % re.escape(a.after_stage), re.M)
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
                for k, fn in classify(c.get("name"), c.get("input") or {}, pats):
                    target = before if (cut and ts < cut and k != "write") else counts
                    target[(role, k, fn)] += 1

    if a.tsv:
        sys.stderr.write("artifact-reads: cut-off: %s\n" % cut_src)   # never silent, even in TSV (review of #961)
        print("role\tkind\tfile\tcount")
        for (role, k, fn), n in sorted(counts.items()): print("%s\t%s\t%s\t%d" % (role, k, fn, n))
        return 0
    print("artifact-reads: %d transcript file(s); patterns: %s; cut-off: %s" % (len(fs), ", ".join(p.pattern for p in pats), cut_src))
    by = collections.defaultdict(lambda: collections.Counter()); files = collections.defaultdict(set)
    for (role, k, fn), n in counts.items(): by[role][k] += n; files[role].add(fn)
    if not by: print("  no matching tool call after the cut-off")
    for role in sorted(by):
        c = by[role]
        print("  %-16s read %d · search %d · shell read %d · write %d · other shell %d · name-search %d · mention %d — %d distinct file(s)"
              % (role, c["read"], c["search"], c["shell"], c["write"], c["shell-other"], c["name-search"], c["mention"], len(files[role])))
    if before: print("  (before the cut-off, not counted above: %d read-kind call(s))" % sum(before.values()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
