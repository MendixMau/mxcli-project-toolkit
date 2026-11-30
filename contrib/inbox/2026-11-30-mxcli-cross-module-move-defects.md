# Cross-module `move`: three mxcli defects still open after the v0.32.0/v0.33.0 fixes

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (mxcli)
**Field evidence:** one app, two runs, Mendix 11.12.5, mxcli v0.30.0, 2026-11-06: `describe` on a scratch copy right after each `move`, then the toolkit `exec.sh` mxbuild gate on the real model; verbatim output below. Items fixed since in mxcli are listed and dropped.
**Proposed target:** mxcli, each as a `bug-logs/pending-github-issues/` entry and a `bug-logs/mxcli-bugs.md` entry; `skills/module-folder-convention.md` (its table lists `move microflow|nanoflow|page` without the security effect); `skills/learned-detection-gaps.md` for item 2 if the retest confirms it.

---

## Already fixed in mxcli — not proposed

The field runs found five defects on v0.30.0. Three are fixed upstream:

- `move nanoflow` keeping the source module's roles on its `grant execute` — fixed in v0.32.0
  (f62c14555).
- `check --references` / `exec` not resolving names created by a `move` earlier in the same
  script — fixed in v0.32.0 (05b233d89).
- `alter page|snippet … { set (Visible: roles (M.Role)) on w; }` writing an expression instead of
  the role list (CE0117 + CE0149) — fixed in v0.33.0 (5e8b6b8c3).

## Still open

1. **`move` to another module rewrites document grants by role name and silently drops the rest.**
   For microflows and pages, each module role is replaced by the target module's role of the same
   name; one with no match is dropped; nothing is printed except `Updated references in N
   document(s)`. In mxcli source this is `remapDocumentAccessRoles`
   (`mdl/executor/cmd_security_defaults.go:108`). Expected: keep the access the document had (map
   through the user roles), or refuse and name the grants that need a decision. At minimum, print
   every grant it changed or dropped.
2. **`Visible: roles (…)` on widgets inside a moved page or snippet keeps the source module's
   roles** (v0.30.0). `check` passed and mxbuild failed `CE0149 Visibility needs to be updated,
   reselect roles in properties.` once per widget. The nanoflow half of this was fixed in v0.32.0
   (f62c14555); whether that fix also covers widget visibility **has not been checked** — retest
   on the current mxcli before filing.
3. **`move javascript action` moves only the action's own `.js`**, not sibling files it imports
   with a relative `import … from './x.js'`. Expected: move them too, or warn with their names. In
   mxcli source: `MoveJavaScriptSourceFile` (`javascript_write.go:226`) moves `<action>.js` only.

## Field evidence

App A (removing the UI from module `ModuleA` into `ModuleB`), Mendix 11.12.5, mxcli v0.30.0,
2026-11-06, two runs. Each observation by `describe` on a scratch copy right after the command,
then the toolkit `exec.sh` mxbuild gate on the real model.

- (1) `move microflow ModuleA.DS_GetFilter to folder 'ModuleAUI' in ModuleB;` — before
  `grant execute on microflow ModuleA.DS_GetFilter to ModuleA.Admin, ModuleA.User;`,
  after `grant execute on microflow ModuleB.DS_GetFilter to ModuleB.User;`. `ModuleB.User` belongs
  to a user role that never had access; an Admin-only microflow came out with no grant. Pages
  the same.
- (2) After moving a page and snippets, the gate reported `CE0149 Visibility needs to be
  updated, reselect roles in properties.` once per widget with `Visible: roles (ModuleA.…)`, and
  rolled back.
- (3) `move javascript action ModuleA.ExportSelection to folder '…' in ModuleB;` →
  `Moved javascriptsource/modulea/actions/ExportSelection.js to
  javascriptsource/moduleb/actions/…`; `helper.js`, imported as `./helper.js`, stayed behind. The
  export worked at runtime only after a manual `git mv`.

The related toolkit-side gap (a failed gate restores the model but not the moved `.js`) is a
separate inbox item, `2026-11-30-exec-snapshot-misses-action-sources.md`.

## The bad output it prevents

A module refactor that builds green and silently gives a plain user role access to admin
microflows while the admins lose it; a rolled-back gate before anyone sees why; and an export
button that fails in the browser.
