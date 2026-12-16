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

Expected output, asserted by hand when the capture was taken:

    python3 tests/advisory/artifact-reads.py tests/advisory/fixtures/artifact-reads \
        --pattern 'artifact-manifest\.tsv' --tsv
    role             kind   file                   count
    general-purpose  shell  artifact-manifest.tsv  1
    lead             shell  artifact-manifest.tsv  4
    lead             write  artifact-manifest.tsv  3     (Python heredoc patchers: open(p,'w'))

With `--after-stage 3` the output reads "NO 'Stage 3 … PASS' line found". The capture holds no
gate output, and an absent cut-off is never treated as the start.
