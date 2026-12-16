# PROJECT.md — ham-build-purchase-requests-lean Decision Register

Every gate decision lands here as `CONFIRMED` or `ASSUMED`, never silently decided. See
`conversion-runbook.md` §1 for the interview protocol this file supports.

## Current stage

**Stage 5 — Build**, in progress (manual gate: its verdict is a Decisions row, not a file) — gates passed: P, 0, 1, 2, 3, 4 · manual: 5 (derived by gate-check on 2026-12-15; re-run it rather than editing this line).

Toolkit commit: 4b79d0b1
Toolkit: <toolkit> (<fork>, branch HEAD)
Model engine: <redacted>
Interview mode: auto
Entry mode: requirements-driven
Build type: full
App: PurchaseRequests (Mendix 11.17)
Permission profile: project
Unit tests default: no
Gate mode: check
Pipeline mode: balanced
Must-haves: bound

<!-- Must-haves: bound = every module with pages owes docs/progress/must-haves/<Module>.md at module close
     (skills/must-haves.md, obligation row must-haves). Same line sync-project.sh writes on a first sync. -->

<!-- Pipeline mode (intake Q15; no line = balanced): high-speed = per row the gate only;
     balanced = plus one LOOK at 1280 of a changed page and one run of the journeys that reach it;
     high-quality = journeys + LOOK at 390 and 1280 on every page row. All three run the full journeys and the
     polish loop at module close (skills/iterative-build-loop.md, Pipeline mode). -->

<!-- Gate mode: check = bin/<gate>.sh check (<engine check>, 0 errors) after every row and
     bin/<gate>.sh build (MxBuild, output outside the project) at module close, before a test start and at
     Stage 6/7 close (skills/<fork-build-loop>.md). Interview mode: steering (questions in chat, turn ends), assist
     (questions batched at gates) or auto (nobody answers; skills/interview-protocol.md says how ASSUMED is written). -->

## Decisions

Skeleton proven 2026-12-15: docs/skeleton-proof.md (7 of 7).

