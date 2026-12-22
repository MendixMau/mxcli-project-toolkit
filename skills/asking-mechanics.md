# Asking mechanics — how a question batch is rendered on each harness

**Applies to:** any project, on any agent harness — the main session rendering a gate batch or a subagent's
`question` blocks.
**Purpose:** the per-harness rendering details of the interview protocol, moved verbatim from
`interview-protocol.md` §3 (2026-12-22, baseline trim #879). The rules — ask in chat, two named options plus a
recommendation, end the turn and wait, `ASSUMED` only by asking, subagents never ask — stay in
`interview-protocol.md` §3 → "Asking on a non-Claude agent", the single source; this file only says how each
harness draws the batch.

**When to read it:** you are about to put a batch to the user on a harness other than the Claude Code main
session, or you are turning a subagent's `question` blocks into an `AskUserQuestion` / `request_user_input`
call and need the field mapping or the per-call limits.

---

## Which harnesses have a picker

_From `interview-protocol.md` §3 → "Asking on a non-Claude agent"._

`AskUserQuestion` is a Claude Code **built-in harness tool**. It is not a package, not an MCP
server, not a skill, and there is nothing to install. Of the other harnesses `bin/wire-agents.sh`
wires — all first-class consumers of this toolkit — Codex CLI and Cursor have a picker only in a
planning mode; Copilot, Windsurf, Continue, Aider and Kiro have none and no way to add one.

Only (1)'s rendering is tool-specific:

| Harness | How the batch is rendered |
|---|---|
| Claude Code, main session | `AskUserQuestion` — clickable options, structured answers; up to 4 questions per call, the tool adds "Other" itself. Also paste the batch as chat text so it survives compaction. |
| Claude Code subagent (any harness's subagent) | Cannot ask. Ends its report with question blocks (below); the main session renders them. |
| Codex CLI | `request_user_input` in Plan/Pair mode (1–3 questions, 2–3 options, plus "Other"); in any other mode, numbered markdown. (Checked 2026-11-05, [Codex protocol](https://codex-sdk.hexdocs.pm/Codex.Protocol.RequestUserInput.md).) |
| Cursor | The clarifying-question picker in Plan Mode; in Agent mode not reliably offered — numbered markdown. (Checked 2026-11-05, [plan mode](https://cursor.com/blog/plan-mode), [forum](https://forum.cursor.com/t/interactive-multiple-choice-prompts-for-agent-decisions/152809).) |
| Copilot, Windsurf, Continue, Aider, Kiro, anything else | Plain numbered markdown in the chat — `1.` / `2.` / `3. Something else — tell me`. Then stop. |

## Rendering a subagent's `question` blocks

_From `interview-protocol.md` §3 → "Asking from a subagent — the question block", the main-session paragraph._

The paragraph as it stood in `interview-protocol.md` (the rule half stays there):

**The main session, on any report carrying `question` blocks:** render them before doing anything
else. A question a helper returns in prose (an older filled-in stub) is rendered the same way — build
the options from the prose — never relayed as prose. On Claude Code, where the tool is offered (headless `claude -p` has none — numbered markdown there): one `AskUserQuestion` call with up to 4 blocks (label = text before the
colon, description = after it; leave out the `Something else` line, the tool adds "Other"; cut a header over 12 characters); more
than 4, the rest go numbered in the same message. Codex in Plan/Pair mode: `request_user_input`
(3 per call). Cursor in Plan Mode: its picker. Everywhere else: numbered markdown. Paste the
blocks as text too, then **end the turn**. Never answer a block yourself and never re-dispatch
with your guess; the answers go back to the subagent on its next dispatch and into the record
(rule 4).
