# exec.sh's snapshot and restore should cover `javascriptsource/` and `javasource/`

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (toolkit rollback) + fix (unrun diff)
**Field evidence:** one app, one run, Mendix 11.12.5, mxcli v0.30.0, 2026-11-06: a gated exec that moved a JavaScript action failed the gate and restored the model, but the moved `.js` stayed in the target module and the next full build regenerated the original as an empty stub.
**Proposed target:** `project-bin/snapshot-mpr.sh` (:66-71 copy only `*.mpr` and `mprcontents/`) and `project-bin/restore-mpr.sh`, both on `project-bin/exec.sh`'s gate path.

---

## What changes

`snapshot-mpr.sh` copies `*.mpr` and `mprcontents/` only (lines 66–71). A write that also
changes files on disk — `move javascript action` moves the action's `.js`; a `--patch` may touch
Java or JS sources — is only half rolled back on a failed gate. Snapshot and restore the
action-source trees too, or, cheaper, have the restore refuse to call itself complete while
`git status --porcelain -- javascriptsource/ javasource/` differs from the pre-exec state, and
print the recovery commands.

```diff
--- a/project-bin/snapshot-mpr.sh
+++ b/project-bin/snapshot-mpr.sh
@@
 [ -d "$MODEL_DIR/mprcontents" ] && cp -r "$MODEL_DIR/mprcontents" "$DEST/mprcontents"
+# Model writes can move action sources on disk (move javascript action); a restore of the model
+# alone leaves them moved and mxbuild then regenerates the original as an empty stub.
+for _d in javascriptsource javasource; do
+  [ -d "$MODEL_DIR/$_d" ] && cp -r "$MODEL_DIR/$_d" "$DEST/$_d"
+done
```

`restore-mpr.sh` needs the matching step: replace each restored tree wholesale (delete files the
snapshot does not have), so a moved file's new location goes too. The diff above is unrun: it is
the proposal, not a tested patch.

## Field evidence

App A, Mendix 11.12.5, mxcli v0.30.0, 2026-11-06. A gated exec moved JavaScript action
`ModuleA.ExportSelection` to `ModuleB`; the gate failed (CE0148/CE0149) and restored.
`.mpr`/`mprcontents/` went back; the moved `.js` stayed in `javascriptsource/moduleb/`. The next
full mxbuild regenerated `javascriptsource/modulea/actions/ExportSelection.js` as an
empty generated stub — `git diff` showed the user code and imports deleted. The retry failed with
`failed to move javascript action source: … already exists`. Recovery was
`git checkout -- javascriptsource/` plus deleting the untracked target folder by hand.

## The bad output it prevents

"Rolled back: the model is as it was before this run." printed over a working tree whose JS
action body is about to be wiped by the next build — and committed if nobody reads the diff.
