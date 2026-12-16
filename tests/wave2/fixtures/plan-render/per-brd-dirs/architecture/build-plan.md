# Build plan — PurchaseRequests

Dependency-ordered, grants co-located with the element they protect. Source: BRDs F001–F005, blueprint, fit-gap.
Granularity: 9 BUILD rows for 14 use cases (0.64 rows per use case, inside 0.5–1.5).

## Pending decisions

None open. All Stage 0–3 decisions are ASSUMED by auto-mode (PROJECT.md) for the user to confirm after the run.

## Marketplace imports

None (fit-gap: no Buy rows).

## Workflow constructs (workflow-structure-rules.md §11/§12)

| Construct (from the diagram) | §11 status | Where it gets built |
|---|---|---|
| 3 single user tasks + Approve/Reject outcomes, microflow targeting | writable by `create-workflow!` (server skill mendix-workflows) | row 9 |
| 2 decisions on enumeration Band | writable | row 9 |
| 6 call-microflow activities (WF_SetApproved/_Rejected) | writable | row 9 |
| 6 end events | writable | row 9 |

Denominator: 4 construct kinds in the diagram, 4 rows above, all in row 9; no hand-add row needed.

## Rows

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 1 | BRIEF | check/create architecture/modules/MasterData/module-brief.md | MasterData brief covering rows 2-5 | — | module-brief.md | built |
| 2 | BUILD | `init-project.sh --blank PurchaseRequests`; `scripts/02-scaffold.scm` | app PurchaseRequests (11.17), modules MasterData + PurchaseRequests, security Production, user roles Requester/Approver/SeniorApprover/Finance/Administrator + module roles, layout + navigation profile, workflow user entity | 1 | mendixcli-idioms.md, mendixcli-gotchas.md, security-is-not-a-later-script.md | built |

claims:
  F001/actors/0
  F002/actors/0
  F003/actors/0
  F003/actors/1
  F003/actors/2
  F004/actors/0
  F004/actors/1
  F005/actors/0
  F005/actors/1
  F005/actors/2
  F005/actors/3
  F005/actors/4

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 3 | BUILD | `scripts/03-costcenter.scm` (walking skeleton) | MasterData.CostCenter + access, ACT_CostCenter_Save, CostCenter_Overview, CostCenter_NewEdit, nav item, admin demo user | 2 | walking-skeleton.md, security-is-not-a-later-script.md, ui-preflight-pages.md, design-spacing.md | built |

