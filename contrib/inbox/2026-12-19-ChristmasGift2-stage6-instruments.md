**From:** ChristmasGift2
**Date:** 2026-12-19
**Kind:** fix
**Field evidence:** Stage 6 verify-module faulted 32 rows until the test engine copies in tests/e2e were patched locally; harvest-learnings does not look in tests/e2e, so this entry is by hand. After the patches: 422 pass, 0 fault, journey control 28 of 28.
**Proposed target:** tests/e2e engine (journey-runner.js, design-audit.js), project.config.js template, verify-module.sh, mxcli

---

1. **Persona switch (journey-runner.js, design-audit.js).** A module whose journeys use two roles (parent + admin) failed every journey of the second role on "persona mismatch". Patch: under `PERSONA_SWITCH=1`, log out, sign in as the journey's persona, re-arm the release signal; restore the previous user if the switch fails. Proposal: make it the default.
2. **Page openers (project.config.js `pageOpeners`, used by design-audit.js).** Pop-ups and admin pages have no navigation route, so the audit reported "no navigation route". Patch: a per-page `{open, ready, close}` hook tried before the nav map.
3. **Carried positive control (design-audit.js).** verify never passes `--positive-control`, so the audit's positive-control row was a fault on every verify run. Patch: a non-control run carries the verdict of `artifacts/design-audit-control.json` when it is newer than design-audit.js, project.config.js and the .mpr; otherwise fault.
4. **guard-891-live (design-audit.js).** mxcli #891 is fixed, so the guard could never fire; it now reads NOT APPLICABLE when the probe page is fully read.
5. **verify-module.sh journeys timeout.** The 7-rung journey control on 4 journeys took ~1015 s against a 900 s default; `VM_TMO_JOURNEYS` had to be raised to 2700. Proposal: scale the default with the journey count.
6. **mxcli `run --trace-otlp` on Windows** passes the agent path unquoted ("Program Files"), so the JVM fails to start. Workaround: copy the agent to a path without spaces and set JAVA_TOOL_OPTIONS. Also: Jaeger v2 has no `/api/traces`, which otel.js reads; v1.76 works.
7. **app-facts.sh** fails on CRLF output on Windows, leaving the app-report artifact PENDING.
