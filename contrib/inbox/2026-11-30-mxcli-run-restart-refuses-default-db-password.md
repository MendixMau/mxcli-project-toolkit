# `app-restart.sh` goes on after a refused `mxcli run restart`

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (toolkit) + a doubtful mxcli defect
**Field evidence:** one app, 2026-11-18, mxcli version not recorded: `mxcli run restart` on a run started with no `--db-password` refused and left the old process running (same pid); `run stop` + `run --detach` worked.
**Proposed target:** `project-bin/app-restart.sh` (client mode, the `mxcli run restart` branch at :337).

---

## What changes

1. **Toolkit.** `app-restart.sh` logs a non-zero `run restart` and then waits for an app that was
   never restarted ("checking the app anyway", :337). When `run restart` fails, fall back to the
   recorded-pid restart, or exit naming the refusal. Sketch (not run):

   ```diff
   -    log_dir; "$_mx" run restart -p "$MPR" >>"$LOG" 2>&1 </dev/null || echo "  ! mxcli run restart exited $? — see $LOG; checking the app anyway"
   +    log_dir
   +    if "$_mx" run restart -p "$MPR" >>"$LOG" 2>&1 </dev/null; then
   +      wait_ready
   +    else
   +      echo "  ! mxcli run restart refused (see $LOG) — using the recorded-pid restart below"
   +    fi
   -    wait_ready
   ```

   The recorded-pid restart that follows already stops the old process and starts it again from
   its recorded command line.
2. **mxcli — reproduce on current mxcli before filing.** The field run looked like `run restart`
   treating the built-in DB password default as a literal secret. On mxcli main (2026-11-30) that
   looks unlikely: `redactArgs(detachArgs(os.Args…))` (`cmd_run.go:408`, `run_redact.go:28`)
   redacts only flags that were actually passed, and 87724d89e / 21a9e0676 reworked the refusal.
   The toolkit change in (1) stands either way: any refusal should not be reported as a restart.

## Field evidence

App A, 2026-11-18. The app was started with `mxcli run --detach` and no `--db-password`.
`mxcli run restart -p App.mpr` printed "Stop it and start it again with the secret as a
reference … --db-password @env:MX_DB_PASSWORD" and left the old process running (same pid).
`mxcli run stop` followed by `mxcli run --detach` worked.

## The bad output it prevents

A "restarted" app that is still the old process, serving the pre-build model to the next LOOK or
journey.
