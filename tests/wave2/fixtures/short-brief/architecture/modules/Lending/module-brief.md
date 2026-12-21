# Module Brief — Lending

- **Dependency order:** 1 (depends on: none)
- **Build status:** not started
- **Toolkit commit:** 0000000

## Pointers (source of truth — read these, don't duplicate them)
- Wireframes:   design/wireframes/loan-overview.html, design/wireframes/loan-checkout.html
- Blueprint:    architecture/blueprint.md#lending
- BRDs:         analysis/requirements/knowledge-base/F001.brd.json
- Domain MDL:   mdlsource/01-lending-domain.mdl
- Build-plan scripts: 01-lending-domain.mdl, 02-lending-associations.mdl, 03-lending-checkout.mdl, 04-lending-return.mdl, 05-lending-pages.mdl

## Business layer  (ba-agent)
### Roles & journeys
| Role | What they do in this module | Entry screen |
|------|-----------------------------|--------------|
| Librarian | Checks titles out to members, records returns, sees all loans | Loan_Overview |
| Member | Sees own loans only | Loan_Overview |

### Screens per role
| Screen (→ wireframe file) | Roles that reach it | Nav wire point |
|---------------------------|---------------------|----------------|
| Loan_Overview (loan-overview.html) | Librarian, Member | Home menu "Loans" |
| Loan_Checkout (loan-checkout.html) | Librarian | Button on Loan_Overview |

### Access table
| Element | Type | Module role(s) | Access level |
|---------|------|----------------|--------------|
| Member | Entity | Librarian | create/read/write/delete |
| Title | Entity | Librarian | create/read/write/delete |
| Loan | Entity | Librarian | create/read/write/delete |
| Loan | Entity | Member | read own (Loan_Member = current user's Member) |
| ACT_Loan_Checkout | Microflow | Librarian | execute |
| ACT_Loan_Return | Microflow | Librarian | execute |
| Loan_Overview | Page | Librarian, Member | view |
| Loan_Checkout | Page | Librarian | view |

### Field-level validation & edge cases
| Field / action | Rule | Error path |
|----------------|------|-----------|
| Checkout | Member.Status must be Active | show "Member suspended", no Loan created |
| Checkout | Title.CopiesAvailable must be > 0 | show "No copies available", no Loan created |
| Title.Isbn | 13 characters, required | inline validation message |
| Return | Loan.ReturnedOn must be empty | show "Already returned" |

### Golden-path data effects
| Action | Creates/changes | Associations that MUST be set |
|--------|-----------------|-------------------------------|
| Checkout | new Loan (LoanedOn=now, DueOn=now+14d); Title.CopiesAvailable -1 | `Loan_Member`, `Loan_Title` |
| Return | Loan.ReturnedOn=now; Title.CopiesAvailable +1 | none new |

### Open business questions
- [ ] OQ-1: Late fee on overdue return — flat amount, per-day amount, or none? Not decided. Blocks any fee logic in ACT_Loan_Return.

## Test plan  (ba-agent drafts, confirmed with the user at brief sign-off)
**This section is not optional and may not be left blank.**
### Declared shape
| Part | This module | Why |
|------|-------------|-----|
| UI (Playwright) | always | — |
| Data (source of truth) | always — OQL count delta on Loan | checkout must add exactly one Loan |
| Unit (.test.mdl) | ACT_Loan_Checkout | copy-count arithmetic |
| Trace (OTel) | no | no outbound calls |
Unit flows:
- ACT_Loan_Checkout: copy-count arithmetic
### Base set — the trigger
- [ ] 01-lending-domain.mdl
- [ ] 02-lending-associations.mdl
- [ ] 03-lending-checkout.mdl
- [ ] 04-lending-return.mdl
- [ ] 05-lending-pages.mdl
### Journeys
| Journey id | Persona | Trigger → outcome | Steps | Data effect asserted |
|---|---|---|---|---|
| checkout-title | Librarian | picks member and title → loan exists and is linked | 1 open overview · 2 click checkout · 3 pick member+title · 4 confirm | +1 Loan with both associations set |
### Interactive elements — the wiring sweep's denominator
`N of N interactive elements swept across P of P pages in Lending` is the first line of the sweep report. Sampling is not sweeping.
| Known exclusion | Why it cannot be swept |
|---|---|
| _(none)_ | |
### Pages to LOOK at
Derived from the model at review time (`SHOW PAGES IN Lending`), not listed here.

## Technical layer  (architect-agent)
### Domain summary
- Entities: Member (FullName, Email, Status: MemberStatus), Title (Isbn, Name, CopiesAvailable), Loan (LoanedOn, DueOn, ReturnedOn) · key associations: Loan_Member, Loan_Title · enum MemberStatus = Active, Suspended
### Build skills to read first
- learned-mdl-preflight.md, learned-microflow-patterns.md, ui-preflight-pages.md. Workflow/Agent/integration: none detected for this module.
### Write-mode plan
| Element | CLI / Studio Pro by hand | Why |
|---------|--------------------------|-----|
| All entities, associations, microflows, pages | CLI | no STOP row applies |
### Document folder plan
- Feature groups: Loans, Catalog
| Document | Folder |
|----------|--------|
| Loan_Overview | Loans/Pages |
| Loan_Checkout | Loans/Pages |
| ACT_Loan_Checkout | Loans/Microflows |
| ACT_Loan_Return | Loans/Microflows |
| MemberStatus (enum) | Catalog/Resources — needs move enumeration |
### Build steps
| Step | Builds | Reads | Example | Slice |
|------|--------|-------|---------|-------|
| 3.1 | Lending.ACT_Loan_Checkout | Lending.Member, Lending.Title, Lending.Loan, Lending.Loan_Member, Lending.Loan_Title | — | — |
| 4.1 | Lending.ACT_Loan_Return | Lending.Loan, Lending.Title | Lending.ACT_Loan_Checkout | — |
### Cross-module dependencies & integrations
- Depends on: none · Integrations: none. Notifications (NTF-*) and Reporting (RPT-*) consume Lending later and are NOT part of this module.
### Arch constraints that apply here
- Module role names are Librarian and Member; no cross-module associations from Lending.

## Ready-check
- [x] Every screen has a wireframe file that exists
- [x] Access table covers every page, microflow, and entity to be built
- [ ] No open business question blocks the elements in this build phase  (OQ-1 blocks fee logic only)
- [x] Write mode chosen for every element that hits a STOP row
- [x] Folder plan covers every document
- [x] Build steps has a row for every document
- [x] Test plan complete
- [x] Build skills to read first filled in
