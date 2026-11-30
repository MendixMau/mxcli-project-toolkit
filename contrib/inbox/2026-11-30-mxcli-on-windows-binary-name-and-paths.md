# Windows prerequisites: no spaces in the project path; WSL/devcontainer vs Git Bash is unsettled

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (unreproduced) + hypothesis
**Field evidence:** an internal how-to page on running mxcli and Claude Code on Windows, mined 2026-10-18; statements only, no verbatim command output, not reproduced.
**Proposed target:** `skills/conversion-runbook.md` → "Prerequisites" (the Windows row and the paragraphs under it).

---

Narrowed 2026-11-30. Two items the page raised are already covered upstream and are dropped
here: the release binary name (`bin/doctor.sh:1538` fetches `mxcli-windows-amd64.exe` as
`mxcli.exe`, and :2086-2090 warns when it is missing) and Podman for the container lane
(`README.md:316`). What is left:

## What changes

1. **No spaces in the project path** (unreproduced). The page says to avoid them on Windows. Add
   it beside the Store-alias trap once someone confirms which tool breaks on a spaced path.
2. **Hypothesis, needs a decision, not proposed as text yet.** The page says "run mxcli and Claude
   Code inside the devcontainer or WSL, not native Windows". The runbook says the opposite for WSL
   ("Git Bash, not WSL" — WSL cannot see Studio Pro). Both can be right: WSL/devcontainer for an
   agent that never drives Studio Pro, Git Bash when it does. Nobody has run that comparison.

## Field evidence

The page carries no verbatim command output. This rests on its statements, not on a reproduced
run.

## The bad output it prevents

A first-time Windows user whose project path has a space and whose commands fail for no stated
reason; and contradictory WSL advice reaching the same user from two sources.
