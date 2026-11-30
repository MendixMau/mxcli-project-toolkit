# Say when the look ledger's Read hook is not active, instead of reporting pages unseen

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (silent state) + process (item 2 is a policy call)
**Field evidence:** one app, one run, 2026-11-18: `.claude/settings.json` arrived with a merge mid-session, screenshots opened afterwards were not recorded, and `bin/ready.sh` reported the page as unseen until rows were fed by hand.
**Proposed target:** `project-bin/look-ledger.sh` (`status`, `summary`) and `bin/ready.sh`'s look-ledger line. Item 2 is a decision for the toolkit owner, not a change proposal.

---

## What changes

1. **Detect the missing hook.** The `seen` rows come only from the PostToolUse(Read) hook that
   `bin/install-claude-permissions.sh` writes into `.claude/settings.json`. When that file arrives
   after the session started (here: with a merge mid-session), the session runs without the hook,
   no screenshot is recorded, and `ready.sh` keeps reporting the pages as unseen with no hint why.
   Proposed: when `.claude/settings.json` is newer than the newest `seen.tsv` row and pages are
   OWED, `status`/`ready.sh` print `look hook may be inactive this session (.claude/settings.json
   changed at <time>) — restart the session so it loads the hook, then re-open the screenshots`.
2. **Decide whether a manual `seen` feed is allowed (policy call for the toolkit owner).** The run
   fed the hook's own entry point by hand for screenshots it had opened:
   `printf '{"tool_name":"Read","tool_input":{"file_path":"<png>"}}' | bin/look-ledger.sh seen`.
   That records evidence the ledger exists to collect independently of the agent's word. Either
   sanction it (a documented `seen --manual <png>` that tags the row) or forbid it and require the
   restart in item 1. Not endorsed here until the toolkit decides.

## Field evidence

App A, one run, 2026-11-18. `.claude/settings.json` came in with a merge of an earlier task's
branch; screenshots opened afterwards were not recorded, and `ready.sh` reported the page as unseen
until the manual feed above.

**Hypothesis:** that hooks load only at session start is inferred from this one run, not tested.

## The bad output it prevents

An agent stuck at READY for a page it did look at, which then either loops on re-screenshots or
writes ledger rows by hand without anyone having decided that is allowed.
