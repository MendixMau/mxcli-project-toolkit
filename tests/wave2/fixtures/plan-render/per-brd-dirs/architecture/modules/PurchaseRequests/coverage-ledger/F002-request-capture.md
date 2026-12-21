# Coverage ledger — F002 (Purchase request capture with line items)

BRD: analysis/idea/knowledge-base/brd/F002-request-capture.brd.json. Generated from the build plan claims (architecture/build-plan.md).

## Table 1 — BUILDABLE

| pointer | type | title | slice | writeMode | acceptance | status |
|---|---|---|---|---|---|---|
| `/actors/0` | role | Requester | 1 | row 2 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 2 |
| `/useCases/0/* (14)` | useCases | UC201 | 1 | row 8 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 8 |
| `/useCases/1/* (10)` | useCases | UC202 | 1 | row 8 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 8 |
| `/useCases/2/* (11)` | useCases | UC203 | 1 | row 9 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 9 |
| `/domainEntities/0/* (69)` | domainEntities | PurchaseRequest | 1 | row 7 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 7 |
| `/domainEntities/1/* (28)` | domainEntities | LineItem | 1 | row 7 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 7 |
| `/domainEntities/2/* (6)` | domainEntities | RequestCounter | 1 | row 7 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 7 |
| `/enumerations/0/* (8)` | enumerations | RequestStatus | 1 | row 7 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 7 |
| `/enumerations/1/* (5)` | enumerations | ApprovalBand | 1 | row 7 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 7 |
| `/enumerations/2/* (8)` | enumerations | ItemCategory | 1 | row 7 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 7 |
| `/businessRules/0/* (4)` | businessRules | BR-02 | 1 | row 9 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 9 |
| `/businessRules/1/* (4)` | businessRules | BR-03 | 1 | row 8 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 8 |
| `/businessRules/2/* (4)` | businessRules | BR-06 | 1 | row 9 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 9 |
| `/businessRules/3/* (4)` | businessRules | BR-08 | 1 | row 8 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 8 |
| `/pages/0/* (3)` | pages | PurchaseRequest_NewEdit | 1 | row 8 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 8 |
| `/pages/1/* (3)` | pages | LineItem_NewEdit | 1 | row 8 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 8 |
| `/pages/2/* (3)` | pages | PurchaseRequest_Detail | 1 | row 10 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 10 |
| `/microflows/0/* (3)` | microflows | ACT_PurchaseRequest_New | 1 | row 8 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 8 |
| `/microflows/1/* (3)` | microflows | ACT_PurchaseRequest_Save | 1 | row 8 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 8 |
| `/microflows/2/* (3)` | microflows | ACT_LineItem_Save | 1 | row 8 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 8 |
| `/microflows/3/* (3)` | microflows | ACT_PurchaseRequest_Submit | 1 | row 9 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 9 |
| `/microflows/4/* (3)` | microflows | ACT_PurchaseRequest_Delete | 1 | row 8 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 8 |
| `/microflows/5/* (3)` | microflows | ACT_LineItem_Delete | 1 | row 8 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 8 |

## Table 2 — NON-BUILDABLE

| pointer | category | reason |
|---|---|---|
| `/id` | provenance | BRD metadata (id/title/provenance), not an app requirement |
| `/title` | provenance | BRD metadata (id/title/provenance), not an app requirement |
| `/modules/0` | interpretation | names the Mendix module PurchaseRequests; shaped the module rows of the build plan |
| `/sourceKB/0` | provenance | KB file the BRD came from |
| `/provenance` | provenance | BRD metadata (id/title/provenance), not an app requirement |
