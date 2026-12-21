# Coverage ledger — F001 (Master data: cost centres and users)

BRD: analysis/idea/knowledge-base/brd/F001-master-data.brd.json. Generated from the build plan claims (architecture/build-plan.md).

## Table 1 — BUILDABLE

| pointer | type | title | slice | writeMode | acceptance | status |
|---|---|---|---|---|---|---|
| `/actors/0` | role | Administrator | 1 | row 2 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 2 |
| `/useCases/0/* (12)` | useCases | UC101 | 1 | row 3 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 3 |
| `/useCases/1/* (9)` | useCases | UC102 | 1 | row 13 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 13 |
| `/domainEntities/0/* (19)` | domainEntities | CostCenter | 1 | row 3 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 3 |
| `/businessRules/0/* (4)` | businessRules | BR-07 | 1 | row 3 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 3 |
| `/pages/0/* (3)` | pages | CostCenter_Overview | 1 | row 3 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 3 |
| `/pages/1/* (3)` | pages | CostCenter_NewEdit | 1 | row 3 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 3 |
| `/microflows/0/* (6)` | microflows | ACT_CostCenter_Save | 1 | row 3 | per BRD acceptanceCriteria / TEST-PLAN | CLAIMED by row 3 |

## Table 2 — NON-BUILDABLE

| pointer | category | reason |
|---|---|---|
| `/id` | provenance | BRD metadata (id/title/provenance), not an app requirement |
| `/title` | provenance | BRD metadata (id/title/provenance), not an app requirement |
| `/modules/0` | interpretation | names the Mendix module MasterData; shaped the module rows of the build plan |
| `/sourceKB/0` | provenance | KB file the BRD came from |
| `/provenance` | provenance | BRD metadata (id/title/provenance), not an app requirement |
