# After `--test-endpoint`, a clean `run stop` still leaves the theme cache (and, before the next mxcli release, `UserActionsRegistrar.java`) modified

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (one occurrence); mxcli version of the run not recorded
**Field evidence:** one app, 2026-11-27: after `./mxcli run stop` the model files were restored, but the injected registrar line in `javasource/system/UserActionsRegistrar.java` and `theme-cache/web/theme.compiled.css(.map)` stayed modified.
**Proposed target:** `skills/e2e-harness-base.md` → "`--test-endpoint` writes into the working model for as long as the app runs" (the check after the stop, :89).

---

## Upstream status

The registrar half is fixed in mxcli 69d97d177 (#2639): `HostedEndpoint.Remove` →
`removeGeneratedJavaSource` → `scrubUserActionsRegistrar` (`testrunner/host.go:141`,
`runner_endpoint.go:302`). As of 2026-11-30 it is only in nightly-20261130, not in a release, so
the skill needs a version note rather than a permanent rule for that file. The theme-cache half
is not addressed upstream.

## What changes

The skill says "After the stop, `git status` on the model must be empty" and its own field case
ends with "back to 2 after the stop" without naming the 2. Proposed addition:

```diff
 restart". After the stop, `git status` on the model must be empty. (Field case: the same build,
 v0.24.0, 2026-09-26: 11 model paths with the endpoint up, back to 2 after the stop.)
+The clean stop restores the model files but not `theme-cache/web/theme.compiled.css(.map)`, and,
+on mxcli releases before the fix in 69d97d177 (#2639), not the injected
+`registrator.registerUserAction(mxtest.actions.RegisterTestEndpoint.class);` line in
+`javasource/system/UserActionsRegistrar.java` either. After the stop, `git checkout --` on
+whichever of those `git status` lists, and check `git status` again before any commit; an
+unattended run that auto-commits otherwise ships the test-endpoint registration in the app's MR.
```

**Hypothesis, not compared:** whether the theme-cache change comes from `--test-endpoint` or from
any local build (any `run --local` may rebuild it). Keep the rule to "restore it after the stop"
until a run without the flag is compared.

## Field evidence

App A, 2026-11-27:

- While the app ran with `--test-endpoint`, `git status` showed a new `MxTest` module unit, one
  modified unit, and the registrar line above in `javasource/system/UserActionsRegistrar.java`.
- After `./mxcli run stop`, the model files were restored; the registrar line and
  `theme-cache/web/theme.compiled.css` / `.css.map` stayed modified (`git status` before and after
  the stop).
- Workaround that held: `git checkout --` on those files after stopping.

Related: the sibling inbox item `2026-11-30-test-endpoint-commit-reverts-model.md` (a commit while
the endpoint serves can revert model files in HEAD).

## The bad output it prevents

An app MR that carries a Java registration of mxcli's test endpoint (and a rebuilt theme cache)
that no story asked for, after every check said the stop had restored the project.