claims:
  F001/useCases/0/* (12)
  F001/domainEntities/0/* (19)
  F001/businessRules/0/* (4)
  F001/pages/0/* (3)
  F001/pages/1/* (3)
  F001/microflows/0/* (6)

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 4 | RUN | `(start-app! 'keep-data)`, curl `dist/pages/MasterData.CostCenter_Overview.js`, journey T-08, one shot | docs/skeleton-proof.md: N of N skeleton steps proven | 3 | walking-skeleton.md, ui-loop.md | built |
| 5 | HARNESS | `bin/mendix-gate.sh build MasterData`, then LOOK + CONFIRM per module-review.md | MasterData closed: build PASS, N of N pages reviewed | 4 | module-review.md | built |
| 6 | BRIEF | check/create architecture/modules/PurchaseRequests/module-brief.md | PurchaseRequests brief covering rows 7-15 | 5 | module-brief.md | built |
| 7 | BUILD | `scripts/07-pr-domain.scm` | PurchaseRequest, LineItem, ApprovalDecision, RequestCounter, enumerations, associations, access rules per role (BR-10) | 6 | security-is-not-a-later-script.md, mendixcli-idioms.md | built |

claims:
  F002/domainEntities/0/* (69)
  F002/domainEntities/1/* (28)
  F002/domainEntities/2/* (6)
  F002/enumerations/0/* (8)
  F002/enumerations/1/* (5)
  F002/enumerations/2/* (8)
  F003/domainEntities/0/* (28)
  F003/enumerations/0/* (5)
  F003/enumerations/1/* (4)
  F005/businessRules/0/* (4)

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 8 | BUILD | `scripts/08-pr-capture.scm` | ACT_PurchaseRequest_New/_Save/_Delete, ACT_LineItem_New/_Save/_Delete, PurchaseRequest_NewEdit, LineItem_NewEdit | 7 | ui-preflight-pages.md, learned-popup-feedback-pattern.md, design-spacing.md | built |

claims:
  F002/useCases/0/* (14)
  F002/useCases/1/* (10)
  F002/businessRules/1/* (4)
  F002/businessRules/3/* (4)
  F002/pages/0/* (3)
  F002/pages/1/* (3)
  F002/microflows/0/* (3)
  F002/microflows/1/* (3)
  F002/microflows/2/* (3)
  F002/microflows/4/* (3)
  F002/microflows/5/* (3)

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 9 | BUILD | `scripts/09-pr-workflow.scm` | ACT_PurchaseRequest_Submit, workflow PR_Approval, WF_Targets_Approver/_Senior/_Finance, WF_SetApproved/_Rejected | 8 | workflow-structure-rules.md, microflow-preflight.md | built |

claims:
  F002/useCases/2/* (11)
  F002/businessRules/0/* (4)
  F002/businessRules/2/* (4)
  F002/microflows/3/* (3)
  F003/businessRules/0/* (4)
  F003/businessRules/1/* (4)
  F003/microflows/2/* (3)
  F003/workflows/0/* (4)

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 10 | BUILD | `scripts/10-pr-task.scm` | PurchaseRequest_ApproveTask, ACT_Task_Approve/_Reject, PurchaseRequest_Detail with history | 9 | learned-popup-navigation.md, ui-preflight-pages.md | built |

claims:
  F002/pages/2/* (3)
  F003/useCases/0/* (13)
  F003/useCases/1/* (9)
  F003/useCases/2/* (9)
  F003/useCases/3/* (13)
  F003/businessRules/2/* (4)
  F003/pages/0/* (3)
  F003/microflows/0/* (3)
  F003/microflows/1/* (3)

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 11 | BUILD | `scripts/11-pr-order.scm` | ACT_PurchaseRequest_Order/_Receive, PurchaseRequest_Order popup | 10 | learned-popup-feedback-pattern.md | built |

claims:
  F004/useCases/0/* (10)
  F004/useCases/1/* (10)
  F004/businessRules/0/* (4)
  F004/pages/0/* (3)
  F004/microflows/0/* (3)
  F004/microflows/1/* (3)

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 12 | BUILD | `scripts/12-pr-overview.scm` | PurchaseRequest_Overview, PurchaseRequest_MyOverview, Dashboard, DS_Dashboard_Stats, task inbox, navigation + role home pages | 10 | ui-preflight-pages.md, design-spacing.md | built |

claims:
  F005/useCases/0/* (14)
  F005/useCases/1/* (9)
  F005/useCases/2/* (14)
  F005/domainEntities/0/* (18)
  F005/domainEntities/1/* (17)
  F005/pages/0/* (3)
  F005/pages/1/* (3)
  F005/pages/2/* (3)
  F005/microflows/0/* (3)

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 13 | BUILD | `scripts/13-demo-users.scm` | demo users per role (REQUIREMENTS.md §10), seed cost centres | 12 | fixture-seeding.md | built |

claims:
  F001/useCases/1/* (9)

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 14 | RUN | `(start-app! 'keep-data)`; `node tests/journeys.js` T-01..T-12 | journeys J1-J8 green as every actor | 11, 13 | journey-proof.md, unhappy-path-testing.md | built |
| 15 | HARNESS | `bin/mendix-gate.sh build PurchaseRequests`, then LOOK + CONFIRM per module-review.md | PurchaseRequests closed: build PASS, N of N pages reviewed | 14 | module-review.md, wiring-sweep.md | built |
| 16 | HARNESS | process-coherence-pass.md on MasterData + PurchaseRequests | cross-module chain J1→J5 over CostCenter | 5, 15 | process-coherence-pass.md | built |
| 17 | RUN | `gate-check.sh . 5` | every Stage 5 obligation discharged or waived: 0 PENDING | 16 | none | built |

## Role-to-access table

| Element | Requester | Approver | SeniorApprover | Finance | Administrator |
|---|---|---|---|---|---|
| MasterData.CostCenter | read | read | read | read | CRUD |
| PurchaseRequest | create; read/write own while Draft; delete own Draft | read all | read all | read all; write order fields | read all |
| LineItem | CRUD own while parent Draft | read | read | read | read |
| ApprovalDecision | read own requests | read; create via task | read; create via task | read; create via task | read |
| RequestCounter | none (microflows only) | none | none | none | none |
| DashboardStats, StatusSummary (NP) | read/write | read/write | read/write | read/write | read/write |
| PR_Approval workflow tasks | — | Approver task | Senior task | Finance task | — |
| Pages NewEdit, LineItem_NewEdit, MyOverview | yes | yes | yes | yes | — |
| Pages Overview (all) | — | yes | yes | yes | yes |
| Page ApproveTask | — | yes | yes | yes | — |
| Page Order | — | — | — | yes | — |
| Pages Detail, Dashboard | yes | yes | yes | yes | yes |
| CostCenter pages | — | — | — | — | yes |
| ACT_* microflows | as their page | as their page | as their page | as their page | as their page |

## Demo users

REQUIREMENTS.md §10: demo_requester, demo_approver, demo_senior, demo_finance, demo_admin (passwords only in the model, never in docs).

## Navigation

Sidebar: Dashboard (all), My requests (Requester), All requests (Approver/Senior/Finance/Admin), Cost centres (Admin), Accounts (Admin). Home page: Dashboard for every role.

