# Build plan — PurchaseRequests (small tier, one module)

Source: BRD F001 (18 use cases), `architecture/blueprint.md`, `design/interaction-model.md`, wireframes in
`design/wireframes/`. Mendix 11.17.0 via Mendix CLI 0.0.7-beta (Scheme over MCP, `bin/mcp-call.py`). Row scripts
`scripts/<row>.scm` (the build loop's form; brd-to-build-plan's `scripts/<phase>/` folders are not used — one phase).
Small tier: 13 BUILD/BRIEF rows against a cap of 12 scripts — the walking skeleton is its own row (runbook Stage 5).

## Pending decisions

None open: every Stage 0–3 decision is an ASSUMED (auto-mode) row in PROJECT.md; the owner reviews them.

## Rows

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 00 | BUILD | `scripts/00-scaffold.scm` | project frame: security level production, sidebar layout, theme tokens from design/ds.css into theme/web, Default config (DTAP, HSQLDB, ports) | — | skills/mendixcli-idioms.md, skills/learned-constants-and-secrets.md | built |
| 01 | BRIEF | check `## Module brief — PurchaseRequests` below covers rows 02–12; extend it if thin | module brief | 00 | skills/module-brief.md | built |
| 02 | BUILD | `scripts/02-skeleton.scm` (walking skeleton: Supplier + access, ACT_Supplier_Save, Admin_Home suppliers tab, nav item, demo admin) | Supplier entity, Admin_Home (first section), navigation item, skeleton journey T-00 | 01 | skills/walking-skeleton.md, skills/mendixcli-idioms.md, skills/mendixcli-gotchas.md, skills/security-is-not-a-later-script.md | built |
| 03 | BUILD | `scripts/03-domain.scm` | enums RequestStatus, StepLevel, StepStatus; entities Department, Employee, PurchaseRequest, LineItem, ApprovalStep, DashboardCounts (NP); associations; module roles + user roles; entity access co-located | 02 | skills/mendixcli-idioms.md, skills/mendixcli-gotchas.md, skills/security-is-not-a-later-script.md | built |
| 04 | PROVE | `(role-matrix 'PurchaseRequests)` + `(access-view 'PurchaseRequests)` + `bin/mendix-gate.sh build 03-domain` | every entity has the grants of the blueprint matrix; status/total/decision members ReadOnly for every role; MxBuild 0 errors (XPath) | 03 | skills/security-is-not-a-later-script.md | built |
| 05 | BUILD | `scripts/05-masterdata.scm` | Admin_Home tabs (suppliers, departments, employees) + Supplier_/Department_/Employee_Edit popups + their save flows | 04 | skills/mendixcli-idioms.md, skills/ui-preflight-pages.md, skills/design-spacing.md, skills/ui-loop.md | built |
| 06 | BUILD | `scripts/06-seed.scm` | ASU_SeedDemoData (idempotent: departments, suppliers, employees, accounts, requests in every status) + demo users (DEMO_PW) | 05 | skills/fixture-seeding.md, skills/mendixcli-idioms.md, skills/mendixcli-gotchas.md, skills/mendixcli-app-rules.md, skills/microflow-preflight.md | built |
| 07 | BUILD | `scripts/07-capture-flows.scm` | ACT_Request_New, ACT_Request_SaveDraft, ACT_LineItem_Save, ACT_LineItem_Delete, SUB_Request_RecalcTotal, VAL_ rules R-09/R-10 | 03 | skills/mendixcli-idioms.md, skills/mendixcli-gotchas.md, skills/mendixcli-app-rules.md, skills/microflow-preflight.md | built |
| 08 | BUILD | `scripts/08-capture-pages.scm` | MyRequests, Request_Edit, LineItem_Edit | 07 | skills/mendixcli-idioms.md, skills/ui-preflight-pages.md, skills/design-spacing.md, skills/ui-loop.md | built |
| 09 | BUILD | `scripts/09-workflow.scm` | workflow RequestApproval (2 user tasks, decision, 4 call-microflows, targeting microflows), Request_ApprovalTask page, ACT_Request_Submit (call-workflow), ACT_Request_Cancel (abort), ACT_Step_Approve, ACT_Step_Reject (assign + complete-task) | 08 | skills/workflow-structure-rules.md, skills/mendixcli-idioms.md, skills/mendixcli-gotchas.md, skills/mendixcli-app-rules.md | built |
| 10 | BUILD | `scripts/10-hub-pages.scm` | Request_Detail hub (stepper, lines, timeline, role actions), Decision_Popup, Approvals_Inbox | 09 | skills/mendixcli-idioms.md, skills/ui-preflight-pages.md, skills/design-spacing.md, skills/ui-loop.md | built |
| 11 | RUN | `(start-app! 'keep-data)`; journeys T-01..T-04 (tests/) | J1, J2, J3, J4 pass as each actor | 10 | skills/journey-proof.md | built |
| 12 | BUILD | `scripts/12-finance.scm` | ACT_Request_PlaceOrder, ACT_Request_RecordReceipt, ACT_Request_CopyToDraft, Order_Popup, Receipt_Popup | 10 | skills/mendixcli-idioms.md, skills/mendixcli-gotchas.md, skills/mendixcli-app-rules.md, skills/microflow-preflight.md | built |
| 13 | BUILD | `scripts/13-overview.scm` | Request_Overview with filters (status, department, supplier, amount range, text) | 12 | skills/mendixcli-idioms.md, skills/ui-preflight-pages.md, skills/design-spacing.md, skills/ui-loop.md | built |
| 14 | BUILD | `scripts/14-dashboard-nav.scm` | DS_Dashboard_Counts, Dashboard (role panels), home pages per role, sidebar menu final | 13 | skills/mendixcli-idioms.md, skills/ui-preflight-pages.md, skills/design-spacing.md, skills/ui-loop.md | built |
| 15 | HARNESS | `bin/mendix-gate.sh build PurchaseRequests`, then LOOK + CONFIRM per `module-review.md` (all journeys T-01..T-08, wiring sweep) | module summary no FAULT; review states N of N pages reviewed | 14 | skills/module-review.md, skills/testing-shape.md, skills/wiring-sweep.md | built |
| 16 | HARNESS | `process-coherence-pass.md` over the whole app (one module: the persona chain J1–J6 across pages) | J1..J6 chain end to end | 15 | skills/process-coherence-pass.md | built |
| CR-01 | BUILD | `scripts/CR-01-cost-centre.scm` | PurchaseRequest.CostCentre + access (Requester write while Draft), editor + request page field, Submit rule R-24; journey T-10 | 14 | skills/change-intake.md, skills/mendixcli-idioms.md | built |
| CR-02 | BUILD | `scripts/CR-02-cfo-approver.scm` | role CFO + grants, WF_CreateCfoStep/WF_Target_Cfo, CfoApproval user task after the director's Approve, decider check per level, role-aware inbox source DS_Inbox_Steps, CFO demo seed; journey T-11 | CR-01 | skills/change-intake.md, skills/workflow-structure-rules.md, skills/mendixcli-idioms.md | built |
| CR-03 | BUILD | `scripts/CR-03-team-requests.scm` | page Team_Requests (grid: number, title, requester, total, status; row → Request_Detail), Approver read rule on PurchaseRequest/LineItem/ApprovalStep for team requests, nav item for Approver, page access; journey T-12 | CR-02 | skills/change-intake.md, skills/mendixcli-idioms.md | built (+ CR-03b grid format) |
| 20a | FIX | `scripts/20a-after-decision.scm` | judge J-05: Approve/Reject close the popup and the detail page behind it | CR-03 | skills/learned-popup-feedback-pattern.md | built |
| 20b | FIX | `scripts/20b-qty-align.scm` | judge J-03: Qty right-aligned in line grids | CR-03 | — | built |
| 20c | FIX | `app/theme/web/_purchaserequests.scss` | judge J-01/J-02 (P1): grids scroll with readable columns at 601-1100 px; list grids become one card per row at ≤ 600 px | CR-03 | skills/ui-preflight-pages.md | built |
| 20d | FIX | `app/theme/web/_purchaserequests.scss` | final LOOK 2: All requests and My team's requests as cards at ≤ 600 px (filters kept on top), totals right in cards, Dashboard panel cells wrap | CR-03 | skills/ui-preflight-pages.md | built |
| 20e | FIX | `app/theme/web/_purchaserequests.scss` | judge 2 J-01 (P1): lines grids and Administration grids as labelled cards at ≤ 600 px; tablet cells 96 px min; J-05: the reason's validation message no longer moves the Reject button | CR-03 | skills/ui-preflight-pages.md | built |
| 17 | RUN | `bin/gate-check.sh . 5` | 0 PENDING Stage 5 obligations (or waived with reason) | 16 | none | built |

