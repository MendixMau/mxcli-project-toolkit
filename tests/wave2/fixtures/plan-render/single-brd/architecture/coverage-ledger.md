# Coverage ledger — F001 Purchase request approval (single-BRD form)

Generated from `architecture/build-plan.md` claims (Stage 4).

## BUILDABLE

| pointer | type | title | slice | writeMode | acceptance | status |
|---|---|---|---|---|---|---|
| `/domainEntities/2/*` (21) | leaf-set | Row 02 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/domainEntities/3/*` (14) | leaf-set | Row 03 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/domainEntities/4/*` (26) | leaf-set | Row 03 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/domainEntities/0/*` (64) | leaf-set | Row 03 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/domainEntities/1/*` (23) | leaf-set | Row 03 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/domainEntities/5/*` (34) | leaf-set | Row 03 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/actors/*` (6) | leaf-set | Row 03 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/14/*` (13) | leaf-set | Row 05 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/15/*` (13) | leaf-set | Row 05 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/16/*` (14) | leaf-set | Row 05 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/pages/7/*` (4) | leaf-set | Row 05 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/13/*` (4) | leaf-set | Row 06 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/0/*` (4) | leaf-set | Row 07 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/1/*` (4) | leaf-set | Row 07 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/2/*` (4) | leaf-set | Row 07 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/3/*` (4) | leaf-set | Row 07 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/4/*` (4) | leaf-set | Row 07 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/0/*` (15) | leaf-set | Row 08 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/1/*` (16) | leaf-set | Row 08 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/17/*` (13) | leaf-set | Row 08 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/pages/1/*` (4) | leaf-set | Row 08 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/pages/2/*` (4) | leaf-set | Row 08 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/18/*` (15) | leaf-set | CR-02 | 1 | Scheme apply | gate + journey T-11 | CLAIMED |
| `/useCases/19/*` (14) | leaf-set | CR-03 | 1 | Scheme apply | gate + journey T-12 | CLAIMED |
| `/pages/8/*` (4) | leaf-set | CR-03 | 1 | Scheme apply | gate + journey T-12 | CLAIMED |
| `/pages/3/*` (4) | leaf-set | Row 08 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/2/*` (19) | leaf-set | Row 09 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/3/*` (12) | leaf-set | Row 09 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/4/*` (17) | leaf-set | Row 09 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/5/*` (16) | leaf-set | Row 09 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/6/*` (15) | leaf-set | Row 09 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/5/*` (4) | leaf-set | Row 09 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/6/*` (4) | leaf-set | Row 09 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/7/*` (4) | leaf-set | Row 09 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/8/*` (4) | leaf-set | Row 09 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/7/*` (17) | leaf-set | Row 10 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/8/*` (13) | leaf-set | Row 10 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/pages/4/*` (4) | leaf-set | Row 10 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/pages/5/*` (4) | leaf-set | Row 10 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/10/*` (15) | leaf-set | Row 12 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/11/*` (15) | leaf-set | Row 12 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/13/*` (14) | leaf-set | Row 12 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/9/*` (4) | leaf-set | Row 12 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/10/*` (4) | leaf-set | Row 12 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/11/*` (4) | leaf-set | Row 12 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/9/*` (15) | leaf-set | Row 13 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/pages/6/*` (4) | leaf-set | Row 13 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/useCases/12/*` (18) | leaf-set | Row 14 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/microflows/12/*` (4) | leaf-set | Row 14 | 1 | Scheme apply | gate + journey | CLAIMED |
| `/pages/0/*` (4) | leaf-set | Row 14 | 1 | Scheme apply | gate + journey | CLAIMED |

## NON-BUILDABLE

| pointer | category | reason |
|---|---|---|
| `/id` | provenance | BRD identity |
| `/title` | provenance | BRD identity |
| `/modules/0` | provenance | module name, decided Stage 3 |
| `/provenance` | provenance | interview |
| `/sourceKB/0` | provenance | KB.md |
| `/openQuestions/0/* (5)` | interpretation | resolved by auto-mode (PROJECT.md ASSUMED rows); shaped rows 03, 09, 12 |
| `/openQuestions/1/* (5)` | interpretation | resolved by auto-mode (PROJECT.md ASSUMED rows); shaped rows 03, 09, 12 |
| `/openQuestions/2/* (5)` | interpretation | resolved by auto-mode (PROJECT.md ASSUMED rows); shaped rows 03, 09, 12 |
| `/openQuestions/3/* (5)` | interpretation | resolved by auto-mode (PROJECT.md ASSUMED rows); shaped rows 03, 09, 12 |
| `/openQuestions/4/* (5)` | interpretation | resolved by auto-mode (PROJECT.md ASSUMED rows); shaped rows 03, 09, 12 |
