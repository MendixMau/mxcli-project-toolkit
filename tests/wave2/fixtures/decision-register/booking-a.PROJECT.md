# PROJECT.md — <redacted>-booking-a Decision Register

Every gate decision lands here as `CONFIRMED` or `ASSUMED`, never silently decided. See
`conversion-runbook.md` §1 for the interview protocol this file supports.

## Current stage

**Stage 5 — Build**, in progress (manual gate: its verdict is a Decisions row, not a file) — gates passed: P, 0, 1, 2, 3, 4 · manual: 5 (derived by gate-check on 2026-12-16; re-run it rather than editing this line).

Toolkit commit: e22f5fed
Toolkit: <toolkit> (<fork>, branch HEAD)
Model engine: <redacted>
Interview mode: auto
Entry mode: requirements-driven
Build type: full
Environment: cloud container (Linux, 4 cores, no Docker daemon; HSQLDB only)
Permission profile: project
Unit tests default: no
Gate mode: check
Pipeline mode: balanced
Must-haves: bound

<!-- Must-haves: bound = every module with pages owes docs/progress/must-haves/<Module>.md at module close
     (skills/must-haves.md, obligation row must-haves). Same line sync-project.sh writes on a first sync. -->

<!-- Pipeline mode (intake Q15; no line = balanced): high-speed = per row the gate only;
     balanced = plus one LOOK at 1280 of a changed page and one run of the journeys that reach it;
     high-quality = journeys + LOOK at 390 and 1280 on every page row. All three run the full journeys and the
     polish loop at module close (skills/iterative-build-loop.md, Pipeline mode). -->

<!-- Gate mode: check = bin/<gate>.sh check (<engine check>, 0 errors) after every row and
     bin/<gate>.sh build (MxBuild, output outside the project) at module close, before a test start and at
     Stage 6/7 close (skills/<fork-build-loop>.md). Interview mode: auto
Entry mode: requirements-driven
Build type: full
Environment: cloud container (Linux, 4 cores, no Docker daemon; HSQLDB only) (questions in chat, turn ends), assist
     (questions batched at gates) or auto (nobody answers; skills/interview-protocol.md says how ASSUMED is written). -->

## Decisions