## Claims per row (coverage ledger input, brd-to-build-plan.md Step 5b)

Row 02
claims:
  /domainEntities/2/* (21)

Row 03
claims:
  /domainEntities/3/* (14)
  /domainEntities/4/* (26)
  /domainEntities/0/* (64)
  /domainEntities/1/* (23)
  /domainEntities/5/* (34)
  /actors/* (6)

Row 05
claims:
  /useCases/14/* (13)
  /useCases/15/* (13)
  /useCases/16/* (14)
  /pages/7/* (4)

Row 06
claims:
  /microflows/13/* (4)

Row 07
claims:
  /microflows/0/* (4)
  /microflows/1/* (4)
  /microflows/2/* (4)
  /microflows/3/* (4)
  /microflows/4/* (4)

Row 08
claims:
  /useCases/0/* (15)
  /useCases/1/* (16)
  /useCases/17/* (13)
  /pages/1/* (4)
  /pages/2/* (4)
  /pages/3/* (4)

Row 09
claims:
  /useCases/2/* (19)
  /useCases/3/* (12)
  /useCases/4/* (17)
  /useCases/5/* (16)
  /useCases/6/* (15)
  /microflows/5/* (4)
  /microflows/6/* (4)
  /microflows/7/* (4)
  /microflows/8/* (4)

Row 10
claims:
  /useCases/7/* (17)
  /useCases/8/* (13)
  /pages/4/* (4)
  /pages/5/* (4)

Row 12
claims:
  /useCases/10/* (15)
  /useCases/11/* (15)
  /useCases/13/* (14)
  /microflows/9/* (4)
  /microflows/10/* (4)
  /microflows/11/* (4)

Row 13
claims:
  /useCases/9/* (15)
  /pages/6/* (4)

Row 14
claims:
  /useCases/12/* (18)
  /microflows/12/* (4)
  /pages/0/* (4)


Row CR-02
claims:
  /useCases/18/* (15)

Row CR-03
claims:
  /useCases/19/* (14)
  /pages/8/* (4)

## Workflow constructs (brd-to-build-plan.md "construct row", workflow-structure-rules §11)

| Construct (from the diagram) | Status | Where it gets built |
|---|---|---|
| start + 2 single user tasks with outcomes Approve/Reject | writable (`create-workflow!`) | row 09 |
| microflow-users targeting (manager; directors) | writable | row 09 |
| decision on `$WorkflowContext/TotalAmount > 5000` (Boolean) | writable | row 09 |
| 4 call-microflow activities (create steps, mark approved/rejected) | writable | row 09 |
| 4 end events | writable | row 09 |
| abort from a microflow (cancel) | writable (`WorkflowOperationAction`) | row 09 |

6 constructs in the diagram, 6 placed in row 09; none hand-add.

## Module brief — PurchaseRequests

### Pointers
BRD `analysis/idea/knowledge-base/brd/F001-purchase-requests.brd.json`; `docs/requirements/REQUIREMENTS.md`;
`architecture/blueprint.md` (access matrix); `design/interaction-model.md`; `design/wireframes/*.html`.

### Roles & journeys
Requester (Anna, Bob, Carla), Approver = line manager (Mark for Anna and Bob; Diana for Carla), Director (Diana),
Finance (Fiona), Administrator (Alex). Journeys J1–J6 (blueprint).

### Screens per role
Requester: Dashboard, MyRequests, Request_Edit, LineItem_Edit, Request_Detail. Approver: + Approvals_Inbox,
Decision_Popup. Director: + Request_Overview. Finance: Dashboard, Request_Overview, Request_Detail, Order_Popup,
Receipt_Popup. Administrator: everything read + Admin_Home and its popups.

### Access table (co-located grants)
| Element | Requester | Approver | Director | Finance | Administrator |
|---|---|---|---|---|---|
| PurchaseRequest | R own; W Title/Description/NeededBy/Supplier while Draft own; C via ACT_Request_New only | R own + [steps assigned to me] | R [Status != Draft] | R [Status != Draft] | R all |
| LineItem | R/C/D own request while Draft; W Description/Quantity/UnitPrice | R (request readable) | R | R | R |
| ApprovalStep | R own request | R [Approver = me or own request]; W Comment | R; W Comment | R | R |
| Employee | R | R | R | R | R/W/C/D |
| Supplier, Department | R | R | R | R | R/W/C/D |
| Status, TotalAmount, Number, dates, PONumber, decisions | read-only for every role; written by microflows only |
| ACT_Request_*/ACT_LineItem_* | Requester | Requester | Requester | — | — |
| ACT_Step_Approve/Reject | — | Approver | Director | — | — |
| ACT_Request_PlaceOrder/RecordReceipt | — | — | — | Finance | — |
| Admin save flows | — | — | — | — | Administrator |
| Pages | per "Screens per role" | | | | |