| Stage | Decision | Status | Notes |
|---|---|---|---|
| P | Build type: full | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:08:31Z; rejected: poc. Cost if wrong: over-build; reversible |
| P | Entry mode: requirements-driven (input = sources/IDEA.md one-liner) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:08:31Z; rejected: migration. Cost if wrong: low |
| P | Interview mode: auto (unattended run requested in docs/BUILD-BRIEF.md) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:08:31Z; rejected: steering |
| P | Scope = whole app; OUT: ERP/PO integration, supplier sync, budgets ledger, external e-mail, Postgres/Kafka/Business Events | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:08:31Z; rejected: module-only. Cost if wrong: scope added later via change intake |
| P | Pipeline mode: balanced; Unit tests default: no; Permission profile: project; Exec approval: auto | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:08:31Z; rejected: high-speed/high-quality; yes |
| P | Marketplace: use catalogued component per capability, Build only with fit-gap reason; no PAT available → Buy needing .mpk = logged gap | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:08:31Z; rejected: none expected |
| P | No SME during run; lead writes requirements as BA, each invented requirement ASSUMED | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:08:31Z; rejected: wait for SME |
| 0 | Goal: Full — all five capabilities (request capture, approval routing, procurement follow-up, overview & dashboard, administration), sliced in that order | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:09:32Z; rejected: POC subset. Cost if wrong: low, order only |
| 0 | Pipeline: manual-only (N/A — corpus is a one-line idea, no extractable structure) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:09:32Z; rejected: build new extractor (nothing to extract) |
| 0 | External refs: none (docs/BUILD-BRIEF.md is the brief) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:09:32Z; rejected: n/a |
| 0 | Size tier: full — ~10 screens exceeds the 8-screen small-tier bound; workflow + admin likely a second module | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:09:32Z; rejected: small tier. Cost if wrong: extra artifacts, time |
| 0 | Interview mode stays auto (sufficiency report recommends auto: thin but self-consistent, 0 contradictions) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:09:32Z; rejected: steering |
| 0 | Shape-changing gaps: none flagged by the report; approval-band rules are the biggest invented area, recorded at Stage 2 | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:09:32Z; rejected: n/a |
| 0 | Triage sign-off (✋) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:09:32Z; rejected: wait for human |
| 1 | Extraction scope: IN = R-01…R-20 (docs/requirements/requirements.md); OUT = ERP/PO integration, budgets/cost-centre ledger, e-mail, multi-currency, attachments, delegation, Postgres/Kafka/BE | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:11:09Z; rejected: wider scope. Cost if wrong: CR via change intake |
| 1 | Path A (code extraction): N/A — no code; Path B (documents): done (KB_IDEA_PurchaseRequests.md); Path C (SME interview): declared unavailable by auto-mode — unattended run, no SME | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:11:09Z; rejected: wait for SME |
| 1 | Finance approval threshold 5,000 EUR (band 1 manager only, band 2 manager + Finance) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:11:09Z; rejected: 10,000. Cost if wrong: one constant + tests |
| 1 | Rejected is terminal; no resubmit loop | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:11:09Z; rejected: return-for-changes. Cost if wrong: medium, workflow change |
| 1 | Received may be marked by requester or Finance | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:11:09Z; rejected: Finance only. Cost if wrong: low |
| 1 | Native Mendix Workflow for approval if the CLI can model it | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:11:09Z; rejected: microflow routing. Cost if wrong: medium |
| 1 | Requirements R-01…R-20 invented by the BA (lead) without SME — all ASSUMED | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:11:09Z; rejected: block for SME |
| 2 | BRD grouping: 5 feature BRDs F001–F005 by capability (request capture, approval, follow-up, overview/dashboard, administration) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:12:34Z; rejected: one BRD per module |
| 2 | BRD enrichment order: F001 → F002 → F003 → F004 → F005 (matches the slice order) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:12:34Z; rejected: admin first |
| 2 | Audit fields: Mendix system members (createdDate, changedDate, owner, changedBy) instead of hand-made CreatedOn/CreatedBy/LockVersion | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:12:34Z; rejected: brd-generation.md audit set. Cost if wrong: low |
| 3 | ✋ Module boundaries: one app, one custom module Purchasing (+ blank-app Administration/Atlas/DataWidgets); MyFirstModule removed | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:15:13Z; rejected: separate Admin/Workflow modules. Cost if wrong: refactor later, low |
| 3 | ✋ Fit-gap: no Marketplace Buy; Workflow Commons and Charts not used (no download route; KPI tiles only) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:15:13Z; rejected: Buy Workflow Commons. Cost if wrong: task inbox rebuilt on WC templates |
| 3 | ✋ Role model: user roles Requester, Manager, Finance, Administrator; no anonymous access; no PII segregation beyond requester-scoped XPath | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:15:13Z; rejected: per-band approver roles. Cost if wrong: medium |
| 3 | ✋ Volumes/NFR: hundreds of requests/year, tens of users, ≤10 concurrent; Data Grid 2 paging 20; indexes on Status, SubmittedOn, TotalAmount; no hard response-time target | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:15:13Z; rejected: high volume design |
| 3 | ✋ Integrations: none (ERP/e-mail out of scope); no stubs needed | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:15:13Z; rejected: e-mail stub |
| 3 | ✋ Branding: no brand supplied → Atlas Core defaults (brand-primary #264AE5) — design direction D1 | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:15:13Z; rejected: ideation-library direction |
| 3 | Approval engine: native Workflow WF_PurchaseRequestApproval; targeting by microflow (line manager / Finance minus requester); state changes in task-page microflows | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:15:13Z; rejected: microflow routing |
| 3 | Line manager stored on Purchasing.EmployeeProfile (Administration is a Marketplace module: writes refused) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:15:13Z; rejected: allow-marketplace-writes on Account. Cost if wrong: low |
| 4 | ✋ Build plan approved: architecture/build-plan.md rows 00–12, one module Purchasing; coverage 508 leaves, 0 UNCLAIMED/PHANTOM/DOUBLE | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:17:46Z; rejected: per-layer granularity. Cost if wrong: replan |
| 4 | Acceptance per module: journeys T-* PASS on the final build, MxBuild 0 errors, LOOK N of N pages, role matrix = access table, Stage 6 proofs | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:17:46Z; rejected: CE-error-free only |
| 4 | Environment/DTAP: local dev only (HSQLDB); release = portable package, started once; no cloud deployment | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:17:46Z; rejected: Mendix Cloud. Cost if wrong: deployment step later |
| 4 | Iteration granularity: 7 BUILD rows / 12 use cases (0.58) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:17:46Z; rejected: one row per use case (12) |
| 4 | StyleGallery UI module: No — Atlas defaults with a small project theme; LOOK per page instead | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:17:46Z; rejected: StyleGallery module. Cost if wrong: low |
| 3 | Design D-1..D-11 (design/interaction-model.md): Atlas look, sidebar nav, status badges, phone cards; role homes Manager/Finance → MyApprovals, Admin → line managers | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:23:56Z; rejected: listed per item in interaction-model.md |
| 3 | Build deviation from D-7: line items edited in a popup (LineItem_NewEdit) from a list on the request page, not inline grid editing | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:23:56Z; rejected: inline editable grid (riskier on the CLI route). Cost if wrong: UX polish later |
| 3 | Wireframes Account_Overview/_NewEdit are built as EmployeeProfile_Overview/_NewEdit (Administration is a Marketplace module) | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T10:23:56Z; rejected: editing Administration.Account pages |
| 5 | CR-01 refined (M gate question, auto-mode): Cost centre is free text ≤ 20 chars on PurchaseRequest, required to submit when TotalAmount > FinanceApprovalThreshold (5,000), optional otherwise; editable on the draft form, shown on View and the approval task page | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T14:01:25Z; rejected: CostCentre master-data entity + picker. Cost if wrong: M (attribute → association) |
| 5 | CR-02 refined (L gate question, auto-mode): new module role Purchasing.CFO and user role CFO (also Requester, like Finance); constant CFOApprovalThreshold = 25,000 EUR; the CFO step runs after Finance approval when TotalAmount > 25,000 (strictly above, like the 5,000 band); targets every CFO user except the requester and anyone who already decided on the request (same fallback as Finance); demo user demo_cfo "Clara CFO" seeded in demo mode; the CFO reads all requests (like Finance) but does not order/receive or maintain suppliers | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-15T14:09:05Z; rejected: parallel Finance+CFO approval; CFO replaces Finance above 25,000. Cost if wrong: M (workflow restructure) |

## Dependencies & open issues

| ID | Item | Type | Resolution / owner |
|---|---|---|---|
| OI-1 | BRD openQuestions D1–D4 | Decision | all resolved by assumption (auto-mode), user to confirm |
| OI-2 | Cross-module associations to Administration.Account | Scripted | owned by Purchasing entities, created in the domain row |
| OI-3 | Marketplace Buy decisions | Dependency | none bought; Workflow Commons/Charts deliberately not used (fit-gap) |
| OI-4 | <model engine> traps for this shape (workflow targeting, complete-task needs assignee, CE0161 hasOwner) | Handoff | skills/mendixcli-gotchas.md + idioms; FINDINGS.md |
| OI-5 | Behaviour vs source | n/a | no source app; all behaviour is designed (SKETCH) |

## Accepted divergences (LOOK)

Accepted divergence Purchasing/PurchaseRequest_NewEdit: line items listed with a popup editor instead of an inline grid (D-7 deviation): inline editable grids are the riskiest widget on the CLI route; behaviour (add/edit/remove, live total) is the same — ASSUMED (consentBy: auto-mode, consentAt: 2026-12-15T11:05:43Z)
Accepted divergence Purchasing/PurchaseRequest_Overview: no Supplier column (supplier shown on the detail page); status as text in the grid — ASSUMED (consentBy: auto-mode, consentAt: 2026-12-15T11:05:43Z)
Accepted divergence Purchasing/MyApprovals: task cards (name, requester, Open) instead of a grid with columns — ASSUMED (consentBy: auto-mode, consentAt: 2026-12-15T11:05:43Z)
Accepted divergence Purchasing/Supplier_Overview: no search/Active filter bar: Data grid 2 column sorting only; list is short (5–10 suppliers) — ASSUMED (consentBy: auto-mode, consentAt: 2026-12-15T11:05:43Z)
Accepted divergence Purchasing/EmployeeProfile_Overview: built as a line-manager assignment grid, not the Account_Overview user admin wireframe: Administration (Marketplace) owns accounts and roles, its Users page is in the menu — ASSUMED (consentBy: auto-mode, consentAt: 2026-12-15T11:05:43Z)
Accepted divergence Purchasing/EmployeeProfile_NewEdit: Employee + Line manager combo boxes only; name, e-mail and roles stay on Administration's account page — ASSUMED (consentBy: auto-mode, consentAt: 2026-12-15T11:05:43Z)
Accepted divergence Purchasing/*: top-bar layout (Atlas_TopBar) instead of the wireframes' left sidebar (D-2): the slim Atlas_Default sidebar truncated menu captions — ASSUMED (consentBy: auto-mode, consentAt: 2026-12-15T11:05:43Z)

## Change log

Feedback and change requests, one row each, written BEFORE any edit (`skills/change-intake.md`). Status: open → refined → agreed → applied → proven, or rejected (reason); Closed-by cites the commit, journey or test. Escape a `|` inside the ask as `\|`.

| CR | Date | Source | Verbatim ask | Class | Size | Entry artifact | Status | Closed-by |
|---|---|---|---|---|---|---|---|---|
| CR-01 | 2026-12-15 | docs/BUILD-BRIEF.md §2.10 (change-request drill, relayed) | field "Cost centre" on the request, required for amounts over 5,000 | requirement | M (BRD F001 + KB + wireframe + entity + form + view + validation + access + tests) | analysis/idea/knowledge-base/brd/F001-request-capture.brd.json | proven | 46686d3; gate check PASS; T-01, T-04, T-09 (new) + U-01..U-13 green on dev app; 14:01:25Z→14:08:54Z (7m29s) |
| CR-02 | 2026-12-15 | docs/BUILD-BRIEF.md §2.10 (change-request drill, relayed) | requests over 25,000 need the CFO as a third approver | requirement | L (BRD F002 + KB + requirements + interaction model + new role CFO + demo user + workflow step + targeting + access + task/history + tests) | analysis/idea/knowledge-base/brd/F002-approval-workflow.brd.json | proven | 9b76e6f; gate check PASS; T-02, T-04, T-10 (new) + U-01..U-14 (25/25) green on dev app; 14:09:05Z→14:22:13Z (13m08s) |
| CR-03 | 2026-12-15 | docs/BUILD-BRIEF.md §2.10 (change-request drill, relayed) | a new page "My team's requests" for line managers | requirement | S (BRD F004 + requirements + interaction model + wireframe + one page + menu item + access; data scope already exists) | analysis/idea/knowledge-base/brd/F004-overview-dashboard.brd.json | proven | 2bf1d59 + 858a0e5; gate check PASS; T-07, T-11 (new) + U-01..U-15 (27/27) green on dev app; first run caught a role leak (copy-document! copied all page roles; fixed with set-allowed-roles!); 14:22:21Z→14:30:05Z (7m44s) |

## Open questions

| # | Question | Raised at | Status |
|---|---|---|---|

## Assumptions (ASSUMED, unresolved)

None yet.

## Toolkit position

Waived obligation coherence/cluster: Single-module app (Purchasing only); brd-to-build-plan.md: coherence rows are owed from two modules up — no cluster exists to cross-check. Cross-persona journeys T-02..T-06 already chain requester → manager → finance.

## Toolkit position

Waived obligation design-reaches-app/project: check-design-reaches-app.sh exits 0 (clean). Its 'classes arrived N of 125' denominator counts every ds.css class, including the wf-* wireframe annotation rules that design-artifacts.md says are never ported and Atlas-native classes (.btn, .modal, .form-control, .alert) the Atlas theme already provides; porting those would override Atlas. The page-used design rules were ported under a pr- prefix (badges, tiles, card lists) and are visible in the built app (look screenshots).

## Toolkit position

Waived artifact journeys: Journeys are tests/journeys.js on tests/lib.js step() (the <fork> route per journey-proof.md: 'the old journey-runner.js ... not available'); they record to tests/results.jsonl, which the journeys obligation reads (PASS). No *.journey.json is produced on this route.
