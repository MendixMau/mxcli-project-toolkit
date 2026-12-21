# fixtures/demo-coverage: captured, not hand-written

These are two fork field runs of `demo-coverage.js` (2026-12-16), copied from a fork's
`tests/wave2/fixtures/demo-coverage/`. Each ran on a fresh start of a release package of an
**invented demo app** with demo mode on, on its own run-dir and database:

| File | Source |
|---|---|
| booking-c.json, booking-c.txt | Booking package (first capture). 9 roles, 29 of 29 menu pages, 13 empty lists. The CFO (cfo1) and director (director1) have an empty Approvals inbox and dashboard panel, which an independent app judge rated P1. |
| booking-b.json, booking-b.txt | Booking release package (second capture, desk workflow). 6 roles, 32 of 32 menu pages, 15 empty lists (desk queue, reminders, managers' own loans). |
| html/*.html | `.mx-page` outerHTML of six of those pages, saved by Playwright in the same runs (1440 px). |

**Edits:** none beyond the identifier redaction below. The `.txt` reports were written by the fork's renderer, so their RESULT line names the fork's
skill. The upstream renderer names `skills/fixture-seeding.md`, so the fixture compares everything except that
line. No password is in any file: the script reads it from the environment and never writes it.

The sign-in that collected these counts was the fork's (`tests/lib.js`). Upstream signs in through `helpers.js`
`loginOnce`, and has **not yet run live on an upstream project**. That field run is owed (PR body).

Redaction: identifiers redacted to an invented domain (2026-12-21); structure and counts are the original capture's.
