# `check-root-clean.sh` flags a root doc the app already tracked before the toolkit arrived

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** fix (unrun diff)
**Field evidence:** one Marketplace-module development app, 2026-11-06: `./bin/check-root-clean.sh` → `✗ Stray docs in project root: CHANGELOG.md`, a file tracked on the default branch long before the toolkit was wired.
**Proposed target:** `project-bin/check-root-clean.sh` (:34-41; today only the `ALLOWED` list decides).

---

## What changes

The check exists to stop agents scattering working files into the root. A file the app tracked
on its default branch before the toolkit arrived is not a stray — for a Marketplace module's own
development app, `CHANGELOG.md` is its release notes. Either add `CHANGELOG.md` to the default
list, or skip root files already tracked on the default branch:

```diff
--- a/project-bin/check-root-clean.sh
+++ b/project-bin/check-root-clean.sh
@@
 for f in *.md *.html; do
   [ -e "$f" ] || continue
   case " $ALLOWED " in *" $f "*) continue ;; esac
+  # The app's own docs (release notes, licence notes) predate the toolkit: not agent strays.
+  git cat-file -e "origin/HEAD:$f" 2>/dev/null && continue
   STRAY="$STRAY $f"
 done
```

The diff is unrun. Points to settle when landing: `origin/HEAD` is not set in every clone (fall
back to the default branch the script already knows, or skip the test when it is unset), and a
stray an agent committed to the default branch would also be exempted. Until then a project sets
`ROOT_ALLOWED_EXTRA="CHANGELOG.md"` (the script already supports it).

## Field evidence

App A (the development app of a Marketplace module), 2026-11-06:
`./bin/check-root-clean.sh` → `✗ Stray docs in project root: CHANGELOG.md`. The file is the
module's Marketplace release notes, tracked on the default branch since long before the toolkit
was wired.

## The bad output it prevents

A red gate on a clean project, and an agent told to `git mv` the app's release notes into `docs/`.
