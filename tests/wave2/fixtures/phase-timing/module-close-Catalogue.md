# Module close: Catalogue (2026-12-21 03:16, 76 s of instruments)

<!-- mxtk-module-close: lint=5 vm=2 -->

## 1. Lint ⚠ in Catalogue: 5

- ⚠ Entity 'Item' has no business key. Add a UNIQUE NOT NULL attribute for cross-system identification. [ARCH003]
- ⚠ Entity 'Catalogue.Item' grants CREATE (Catalogue.Steward); DELETE (Catalogue.Steward). Use a microflow to enforce business logic. [CONV006]
- ⚠ Entity 'Item' has no microflows handling data changes. Data may be saved directly from pages without validation. [ARCH002]
- ⚠ Button 'btnDelete' on Catalogue.Item_Admin deletes directly (Forms$DeleteClientAction), which has no confirmation setting. [UX001]
- ⚠ DataView 'dv' contains input fields but is not inside a layout grid — label and input widths only render correctly inside a layoutgrid [MPR010]

Whole model: 8 ⚠, 27 ℹ.

## 2. Score

score=91.9 categories=7 violations=35 builds=true

## 2b. mxcli reports (0 s, report only; skills/mxcli-reports.md)

mxcli-reports module Catalogue: 4 of 5 ran in 0 s -> docs/reports/Catalogue/2026-12-21/ | quality: score 91.9, builds=true, mx check 0 error(s) 17 warning(s) (not a ship signal); architecture: 0 domain cycle(s), 3 unused document(s), 8 god node(s); security: 2 finding(s), 2 high; tests: 1 of 1 microflows reached by no test or journey
  NOTE: traceability has no requirements to read: convert the BRDs, then a person promotes them: mxcli brain init; <toolkit>/bin/brd-to-brain.sh <project> > docs/brain-import.json; mxcli brain capture --from-json docs/brain-import.json -p /home/user/field-loanbox/LoanBox.mpr; mxcli brain promote <ids>

## 3. mx check

```
Checking app for errors...
The app contains: 0 errors.
Project check passed.
  ✓ theme: SCSS compiles (12 of 12 entries).
```

## 4. verify-module --quick (exit 2)

```
design audit (rungs 6-7 — UI/a11y, static-only — REDUCED EVIDENCE)	FAULT	2	0s	.claude/loop/verify/Catalogue/40-design-audit.log
look (module-review.md §4)	SKIPPED	0	-	(judgement pass — not performed by this chain; review-agent owns it)
report (normalize → docs/report.json)	INFO	0	0s	.claude/loop/verify/Catalogue/50-report-normalize.log
report (render → docs/verification/report.html)	INFO	0	0s	.claude/loop/verify/Catalogue/51-report-render.log
════════════════════════════════════════════════════════
  logs: .claude/loop/verify/Catalogue
  report: docs/verification/report.html (the human surface) · docs/report.json (machine)

[33m  INCOMPLETE[0m — 6 instrument(s) did not run, 1 with findings.
  This is NOT a pass with caveats. The unrun checks are absent, not green:
  do not read this report as evidence that Catalogue is verified.
  Verified: stack (test-stack-up --check)
  Ran, informational — does not gate: coverage (BRD leaves: UNCLAIMED/PHANTOM/DOUBLE) — waived: field build: 3-BRD fictional app; leaf-level ledger not hand-authored (time-boxed); plan claims: blocks cover use-case main flows only, canvas facts (mf-canvas-facts — informational), harness scan (hand-rolled test scripts — informational), page scope (denominator for the design audit), report (normalize → docs/report.json), report (render → docs/verification/report.html)
  NOT MEASURED: monkey (--skip-monkey); look (module-review.md §4) (judgement pass — not performed by this chain; review-agent owns it)
                These are absent, not green.
```

## 5. LOOK owed in Catalogue

- OWED	Catalogue.Item_Admin	1797822509
- OWED	Catalogue.Item_Browse	1797822509
- OWED	Catalogue.Item_NewEdit	1797822509

## 5b. Polish rounds (one row per page; raise n each round, stop at 3)

| Page | Polish | Fidelity | LOOK verdict | Gap logged |
|---|---|---|---|---|
| Catalogue.Item_Admin | Polish: 0 of 3 | | | |
| Catalogue.Item_Browse | Polish: 0 of 3 | | | |
| Catalogue.Item_NewEdit | Polish: 0 of 3 | | | |

## 6. Lead: roles × pages, unhappy paths, fixes

Journeys and unit tests owed: `./bin/affected-tests.sh --moment module --module Catalogue`, then its run rows.
LOOK every page at 390 and 1280. Polish loop per page (Pipeline mode: balanced), up to 3 rounds of fix → page-fidelity → LOOK;
stop at fidelity ≥ 85% AND a written LOOK with no blocking issue (a score alone never passes; UNMEASURED: the LOOK decides).
Gap left after 3 rounds: log it in design/ui-reviews/ and report it at the gate; it does not block the module.
First LOOK: every page. Polish round 2+: re-shoot only `./bin/look-ledger.sh reshoot Catalogue` (K of N, N=3 here); the report keeps 'N of N pages reviewed' and adds an addendum for the K.

| Page | Role | Seen (screenshot path) | Defect | Fixed in row/script |
|---|---|---|---|---|