### Field-level validation & edge cases
R-09 (submit), R-10 (line), R-12 (PO number, receipt date ≥ ordered); title ≤ 100, description ≤ 2,000, reason ≤ 500,
comment ≤ 500; supplier must be Active; R-05 SoD messages: "You cannot approve your own request", "The director step
needs a different approver than the manager step"; R-06 "You have no line manager set up — ask an administrator".

### Golden-path data effects
Submit → Status Submitted, SubmittedOn set, one ApprovalStep (Manager, Pending, Approver = line manager), a running
workflow. Approve (≤ 5,000) → step Approved, request Approved, DecidedOn. Approve (> 5,000) → manager step Approved,
director step Pending. Reject → Rejected + RejectionReason. Place order → Ordered, PONumber, OrderedOn. Receipt →
Received, ReceivedOn. Cancel → Cancelled, pending steps Cancelled, workflow aborted.

### Test plan
Shape: journeys (Playwright, `tests/lib.js`) as every actor + read-back as a second role (no DB instrument on
HSQLDB). Unit tests: no (intake Q13). Base set: rows 07, 09, 12, 14. Journeys: `docs/progress/TEST-PLAN.md`
(T-00..T-08). Unhappy and monkey: one final pass at Stage 6, never per module.

### Interactive elements (wiring sweep denominator)
Every button and link of the 7 wireframes' binding tables (`table.bind` rows), counted at module close.

