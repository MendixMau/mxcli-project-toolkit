Verbatim captures from mxcli v0.33.1 (Mendix 11.8.0, small app, `run --local --watch --detach`),
2026-12-21. `wait-*.txt` is what `mxcli run wait -p <mpr>` printed (stdout+stderr, warning banner
removed); `run-state.json` is the file the watcher wrote beside the .mpr (project path replaced).
- wait-reload.txt: a page or microflow edit, hot-applied.   - wait-restart.txt: an entity added.
- wait-failed.txt: a second page with a duplicate Url (CE0570), exit 1.  - wait-timeout.txt: exit 2.
- wait-reload-microflow-create.txt: taken right after `./bin/exec.sh` created a microflow (exec's own wait off), same app, so "microflows hot-apply" rests on a capture.
