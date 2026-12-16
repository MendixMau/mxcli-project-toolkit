# Build Plan — Parkside Library (fictional)

Two modules below. Row kinds: BRIEF / BUILD / PROVE / RUN / HARNESS.

## Phase 1 — Lending

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 1 | BRIEF | Check `architecture/modules/Lending/module-brief.md` covers phase 1 | brief exists and is current | — | `module-brief.md` | built |
| 2 | BUILD | `01-lending-domain.mdl` | Member, Title, Loan, enum MemberStatus; grants co-located | 1 | `learned-mdl-preflight.md` | not built |
| 3 | BUILD | `02-lending-associations.mdl` | Loan_Member, Loan_Title (Loan owns both) | 2 | `learned-mdl-preflight.md` | not built |
| 4 | BUILD | `03-lending-checkout.mdl` | ACT_Loan_Checkout | 3 | `learned-microflow-patterns.md` | not built |
| 5 | BUILD | `04-lending-return.mdl` | ACT_Loan_Return | 4 | `learned-microflow-patterns.md` | partial |
| 6 | BUILD | `05-lending-pages.mdl` | Loan_Overview, Loan_Checkout | 4 | `ui-preflight-pages.md` | blocked |
| 7 | PROVE | `mxcli check` on phase-1 scripts | 5 of 5 pass | 2,3,4,5,6 | `check-syntax.md` | not built |
| 8 | BUILD | `00-lending-seed.mdl` | seed members | 2 | `none` | built |

## Phase 2 — Alerts and mail

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 9 | BRIEF | Check `architecture/modules/Notifications/module-brief.md` covers phase 2 | brief current | 8 | `module-brief.md` | not built |
| 10 | BUILD | `06-notifications.mdl` | Notification entity, SUB_Notification_SendOverdueMail | 9 | `learned-microflow-patterns.md` | not built |

## Phase 3 — Reporting

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 11 | BUILD | `07-monthly-stat.mdl` | MonthlyStat entity | 10 | `learned-mdl-preflight.md` | not built |

## Phase 4 — Loans archive

| # | Kind | Step | Produces / Proves | Depends on | Skills | State |
|---|---|---|---|---|---|---|
| 12 | BUILD | `08-archive.mdl` | ArchivedLoan entity | 11 | `learned-mdl-preflight.md` | not built |
