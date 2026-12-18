# A tab container's default tab is not settable in MDL

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (MDL cannot express); the "null means first tab" part is a hypothesis
**Field evidence:** one app, mxcli v0.32.0, 2026-11-20, a plan-only run: `set (DefaultPage: x)` on a tab container fails `check`; mxcli source (main, 2026-11-30) confirms there is no MDL route to the default tab.
**Proposed target:** `skills/learned-mdl-cannot-express.md` → "The list" table (one new row).

---

## What changes

```diff
 | A **count badge on a tab** ("Documents 3") | **mxcli v0.29+:** a tab page's `Badge:` (ako/mxcli#1653). Below v0.29: nothing — `Badge:` is refused by `check` | ✅ **buildable on v0.29+**; below it ⛔ not buildable — say the count in the pane's lead line |
+| A tab container that **opens on a chosen tab** (the default tab) | nothing (v0.32.0; still no route on main 2026-11-30): `alter page … { set (DefaultPage: x) on tabContainer2; }` fails `check` with `property "DefaultPage" is not a property of this built-in widget` | ⚠️ **probe first**: a container whose stored default is empty may open on its first tab (unverified at runtime), which would make `insert before <firstTab> { tabpage … }` the route; otherwise Studio Pro by hand |
```

## Field evidence

App A, mxcli v0.32.0, 2026-11-20, a plan-only run. Mendix version not recorded.

- Verified: the `set (DefaultPage: …)` line above, refused by `check` with the quoted message.
- Verified: the page's stored `DefaultPagePointer` on that container was 16 zero bytes — a null
  pointer — read from the page's `.mxunit`.
- mxcli source (main, 2026-11-30): `widget_write.go:496-504` sets `DefaultPageID` to the first tab,
  or to a stored ID it was handed; nothing in the grammar or AST sets it.
- **Hypothesis, not run:** that the runtime opens the first tab when the pointer is null, so a
  tab inserted before the current first one becomes the default. The app was not started.

Probe before the row lands: on a scratch copy, insert a `tabpage` before the first tab of a
container with a null pointer, exec, start the app, and confirm which tab opens; repeat with a
container whose default Studio Pro set to the second tab, to see whether exec keeps the pointer.

## The bad output it prevents

A script that sets `DefaultPage` and fails `check`, or a wireframe that promises "opens on the
new tab" with no way to build it.
