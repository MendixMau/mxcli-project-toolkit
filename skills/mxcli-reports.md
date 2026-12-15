# mxcli reports — when to run which, and what to do with the result
**Applies to:** any mxcli project with mxcli v0.35.0 or newer (older: every step below prints a NOTE and does nothing).
**Purpose:** mxcli ships its own `report <kind>` pages. This file says WHEN the toolkit runs which one, who reads it, and what blocks. The reading of each page is mxcli's own skill, in the project: `app/.ai-context/skills/report-<kind>/SKILL.md` (quality, architecture, security, tests, traceability, dependencies, configuration, release, readiness, map, performance). Read that one when you must interpret a page; never copy it here.

One script runs them all: `bin/mxcli-reports.sh` (project-bin). JSON lands in `docs/reports/<moment>/<date>/` with a `summary.md` whose first line states `ran R of N`. Report only, except the pre-release rows below.

| Moment | Command | Reports | Blocks? |
|---|---|---|---|
| End of Stage 4, after the plan is written | `bin/mxcli-reports.sh stage4` | architecture, traceability, dependencies | never |
| Each module close (`module-close.sh` runs it; section 2b) | `bin/mxcli-reports.sh module <M>` | quality score, architecture, security, tests, traceability | never |
| Stage 6-7, before release | `bin/mxcli-reports.sh prerelease --against <deployed git revision or .mpr> [--milestone M]` | readiness, release, configuration, dependencies (one `report all` run, so the rest come with it) | yes, see below |

Never per build row (9 s plus each). Never `readiness` before pre-release: it calls security-off and demo users blocking, which is true of every test build.

## Who runs it, who reads it
`check-agent` runs the command and returns the output verbatim. `gate-agent` / `review-agent` read the module-close summary and act on it; `architect-agent` reads architecture and dependencies at the end of Stage 4. A summary line is a pointer, not a verdict: open the page for any number you will act on.

## What blocks (Stage 6 FAIL via `gate-check.sh`, from the stored JSON, `bin/mxcli-reports.sh check`)
- **readiness** says `not ready`. Each blocking item names its report and its sign-off key; a person signs it off in `docs/reports/prerelease/readiness-annotations.yaml` (`readiness:<key>: {status: "signed off", note: ...}`) or the thing is fixed. `not assessed in full` is a NOTE that names the reports that did not run, never a pass.
- **release** reports a change that destroys production data (an entity recreated under a new GUID drops its table) and nobody signed it off. Fix = keep the entity (alter, do not drop and create) or sign it off. Needs the deployed model: tag what is deployed, pass the tag to `--against`.
- **dependencies** has a high or critical vulnerability on a library whose own `checked` is true. The summary `vulnChecked` is not read: it said true while the advisory lookup was refused. A library with `checked: false` is a NOTE; fix = allow `api.osv.dev`.
Configuration, quality, architecture, security, tests, traceability never block here; readiness already rolls up their blocking parts.

## What to do with the module-close line
- `builds=false` or mx check errors: fix before anything else (the ledger records `builds`, `mx_errors`, `mx_warnings` per close). The quality score is not a ship signal: it read 97 on an app with security off.
- **Count, do not score.** The quality score saturates per category: in a field run (2026-12) 31 fixed violations moved it 28.7 → 28.7. Report before → after for readiness blockers, security highs and `mx check` warnings; those move when you fix something.
- **Report-only at module close** (no fix pass unless the project's register asks): captions (CONV012), CONV010 on retrieves inside `ACT_` flows, naming rules on existing names (CONV001/003/004/005, CUSTOM002), and MPR017 until checked against attributes the importer wrote. In that run these were most of ~530 violations; fixing them bought nothing. Rule IDs change between mxcli versions: group the actual report by rule ID and apply this to what it prints, not to this list.
- **A cleared finding is not a verified fix.** After a security fix such as `@applyentityaccess` on a flagged flow, run `mxcli test` or the journey that covers that flow before closing the module. The report drops the flag whether the fix is safe or has cut a role off from data it needs.
- **A refused splice is not retried.** When mxcli says a change "cannot be spliced into the stored flow" (inside a loop body, or over a layout-bound activity), the same edit fails again: rebuild the whole flow (`bin/bug-lookup.sh "cannot be spliced"` for the workaround).
- **Keep throwaway modules out of the comparison.** A one-off loader or import module adds hundreds of violations that are not the app's. Reports are per module (`module <M>`): compare the same modules before and after, and do not run or count the throwaway one.
- architecture: a domain cycle needs a person's verdict (navigation cycles are not to be "fixed"); unused documents are candidates, not deletions.
- security: findings the build will not fix before release go in the register; `project-bin/security-check.sh` stays (person-approved baselines, tamper checks): the report adds flow-trust and secret-constant findings and does not replace it.
- tests: gaps are a work queue; do not chase 100%.
- traceability reads mxcli's project brain, not our BRDs. No brain plan = a NOTE, not a fault. Feed it: `mxcli brain init`, `<toolkit>/bin/brd-to-brain.sh <project> > docs/brain-import.json` (run from the toolkit clone with the project as the argument; it is not installed into projects), `mxcli brain capture --from-json docs/brain-import.json -p <mpr>`, a person runs `mxcli brain promote`. The converter anchors a use case from its `implementedBy`, its `screens`, or page/microflow names in its own text; a use case with none reads `not traceable`, which is true.
- configuration does not replace `project-bin/constants-audit.sh`: that one reads "exposed to client", sentinel defaults and waivers, which the report does not. Keep both.

## Cost
First run builds the catalog. Quality (full catalog, mx check) ~9 s warm, ~47 s cold; security needs a source-mode catalog, so a module run does security last (one refresh). `report all` ~45 s. Module close reuses the score `metrics-ledger.sh` just took instead of running quality twice.

**Failure this prevents:** a release to production that recreated an entity from MDL, with every gate green and the table dropped.
