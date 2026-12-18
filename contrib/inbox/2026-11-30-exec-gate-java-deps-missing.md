# `exec.sh` cannot pass its mxbuild gate when the unchanged model already fails the Java compile

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** fix (gate behaviour) + learning (fallback)
**Field evidence:** one app, three runs in a CI container without network, mxcli v0.33.1, 2026-11-23 and 2026-11-24: every deploy build of the unchanged model stopped in "compiling Java actions" (510 javac errors, managed dependencies missing from `vendorlib/`), while `mx check` on the same model gave `0 errors` in about 50 s.
**Proposed target:** `project-bin/exec.sh` (gate kind at :2165, which forces a full build on `--patch`; the delta gate); `project-bin/_common.sh` (`mxtk_mxbuild_infra_only`, :999, which treats "compiling Java actions" only as a transient to retry); `skills/iterative-build-loop.md` ("Why there is no check-only gate yet", :395-402, has no fallback; the refusal-table row at :335).

---

## What changes

1. **`exec.sh`: say what is wrong.** When the pre-flight baseline deploy build fails in "compiling
   Java actions" on the unchanged model, stop before the write with a message that names it as an
   environment fault (managed Java dependencies missing from `vendorlib/`, no Maven access), and
   point at `mxcli sync-java-deps`. Today the script is applied, the post build fails the same
   way, and the run is rolled back as if the script caused it. (`_common.sh` :999 retries this
   message as infrastructure once; it does not distinguish "never builds here".)
2. **`exec.sh`: let `--patch` use the check gate in that state.** `--patch` always forces a full
   build (`GATE_KIND_WHY="--patch is opaque"`, :2165), and check mode needs a full build on record
   (:2167, `no full build recorded yet`), so in a container where no full build can pass, no write
   can be kept. Proposed: when the baseline's only failure is the Java compile phase, allow an
   explicit `MXTK_GATE_MODE=check`-style override for that run, logged in BUILD-LOG with the reason.
3. **`iterative-build-loop.md`: document the fallback** that worked, until (1)/(2) land:

   ```diff
   +**The unchanged model cannot build (Java dependencies missing, no Maven).** Every exec, a
   +`--patch` included, is rolled back. Confirm it is the environment: `mxcli sync-java-deps`
   +times out, the deploy build fails "compiling Java actions" on the untouched model. Then apply
   +with a driver script, gate with `~/.mxcli/mxbuild/<ver>/modeler/mx check` (no Java compile),
   +commit with `MODEL_UNVERIFIED_OK=1` and the reason in the commit message, and name the full
   +build as owed in the hand-off.
   ```

4. **`iterative-build-loop.md`: the refusal-table row** "The mxbuild gate cannot run, even after
   its own download" (:335):

   ```diff
   -| The mxbuild gate cannot run, even after its own download | Stop and report; run `bin/doctor.sh`. `ALLOW_UNVERIFIED=1` only when the person says so |
   +| The mxbuild gate cannot run, even after its own download | Stop and report; run `bin/doctor.sh`. `ALLOW_UNVERIFIED=1` only when the person says so. If mxbuild fails only while compiling Java actions (`package … does not exist` for a managed dependency missing from `vendorlib/`, no network), run `<mxbuild dir>/modeler/mx check <app>.mpr` and attach its result: it checks model consistency without compiling Java. Report it as model evidence, with the build gate still **not run** — it is no substitute for the gate |
   ```

## Field evidence

App A, 2026-11-24, CI job without network: `./bin/exec.sh` and `./bin/verify-model.sh` both stopped on
`mxbuild exited 3 … An error occurred while compiling Java actions (package
com.mendix.databroker.factories does not exist)` (510 javac errors);
`~/.mxcli/mxbuild/<ver>/modeler/mx check App.mpr` on the same model gave `The app contains: 0
errors.` in about 50 s.

App A, a second task, mxcli v0.33.1, 2026-11-23, two runs, in the same kind of CI container:

- Dependencies declared in the model were missing from `vendorlib/`. Every mxbuild deploy build,
  on the unchanged model too, stopped at `An error occurred while compiling Java actions (package
  com.mendix.databroker.factories does not exist)`.
- `mxcli sync-java-deps` timed out; `curl https://repo1.maven.org` gave a connection timeout.
- `exec.sh --patch` always ran a full build, so every patch was rolled back.
- What worked: a driver script to apply, `mx check` as the gate, a commit with
  `MODEL_UNVERIFIED_OK=1` and the reason. A theme change was proven separately by compiling it with
  mxbuild's bundled Dart Sass.

**Hypothesis (from reading `exec.sh`, not run):** the delta gate keeps a write only when
`BASELINE_SET` is non-empty and the post set equals or is a subset of it. A Java-compile failure
gives an empty `problems[]` list (`iterative-build-loop.md`, probe 2026-10-26), so `BASELINE_SET`
is empty and the identical-baseline rule can never fire. Confirm on a probe before changing the
gate.

The missing network is a property of that CI container, not of Mendix; the defect is that the
gate cannot tell an environment that never builds from a script that broke the build.

## The bad output it prevents

A run whose every change is rolled back for an error it did not cause, and an agent that then
reaches for `FORCE_EXEC` or raw `mxcli exec` with no record.
