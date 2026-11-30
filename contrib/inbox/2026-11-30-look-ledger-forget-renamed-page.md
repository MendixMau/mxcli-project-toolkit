# look-ledger forgets a page's old name after `rename page`

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug + fix (unrun diff)
**Field evidence:** one app, one run, 2026-11-18 (mxcli version not recorded): after a script renamed a page, `bin/look-ledger.sh status` still listed the old name as OWED next to the new one.
**Proposed target:** `project-bin/look-ledger.sh` (`look_pages_in`, :98 matches `DROP PAGE` only), plus a case in `tests/wave2/test-look-ledger.sh`.

---

## What changes

`look_pages_in` knows `CREATE`/`ALTER` (owe) and `DROP PAGE` (drop, #681), not `RENAME PAGE`.
A script that renames a page leaves the old name's rows in `owed.tsv`, and a page that no longer
exists can never be SEEN. Treat `rename page <Module.Old> to <New>` as a drop of the old name —
the word after `PAGE` is already the old qualified name, so the existing name parsing works:

```diff
     l ~ /^[[:space:]]*(CREATE([[:space:]]+OR[[:space:]]+(REPLACE|MODIFY))?|ALTER)[[:space:]]+PAGE[[:space:]]/ { act="owe" }
-    l ~ /^[[:space:]]*DROP[[:space:]]+PAGE[[:space:]]/ { act="drop" }
+    l ~ /^[[:space:]]*(DROP|RENAME)[[:space:]]+PAGE[[:space:]]/ { act="drop" }
```

The diff has not been run.

Open question for the toolkit: whether the new name should be owed by the rename itself (the
page's look did not change, but no screenshot named after the old page will match the new name).

## Field evidence

App A, 2026-11-18. After a script `04-rename-page.mdl` renamed `ModuleA.EntityX_Admin` →
`EntityX_Overview`, `bin/look-ledger.sh status` still listed `OWED ModuleA.EntityX_Admin` next to
the new name. MDL form of the statement: `rename page Shop.Twin to TwinRenamed;`
(`bug-logs/mxcli-v0.32.0-retest-2026-11-20.md`).

## The bad output it prevents

A module whose Stage 5 "done" claim can never pass the look check, or an agent screenshotting a
page name that does not exist to clear it.
