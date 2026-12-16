# Build Plan — Parkside Library (fictional)

Dependency order: Lending (1) -> Notifications (2) -> Reporting (3). Rows are numbered per module.
State: todo | built | gated.

| Row | Module | Element | Detail | Skills | State |
|-----|--------|---------|--------|--------|-------|
| LND-0 | Lending | BRIEF | check-then-create architecture/modules/Lending/module-brief.md | module-brief.md | todo |
| LND-1 | Lending | Entities + enum | Member, Title, Loan, enum MemberStatus; entity grants co-located | learned-mdl-preflight.md | todo |
| LND-2 | Lending | Associations | Loan_Member, Loan_Title (Loan owns both) | learned-mdl-preflight.md | todo |
| LND-3 | Lending | Microflow | ACT_Loan_Checkout | learned-microflow-patterns.md | todo |
| LND-4 | Lending | Microflow | ACT_Loan_Return | learned-microflow-patterns.md | todo |
| LND-5 | Lending | Page | Loan_Overview | ui-preflight-pages.md | todo |
| LND-6 | Lending | Page | Loan_Checkout | ui-preflight-pages.md | todo |
| NTF-1 | Notifications | Entity | Notification (Text, SentOn) | learned-mdl-preflight.md | todo |
| NTF-2 | Notifications | Microflow | SUB_Notification_SendOverdueMail | learned-microflow-patterns.md | todo |
| NTF-3 | Notifications | Page | Notification_Overview | ui-preflight-pages.md | todo |
| RPT-1 | Reporting | Entity | MonthlyStat (Month, LoanCount) | learned-mdl-preflight.md | todo |
| RPT-2 | Reporting | Microflow | SUB_MonthlyStat_Refresh | learned-microflow-patterns.md | todo |
| RPT-3 | Reporting | Page | Dashboard | ui-preflight-pages.md | todo |

Pending decisions (promoted to top per plan convention): OQ-1 late fee policy for overdue returns (Lending).
