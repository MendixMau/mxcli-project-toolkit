# phase-timing fixture: what was captured

All files are verbatim copies from one finished field build of a fictional three-module lending app
(single-tree layout), taken 2026-12-21, no scrubbing needed (no home paths, no personal data).

- git-log.tsv: `git log --reverse --format='%h%x09%ct%x09%s%x09%(trailers:key=Row,valueonly,separator=%x2c)'`, 11 commits.
- BUILD-LOG.md: docs/BUILD-LOG.md as exec.sh wrote it: 18 exec rows (6 applied, 6 rolled back, 6 blocked).
- mdlsource/*.mdl: the six scripts those rows applied.
- verify-summary.tsv: .claude/loop/verify/Catalogue/summary.tsv (one 60 s review instrument, 62 s timed in all).
- build-plan.md: architecture/build-plan.md (row -> module).
- final-look.html: design/ui-reviews/final-look-2026-12-21.html.
- module-close-Catalogue.md: docs/progress/module-close/Catalogue.md (untracked in the field project, dated by mtime 03:16:21Z).

Expected figures, computed with awk over the files above, not with the instrument:
applied rows' `steps:` seconds sum to 128, rolled-back rows' to 106, timed verify instruments to 62.
This build has no release marker; the test uses --release-at on a captured commit time.