| Stage | Decision | Status | Notes |
|---|---|---|---|
| P | Entry mode: requirements-driven, conversation as the source | CONFIRMED | brief §4 states it |
| P | Build type: full | CONFIRMED | brief §4 |
| P | Interview mode: auto (unattended) | CONFIRMED | brief §0.4 |
| P | Pipeline mode: balanced | ASSUMED | Assumed (auto-mode): balanced — rejected: high-speed (would skip per-page LOOK) |
| P | Unit tests default: no | ASSUMED | Assumed (auto-mode): no — rejected: yes (no unit-test lane on this route) |
| P | Marketplace modules: none expected | ASSUMED | Assumed (auto-mode): none — rejected: Marketplace imports (no PAT, unattended) |
| 0 | Goal: full build of the whole app (all 8 capabilities of triage.md), ordered People/roles → Catalogue → Loans+approval → Hand-out/return → Overdue → Overview+dashboard | ASSUMED | Assumed (auto-mode): whole app in that order — rejected: a first slice of request+approval only (brief §4 asks for a full build) |
| 0 | Extraction approach: N/A (no corpus) — BRDs written by hand from the brief §4 workshop summary | ASSUMED | Assumed (auto-mode): N/A, Path B/C by hand — rejected: build an extractor (nothing to extract: sources/IDEA.md is one sentence) |
| 0 | Interview mode recommended by source-sufficiency (SKETCH, 0 contradictions): auto | ASSUMED | Assumed (auto-mode): auto — rejected: steering (nobody answers tonight) |
| 0 | Missing-dependency policy: Postgres/Kafka/Business Events declared not-implemented; e-mail stubbed as in-app notification + log | ASSUMED | Assumed (auto-mode): stub/declare — rejected: acquire (no Docker daemon, no mail server) |
| 0 | Architecture scale: one app | ASSUMED | Assumed (auto-mode): one app — rejected: several apps (no trigger fired) |
| 1 | Extraction scope: in = all 12 use cases UC-01..UC-12 of docs/requirements/REQUIREMENTS.md (8 capabilities of triage.md); out = Postgres, Kafka, Business Events, real e-mail, SSO | ASSUMED | Assumed (auto-mode): that scope — rejected: narrowing to request+approval |
| 1 | Path A N/A (no code); Path B N/A (no documents beyond sources/IDEA.md); Path C = simulated BA workshop by the lead, declared by lead 2026-12-16 | ASSUMED | Assumed (auto-mode) — rejected: waiting for a real SME (none tonight) |
| 1 | A1 Roles: Employee, LineManager, ITDesk, Administrator | ASSUMED | Assumed (auto-mode): 4 roles — rejected: 3 roles with ITDesk as admin (user management needs a technical admin) |
| 1 | A2 One item per loan request (no multi-item baskets) | ASSUMED | Assumed (auto-mode): one item — rejected: basket of items (doubles the approval UI) |
| 1 | A3 Item status Available/Reserved/OnLoan/InRepair/Retired; request reserves the item | ASSUMED | Assumed (auto-mode) — rejected: date-based availability calendar (overkill for desk loans) |
| 1 | A4 Loan status Requested/Approved/Rejected/Cancelled/HandedOut/Returned/Overdue | ASSUMED | Assumed (auto-mode) — rejected: Overdue as a computed flag only (brief lists overdue as a lifecycle state) |
| 1 | A5 Person specialises System.User with FullName, Email, Department and a Manager association | ASSUMED | Assumed (auto-mode) — rejected: separate Employee entity linked to an account |
| 1 | A6 Approval by the requester's line manager only; never own request (BR-04, R-ROLE-2) | ASSUMED | Assumed (auto-mode) — rejected: any LineManager may approve |
| 1 | A7 Max loan period 90 days; start ≥ today; due ≥ start (BR-01, BR-02) | ASSUMED | Assumed (auto-mode): 90 days — rejected: 30 days |
| 1 | A8 Reject requires a comment (BR-05) | ASSUMED | Assumed (auto-mode) — rejected: optional comment |
| 1 | A9 Return condition Good → Available, Damaged → InRepair | ASSUMED | Assumed (auto-mode) — rejected: free-text condition only |
| 1 | A10 Overdue job daily; reminder = Notification to requester and manager, once per loan per day; IT desk can run it on demand | ASSUMED | Assumed (auto-mode) — rejected: real e-mail (no mail server) |
| 1 | A11 Line manager sees their team's loans in the overview; ITDesk sees all | ASSUMED | Assumed (auto-mode) — rejected: managers see nothing beyond tasks |
| 1 | A12 Items with loan history are retired, never deleted (BR-07) | ASSUMED | Assumed (auto-mode) — rejected: cascade delete |
| 1 | A13 Value in EUR on the item (needed later for reporting) | ASSUMED | Assumed (auto-mode) — rejected: no value field |
| 1 | A14 Demo users created at startup (one per role + a second employee), passwords never committed | ASSUMED | Assumed (auto-mode) — rejected: manual user creation |
| 2 | BRD grouping: 6 feature BRDs F001–F006 (people, catalogue, request+approval, hand-out/return, overdue, overview/dashboard) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-16T02:45Z; rejected: one BRD per module (would merge 4 Loans features) |
| 2 | BRD enrichment order: F001 → F002 → F003 → F004 → F005 → F006 (dependency order) | ASSUMED | consentBy: auto-mode; rejected: value-first (F003 first needs People/Catalogue anyway) |
| 2 | Optional artifacts for Stage 3: workflow-design (approval + loan lifecycle state diagram), swimlanes (3 personas) | ASSUMED | consentBy: auto-mode; rejected: none (lifecycle has 7 states and 3 roles) |
| 2 | Opt-in artifact workflow-design: 7-state loan lifecycle + approval workflow | ASSUMED | consentBy: auto-mode |
| 2 | Opt-in artifact swimlanes: Employee / LineManager / ITDesk lanes | ASSUMED | consentBy: auto-mode |
| 3 | Module structure: People, Catalogue, Loans (3 custom modules) + platform modules from the blank app | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-16T02:20Z; rejected: one module (mixes catalogue admin with loans) / five modules (overview+dashboard split off: no independent ownership) |
| 3 | Cross-module strategy: Loans references Catalogue.Item and People.Person by association; one-way dependencies | ASSUMED | consentBy: auto-mode; rejected: duplicated copies of item/person data |
| 3 | Workflow scope: native Mendix Workflow WF_LoanApproval for the manager approval (F003); lifecycle transitions in microflows | ASSUMED | consentBy: auto-mode; rejected: microflow-only approval (brief asks for a native workflow if the CLI can model it; `(skill 'mendix-workflows)` exists) |
| 3 | Agent-wiring scope: none detected (0 AI/LLM signals in F001–F006) | ASSUMED | consentBy: auto-mode |
| 3 | Person specialises Administration.Account (reuses FullName, Email, login) | ASSUMED | consentBy: auto-mode; rejected: Person specialising System.User directly (duplicates Account fields) |
| 3 | Target security / role model: Employee, LineManager, ITDesk, Administrator; XPath-scoped entity access (blueprint §6a); security level Production | ASSUMED | consentBy: auto-mode; rejected: page-only security |
| 3 | Volumes/NFRs: ~500 staff, ~1,000 items, ~5,000 loans/yr; paged Data Grid 2; indexes on Loan.Status/DueDate, Item.Status/AssetTag | ASSUMED | consentBy: auto-mode; rejected: no indexes |
| 3 | Integrations: none; e-mail stubbed (Notification + log) | ASSUMED | consentBy: auto-mode; rejected: Email Connector (no mail server) |
| 3 | Branding: no brand supplied → Atlas 4 defaults, primary #2457c5, status badge palette (design/ds.css) | ASSUMED | consentBy: auto-mode; rejected: ideation-library direction (nobody to choose) |
| 3 | Atlas layout: top-bar navigation (Atlas_TopBar) responsive | ASSUMED | consentBy: auto-mode; rejected: sidebar (few menu items per role) |
| 3 | Role homes: Employee → Loan_MyLoans; LineManager → Loan_MyTasks; ITDesk → Dashboard; Administrator → Person_Overview | ASSUMED | consentBy: auto-mode; rejected: one shared home |
| 3 | Platform target: responsive web, must work at 390 px | ASSUMED | consentBy: auto-mode; rejected: native mobile |
| 3 | Marketplace: none bought; every fit-gap row Native/Config/Build; Charts and Email Connector deliberately not used (fit-gap.md) | ASSUMED | consentBy: auto-mode |
| 3 | Boundaries approved / Stage 3 sign-off | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-16T02:20Z |
| 4 | Acceptance per module: gate check 0 errors per row, MxBuild PASS at close, journeys of TEST-PLAN green as every actor, LOOK at 1280+390 with 0 P1/P2 open | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-16T02:30Z; rejected: CE-error-free only |
| 4 | Environment / DTAP: local only (<engine run>, HSQLDB); release = portable package from bin/<gate>.sh build release | ASSUMED | consentBy: auto-mode; rejected: cloud deployment (out of scope) |
| 4 | Iteration granularity: one use case per BUILD row (1.17 rows/UC) | ASSUMED | consentBy: auto-mode; rejected: per-layer rows |
| 4 | StyleGallery UI module: no — tokens go straight into theme/web (row 00) | ASSUMED | consentBy: auto-mode; rejected: StyleGallery module (3 modules, small theme) |
| 4 | Build scope: everything in the plan, in plan order | ASSUMED | consentBy: auto-mode; rejected: subset |
| 4 | Build plan approved | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-16T02:30Z |
| 5 | Accepted divergence App shell/menu: active menu item not shown on landing or deep link (Atlas top-bar behaviour) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-16T03:55Z; rejected: custom nanoflow highlighting (fragile) |
| 5 | Administrator also sees the IT desk menu (Dashboard, Desk) — intended: the Administrator user role holds Loans.ITDesk | ASSUMED | consentBy: auto-mode; rejected: admin-only menu |
| 5 | Accepted divergence People/Person_Overview: the wireframe's "User name" column is not built — System.User.Name is not readable for the IT desk role (it rendered blank, LOOK round 1); the Administrator sees the user name on Person_New | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-16T04:10Z; rejected: widening System.User read (not possible from a module) |
| P | Ports: app 8082, MCP server 8092, admin 8292 | CONFIRMED | brief experiment context (8092 for 'anything else'; admin cannot share 8092 with MCP so it takes 8292, an 82xx port) |

