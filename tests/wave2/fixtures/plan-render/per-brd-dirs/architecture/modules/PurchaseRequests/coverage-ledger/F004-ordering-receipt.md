# Coverage ledger — F004 (Ordering and receipt)

BRD: analysis/idea/knowledge-base/brd/F004-ordering-receipt.brd.json. Generated from the build plan claims (architecture/build-plan.md).

## Table 1 — BUILDABLE

| pointer | type | title | slice | writeMode | acceptance | status |
|---|---|---|---|---|---|---|
| `/actors/0` | role | Finance | 1 | row 2 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 2 |
| `/actors/1` | role | Requester | 1 | row 2 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 2 |
| `/useCases/0/* (10)` | useCases | UC401 | 1 | row 11 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 11 |
| `/useCases/1/* (10)` | useCases | UC402 | 1 | row 11 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 11 |
| `/businessRules/0/* (4)` | businessRules | BR-09 | 1 | row 11 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 11 |
| `/pages/0/* (3)` | pages | PurchaseRequest_Order | 1 | row 11 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 11 |
| `/microflows/0/* (3)` | microflows | ACT_PurchaseRequest_Order | 1 | row 11 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 11 |
| `/microflows/1/* (3)` | microflows | ACT_PurchaseRequest_Receive | 1 | row 11 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 11 |

## Table 2 — NON-BUILDABLE

| pointer | category | reason |
|---|---|---|
| `/id` | provenance | BRD metadata (id/title/provenance), not an app requirement |
| `/title` | provenance | BRD metadata (id/title/provenance), not an app requirement |
| `/modules/0` | interpretation | names the Mendix module PurchaseRequests; shaped the module rows of the build plan |
| `/sourceKB/0` | provenance | KB file the BRD came from |
| `/provenance` | provenance | BRD metadata (id/title/provenance), not an app requirement |
