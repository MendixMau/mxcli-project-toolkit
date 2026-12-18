# `mxcli marketplace update --file` for upgrades without a PAT; `IsThemeModule` is also left empty

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (feature gap) + learning
**Field evidence:** one app, mxcli v0.32.0, 2026-11-17/18, upgrading a UI resources (theme) Marketplace module from 44.1 to 45.0 in a run with the `.mpk` on disk but no PAT; still no `--file` on `marketplace update` in mxcli main (`cmd/mxcli/cmd_marketplace_update.go:376-379`, 2026-11-30).
**Proposed target:** mxcli, as a `bug-logs/pending-github-issues/` entry; and the `--file` install stamp entry in `bug-logs/mxcli-bugs.md` (:6909).

---

## What changes

1. **mxcli.** Give `marketplace update` a `--file <pkg>.mpk` option, so an installed module can be
   upgraded from a package that is already downloaded, keeping entity GUIDs and module-role
   grants. Today `update` always downloads (so it needs a PAT), and `install --file` refuses an
   installed module. A CI run that has the `.mpk` but no PAT has no upgrade path except
   remove-and-reinstall.
2. **Toolkit bug log.** The existing entry (`bug-logs/mxcli-bugs.md:6909`) lists five
   `Projects$ModuleImpl` fields that a `--file` install leaves empty. Add a sixth for theme modules
   (the toolkit has no mention of `IsThemeModule` today, and
   `bug-logs/pending-github-issues/marketplace-install-not-grouped-in-studio-pro.md:15` also lists
   only the five):

   ```diff
   -(`FromAppStore`, `AppStoreVersion`, `AppStoreGuid`, `AppStoreVersionGuid`, `AppStorePackageIdString`)
   +(`FromAppStore`, `AppStoreVersion`, `AppStoreGuid`, `AppStoreVersionGuid`, `AppStorePackageIdString`;
   +for a UI resources module also `IsThemeModule`)
   ```

## Field evidence

App A, mxcli v0.32.0, 2026-11-17/18, upgrading a UI resources module 44.1 → 45.0:

- `./mxcli help marketplace update`: no `--file` option.
- `./mxcli help marketplace install`: "Module copied in with mxcli's own writer (new modules only)
  … Updating a module that is already present is NOT done by install".
- The route that worked: `drop module`, `install --file`, re-grant the module role, then restore
  the stamp fields with `project-bin/mxpatch.py`. After the file install, `IsThemeModule` was empty
  along with the five known fields. Once they were restored, `SHOW MODULES` showed
  `Marketplace v45.0.0`.

## The bad output it prevents

A run that blocks on a missing PAT, or a remove-and-reinstall that drops module-role grants and
the theme-module flag, and loses data for any module that has entities.
