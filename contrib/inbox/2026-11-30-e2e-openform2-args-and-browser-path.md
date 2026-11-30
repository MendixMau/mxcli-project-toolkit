# e2e harness: `mx.ui.openForm2` needs `{}` (not `null`) on Mendix 10.24; let Playwright resolve its own browser

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning
**Field evidence:** one app, one run, Mendix 10.24, 2026-11-18, in a CI container: `openForm2` with `null` threw `Cannot convert undefined or null to object`, with `{}` the page opened; a hand-made symlink to the headless shell held a literal `*` and Playwright reported the executable missing.
**Proposed target:** `skills/e2e-harness-base.md` (two notes). Nothing on `openForm2` exists in `skills/` today; the only `executablePath` note is for `playwright-cli` in `skills/measured-claims.md` :64-67, which this generalises to Playwright itself.

---

## What changes

```diff
+- **Opening a page from a test with `mx.ui.openForm2`** (Mendix 10.24): pass `{}`, not `null`, as
+  the second argument — `mx.ui.openForm2(path, {}, title, null, opts)`. With `null` the client
+  throws `Cannot convert undefined or null to object` (from `Object.values`). Other versions not
+  checked.
+- **Launch the browser Playwright installed**, not a symlink someone made to it: let Playwright
+  resolve its own executable (no `executablePath`), or resolve a glob in your script. A symlink
+  whose target holds a literal `*` points at nothing, and Playwright reports
+  `Failed to launch chromium because executable doesn't exist`.
```

The broken symlink itself was a defect of the container image the run used, not of the toolkit or
Mendix; the toolkit point is only "do not depend on such a link".

## Field evidence

App A, Mendix 10.24, 2026-11-18, one run in a CI container.

- `ls -la /usr/local/bin/<browser-shim>` →
  `-> /opt/ms-playwright/chromium_headless_shell-*/chrome-linux/headless_shell` (a literal `*`);
  the real binary sat under `chromium_headless_shell-<build>/chrome-headless-shell-linux64/`.
  Playwright: `Failed to launch chromium because executable doesn't exist`.
- `mx.ui.openForm2(path, null, title, null, opts)` threw
  `Cannot convert undefined or null to object`; with `{}` as the second argument the page opened.

Seen once, on one Mendix version.

## The bad output it prevents

An e2e run reported as "browser missing" or "page will not open" when the test setup is at fault.
