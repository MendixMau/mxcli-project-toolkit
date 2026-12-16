# Coverage ledger — F003 (Approval by amount band (native workflow))

BRD: analysis/idea/knowledge-base/brd/F003-approval-workflow.brd.json. Generated from the build plan claims (architecture/build-plan.md).

## Table 1 — BUILDABLE

| pointer | type | title | slice | writeMode | acceptance | status |
|---|---|---|---|---|---|---|
| `/actors/0` | role | Approver | 1 | row 2 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 2 |
| `/actors/1` | role | SeniorApprover | 1 | row 2 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 2 |
| `/actors/2` | role | Finance | 1 | row 2 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 2 |
| `/useCases/0/* (13)` | useCases | UC301 | 1 | row 10 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 10 |
| `/useCases/1/* (9)` | useCases | UC302 | 1 | row 10 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 10 |
| `/useCases/2/* (9)` | useCases | UC303 | 1 | row 10 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 10 |
| `/useCases/3/* (13)` | useCases | UC304 | 1 | row 10 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 10 |
| `/domainEntities/0/* (28)` | domainEntities | ApprovalDecision | 1 | row 7 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 7 |
| `/enumerations/0/* (5)` | enumerations | ApprovalStep | 1 | row 7 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 7 |
| `/enumerations/1/* (4)` | enumerations | DecisionOutcome | 1 | row 7 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 7 |
| `/businessRules/0/* (4)` | businessRules | BR-01 | 1 | row 9 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 9 |
| `/businessRules/1/* (4)` | businessRules | BR-04 | 1 | row 9 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 9 |
| `/businessRules/2/* (4)` | businessRules | BR-05 | 1 | row 10 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 10 |
| `/pages/0/* (3)` | pages | PurchaseRequest_ApproveTask | 1 | row 10 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 10 |
| `/microflows/0/* (3)` | microflows | ACT_Task_Approve | 1 | row 10 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 10 |
| `/microflows/1/* (3)` | microflows | ACT_Task_Reject | 1 | row 10 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 10 |
| `/microflows/2/* (3)` | microflows | WF_SetStatus | 1 | row 9 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 9 |
| `/workflows/0/* (4)` | workflows | PR_Approval | 1 | row 9 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 9 |

## Table 2 — NON-BUILDABLE

| pointer | category | reason |
|---|---|---|
| `/id` | provenance | BRD metadata (id/title/provenance), not an app requirement |
| `/title` | provenance | BRD metadata (id/title/provenance), not an app requirement |
| `/modules/0` | interpretation | names the Mendix module PurchaseRequests; shaped the module rows of the build plan |
| `/sourceKB/0` | provenance | KB file the BRD came from |
| `/provenance` | provenance | BRD metadata (id/title/provenance), not an app requirement |