## Change log

Feedback and change requests, one row each, written BEFORE any edit (`skills/change-intake.md`). Status: open → refined → agreed → applied → proven, or rejected (reason); Closed-by cites the commit, journey or test. Escape a `|` inside the ask as `\|`.

| CR | Date | Source | Verbatim ask | Class | Size | Entry artifact | Status | Closed-by |
|---|---|---|---|---|---|---|---|---|

## Open questions

| # | Question | Raised at | Status |
|---|---|---|---|

Skeleton proven 2026-12-16: 7 of 7 steps (docs/skeleton-proof.md), after the first module — deviation recorded.

## Rulings (unattended)

Ruling: whole app, ordered roles→catalogue→loans→hand-out→overdue→dashboard — brief asks for a full build — cost if wrong: reordering only
Ruling: no real e-mail; overdue reminder = in-app notification record + log — no mail server here — cost if wrong: one microflow activity

Ruling: admin port 8292 instead of 8092 — MCP server already holds 8092 — cost if wrong: none (one setting)

Ruling: Loan carries display copies (RequesterName, ItemName, ItemTag, CategoryName, ApproverName) and Person carries ManagerName — Data grid 2 columns and filters need an attribute, not an association path — cost if wrong: one rename migration, copies refreshed on save
Ruling: state changes serialise on a row lock (SUB_Item_Lock / SUB_Loan_Lock write first, then re-read) instead of optimistic locking — app rule 1 without an app-wide setting — cost if wrong: race test T-13/T-14 would fail; fix is local to two SUB_ flows
Ruling: approve/reject state changes run in the task page's button microflows (acting user from the session), the workflow outcomes only end the instance — rule 10 — cost if wrong: none for behaviour; workflow-count row 12 rewritten
Ruling: a second team (manager1 manages employee1) and an overdue fixture exist only under People.DemoMode — needed to prove BR-11 and UC-07 — cost if wrong: two demo users to remove
Ruling: phone width — grids keep their columns and scroll inside the grid (as the prototype does) — cost if wrong: per-grid column hiding at module polish

Waived artifact journeys: the journeys are Playwright code (tests/journeys.js, T-01..T-12, controls under CONTROL=1, race tests/race/race.js T-13/T-14) recording to tests/results.jsonl through tests/lib.js; no *.journey.json runner is installed in this project — Assumed (auto-mode): code journeys — rejected: duplicating them as JSON

## Assumptions (ASSUMED, unresolved)

None yet.
