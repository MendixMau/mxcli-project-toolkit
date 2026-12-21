# artifact-reads fixture — provenance

Verbatim records captured on 2026-12-16 from one real Claude Code session that worked on this
toolkit (the session that wrote `tests/advisory/artifact-reads.py`):

- `s-1.jsonl` — the lead transcript's `assistant` records (7 records) whose content is only
  `tool_use` blocks and whose command or path names `artifact-manifest.tsv`.
- `s-1/subagents/agent-r1.jsonl` — the first 3 such records (naming `artifact-manifest.tsv` or
  `artifact-check.sh`) from an Agent-tool worker of that session, and `agent-r1.meta.json`, which is
  that worker's own meta file, copied unedited (`agentType: general-purpose`).

The records are whole lines, selected by `jq` and never edited. The only change is the file names
(`<session>.jsonl` → `s-1.jsonl`, `agent-<id>` → `agent-r1`). No text or user records were kept, so
no prompt content is included.

Expected output (re-asserted after the #961 review; each record was classified by hand):

    python3 tests/advisory/artifact-reads.py tests/advisory/fixtures/artifact-reads \
        --pattern 'artifact-manifest\.tsv' --tsv
    role             kind         file                   count
    general-purpose  shell        artifact-manifest.tsv  1
    lead             mention      artifact-manifest.tsv  1   (05:32:09: cat > pr950.md <<EOF, a PR body naming the file)
    lead             name-search  artifact-manifest.tsv  1   (05:30:41: grep -rln 'artifact-manifest.tsv' …, the search term)
    lead             shell        artifact-manifest.tsv  4   (sed -n / grep -n on the file, incl. the commands after the patchers)
    lead             shell-other  artifact-manifest.tsv  1   (05:31:31: the pathspec of git commit -- … after a multi-line message)
    lead             write        artifact-manifest.tsv  2   (Python heredoc patchers: open(p,'w'))

The first version counted the 05:32:09 PR body as a read and the grep search terms as reads. The
review of #961 caught both. Its re-review caught a third case: quotes were judged across the whole
line, so the 05:31:31 commit pathspec read as a search term. Shell matches are now judged by their
own command segment.

With `--after-stage 3`, the output (on stderr in TSV mode) says "NO 'Stage 3 … PASS' line found",
because the capture holds no gate output. An absent cut-off is never treated as the start.

Shell-splitting probes. These are synthetic commands, kept here as the expected classification
(default patterns):

    grep -n 'Entity\|Assoc' architecture/modules/G/definition.md   -> shell (a quoted \| is not a pipe)
    sed -n 1,5p "architecture/modules/A/definition.md" | grep -c X -> shell
    grep -rn 'module-design.html' skills/                           -> name-search
    git commit -m "x<newline>y" -- architecture/modules/A/definition.md -> shell-other
    cat architecture/modules/A/definition.md architecture/modules/B/definition.md -> shell ×2

Redaction: a fork's name inside two verbatim tool-input strings in `s-1.jsonl` was replaced by a neutral
phrase ("toolkit maintainers", "fork field build"); nothing else was edited.
