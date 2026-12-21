# Coverage ledger — F005 (Overview with filters and dashboard)

BRD: analysis/idea/knowledge-base/brd/F005-overview-dashboard.brd.json. Generated from the build plan claims (architecture/build-plan.md).

## Table 1 — BUILDABLE

| pointer | type | title | slice | writeMode | acceptance | status |
|---|---|---|---|---|---|---|
| `/actors/0` | role | Requester | 1 | row 2 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 2 |
| `/actors/1` | role | Approver | 1 | row 2 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 2 |
| `/actors/2` | role | SeniorApprover | 1 | row 2 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 2 |
| `/actors/3` | role | Finance | 1 | row 2 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 2 |
| `/actors/4` | role | Administrator | 1 | row 2 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 2 |
| `/useCases/0/* (14)` | useCases | UC501 | 1 | row 12 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 12 |
| `/useCases/1/* (9)` | useCases | UC502 | 1 | row 12 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 12 |
| `/useCases/2/* (14)` | useCases | UC503 | 1 | row 12 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 12 |
| `/domainEntities/0/* (18)` | domainEntities | DashboardStats | 1 | row 12 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 12 |
| `/domainEntities/1/* (17)` | domainEntities | StatusSummary | 1 | row 12 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 12 |
| `/businessRules/0/* (4)` | businessRules | BR-10 | 1 | row 7 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 7 |
| `/pages/0/* (3)` | pages | PurchaseRequest_Overview | 1 | row 12 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 12 |
| `/pages/1/* (3)` | pages | PurchaseRequest_MyOverview | 1 | row 12 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 12 |
| `/pages/2/* (3)` | pages | Dashboard | 1 | row 12 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 12 |
| `/microflows/0/* (3)` | microflows | DS_Dashboard_Stats | 1 | row 12 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 12 |

## Table 2 — NON-BUILDABLE

| pointer | category | reason |
|---|---|---|
| `/id` | provenance | BRD metadata (id/title/provenance), not an app requirement |
| `/title` | provenance | BRD metadata (id/title/provenance), not an app requirement |
| `/modules/0` | interpretation | names the Mendix module PurchaseRequests; shaped the module rows of the build plan |
| `/sourceKB/0` | provenance | KB file the BRD came from |
| `/provenance` | provenance | BRD metadata (id/title/provenance), not an app requirement |
