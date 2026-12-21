# Build Plan — LoanBox

Three modules. Row kinds: BRIEF / BUILD / PROVE / RUN / HARNESS. Max loan length 14 days (ASSUMED).

## Phase 1 — Catalogue

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 1 | BRIEF | Check `architecture/modules/Catalogue/module-brief.md` covers phase 1 | brief exists and is current | — | `module-brief.md` | not built |
| 2 | BUILD | `01-catalogue-domain.mdl` | Item, enums ItemCategory/ItemCondition, module roles, grants | 1 | `learned-mdl-preflight.md` | not built |
claims:
  /domainEntities/0/attributes/* (5)
| 3 | BUILD | `02-catalogue-pages.mdl` | Item_Browse, Item_Admin, Item_NewEdit, ACT_Item_Save | 2 | `ui-preflight-pages.md` | not built |
claims:
  /useCases/0/mainFlow/* (3)
  /useCases/1/mainFlow/* (4)

## Phase 2 — Loans

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 4 | BRIEF | Check `architecture/modules/Loans/module-brief.md` covers phase 2 | brief exists and is current | 3 | `module-brief.md` | not built |
| 5 | BUILD | `03-loans-domain.mdl` | LoanRequest, enum LoanStatus, associations to Item and Account, grants | 4 | `learned-mdl-preflight.md` | not built |
claims:
  /domainEntities/0/attributes/* (4)
| 6 | BUILD | `04-loans-flows.mdl` | ACT_Loan_Submit, Approve, Reject, CheckOut, CheckIn | 5 | `learned-microflow-patterns.md` | not built |
claims:
  /useCases/2/mainFlow/* (4)
  /useCases/3/mainFlow/* (3)
| 7 | BUILD | `05-loans-pages.mdl` | Loan_Request, Loan_My, Loan_Queue, Loan_Desk | 6 | `ui-preflight-pages.md` | not built |
claims:
  /useCases/0/mainFlow/* (4)
  /useCases/1/mainFlow/* (2)
  /useCases/4/mainFlow/* (2)

## Phase 3 — Notifications

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 8 | BRIEF | Check `architecture/modules/Notifications/module-brief.md` covers phase 3 | brief exists and is current | 7 | `module-brief.md` | not built |
| 9 | BUILD | `06-notifications.mdl` | Notification entity, SUB_Notify, Notification_My page, scheduled event SE_MarkOverdue | 8 | `learned-microflow-patterns.md` | not built |
claims:
  /useCases/0/mainFlow/* (3)
  /useCases/1/mainFlow/* (3)
| 10 | PROVE | `mxcli check` + mxbuild on all scripts | 0 errors | 9 | `check-syntax.md` | not built |
| 11 | HARNESS | `bin/verify-module.sh Catalogue`, then LOOK + CONFIRM per `module-review.md` | Catalogue summary no FAULT, N of N pages reviewed | 3 | `module-review.md` | not built |
| 12 | HARNESS | `bin/verify-module.sh Loans`, then LOOK + CONFIRM per `module-review.md` | Loans summary no FAULT | 7 | `module-review.md` | not built |
| 13 | HARNESS | `bin/verify-module.sh Notifications`, then LOOK + CONFIRM per `module-review.md` | Notifications summary no FAULT | 9 | `module-review.md` | not built |
| 14 | HARNESS | `process-coherence-pass.md` on cluster Catalogue+Loans+Notifications | cross-module journey chains | 11,12,13 | `process-coherence-pass.md` | not built |
| 15 | RUN | `bin/mxcli-reports.sh prerelease` | readiness/release/dependencies do not block | 14 | `mxcli-reports.md` | not built |
| 16 | RUN | `gate-check.sh . 5` | 0 PENDING obligations | 15 | `conversion-runbook.md` | not built |
