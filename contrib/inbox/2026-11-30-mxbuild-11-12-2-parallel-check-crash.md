# MxBuild 11.12.2 `mx check` crashes non-deterministically on a large model — pin it to one CPU

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (Mendix MxBuild, not mxcli) — workaround measured, root cause a hypothesis
**Field evidence:** one 43-module app, Mendix 11.12.2, mxcli v0.32.0, 2026-11-16: three plain `mx check` runs on one unmodified copy gave pass, crash, crash; `taskset -c 0 mx check` passed 4/4.
**Proposed target:** `bug-logs/mxcli-bugs.md` (a new entry, so that `bin/bug-lookup.sh` finds it by its error text). It is a Mendix MxBuild defect, logged there because every mxcli gate runs mxbuild.

---

## What changes

New ledger entry:

```diff
+## BUG-NNN: (MxBuild 11.12.2, not mxcli) `mx check` crashes at random on a large model — NullReferenceException in ExportObjectMappingElement or "Collection was modified"
+
+**Mendix:** 11.12.2 · **mxcli:** v0.32.0 · **Discovered:** 2026-11-16, a 43-module app.
+**Symptom:** `mx check`, `mxbuild --target=package`, `./mxcli docker check` and `./mxcli run --local`
+fail on an unmodified model saved by Studio Pro, with either
+`System.NullReferenceException at Mendix.Modeler.Integration.ExportObjectMappingElement.CheckMappingChildrenAgainstSchema (ExportObjectMappingElement.cs:137)`
+or `One or more errors occurred. (Collection was modified; enumeration operation may not execute.)`.
+Three plain runs on one copy: pass, crash, crash.
+**Workaround (measured):** run it on one CPU. `taskset -c 0 mx check App.mpr` passed 4/4 with 0 errors;
+`taskset -c 0 ./bin/exec.sh …`, `taskset -c 0 ./mxcli docker check` and `taskset -c 0 ./mxcli run --local …`
+all succeeded.
+**Root cause (hypothesis):** a race in MxBuild's parallel checker. Removing any one export mapping on a
+copy also stopped the crash, which points to a race rather than one bad mapping.
+**Do not:** "fix" an export mapping because the stack trace names one.
```

## Field evidence

App A (43 modules), 2026-11-16. Error texts and pass/crash counts above are copied verbatim from the
run's findings. Not retested on another 11.12 patch or on another app.

## The bad output it prevents

A gate failure on an unchanged model being read as a defect the script introduced (rollback,
re-plan), or an export mapping being edited to hide a crash it did not cause.