### Pages to LOOK at
Dashboard, MyRequests, Request_Edit, LineItem_Edit, Request_Detail, Decision_Popup, Order_Popup, Receipt_Popup,
Approvals_Inbox, Request_Overview, Admin_Home (+3 popups), Request_ApprovalTask: 15 pages, at 1280 and 390.

### Domain summary
`(entity-view 'PurchaseRequests.PurchaseRequest)` etc.; six persistent entities + DashboardCounts (non-persistent).

### Build skills to read first
skills/mendixcli-idioms.md, skills/mendixcli-gotchas.md, skills/mendixcli-app-rules.md,
skills/security-is-not-a-later-script.md, skills/workflow-structure-rules.md, skills/ui-preflight-pages.md,
skills/design-spacing.md, skills/ui-loop.md, skills/fixture-seeding.md, skills/journey-proof.md; server skills
`mendix`, `mendix-domain-model`, `mendix-microflows`, `mendix-pages`, `mendix-security`, `mendix-workflows`.

### Write-route plan
Every element is written by Scheme forms through `bin/mcp-call.py apply` (lead only). Theme SCSS files are written
on disk (`theme/web/*.scss`), no form needed. Nothing is hand-added.

### Document folder plan
Module `PurchaseRequests` folders: `Requests` (pages, ACT_ flows), `Approval` (workflow, WF_, ACT_Step_, inbox,
task page), `Finance`, `MasterData` (Admin pages and flows), `Dashboard`, `Startup` (ASU_).

### Build steps
Rows 02–14 above, one script each; CR-01-1: cost centre (R-24) on PurchaseRequest, Request_Edit, Request_Detail, ACT_Request_Submit; Reads = the views of the elements the row depends on.

### Cross-module dependencies & integrations
System.User, System.WorkflowUserTask, Administration.Account (demo accounts). No integrations.

### Arch constraints
App rule 10: acting user from `$currentUser`. Status never client-writable. Indexes on Status, Number.

### Ready-check
- [x] Every screen has a wireframe file that exists (7 files, popups share parents: design/target-ui.md)
- [x] Access table covers every page, microflow, and entity to be built
- [x] No open business question blocks the elements in this build phase
- [x] Write route stated for every element that no Scheme form writes (none)
- [x] Folder plan names the module's feature groups and covers every document to be built
- [x] Build steps has a row for every document to be built in this phase
- [x] Test plan complete: shape declared, base set named, journeys with data effects
- [x] Build skills to read first is filled in
