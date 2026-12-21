# Build log — auto-appended by bin/exec.sh

One line per exec against the model. Written by the script, not by hand, so it is
true even when someone forgets. Read this before assuming the model builds.

`gate` is the mxbuild verdict, and it is never blank:
`pass` verified clean · `fail` verified broken · `skipped` mxbuild/java missing ·
`unverified` errors file unparseable, or mxbuild exited non-zero without checking the
model (wrong version, JDK) · `not-run` the gate was never reached.
Only `pass` means anything looked at the model. A zero exit does not.

| when (ISO-8601 local) | script | gate | result | detail |
|---|---|---|---|---|
| 2026-12-15T10:13:50+0000 | `hdr.mdl` | pass | ✅ applied | mxbuild clean; lint not installed (bin/lint-gate.sh missing — sync-project.sh installs it) · change: logic · row: 16 · steps: guards 0s check 0s snapshot 0s baseline 0s exec 0s gate 0s lint 0s |
| 2026-12-15T10:13:51+0000 | `plain.mdl` | pass | ✅ applied | mxbuild clean; lint not installed (bin/lint-gate.sh missing — sync-project.sh installs it) · change: logic · cr: CR-01 · steps: guards 0s check 1s snapshot 0s baseline 0s exec 0s gate 0s lint 0s |
| 2026-12-15T10:13:51+0000 | `plain.mdl` | pass | ✅ applied | mxbuild clean; lint not installed (bin/lint-gate.sh missing — sync-project.sh installs it) · change: logic · urgent: checkout total wrong, customers blocked (U-01) · steps: guards 0s check 0s snapshot 0s baseline 0s exec 0s gate 0s lint 0s |
| 2026-12-15T10:13:52+0000 | `plain.mdl` | pass | ✅ applied | mxbuild clean; lint not installed (bin/lint-gate.sh missing — sync-project.sh installs it) · change: logic · no-row · steps: guards 0s check 0s snapshot 0s baseline 0s exec 0s gate 1s lint 0s |
| 2026-12-15T10:13:52+0000 | `plain.mdl` | pass | ✅ applied | mxbuild clean; lint not installed (bin/lint-gate.sh missing — sync-project.sh installs it) · change: logic · cr: CR-03 · no-row · steps: guards 0s check 0s snapshot 0s baseline 0s exec 0s gate 0s lint 0s |
