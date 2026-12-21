# Interaction model — Booking

Role model: PROJECT.md Stage 2/3 rows (ASSUMED by auto-mode). Module `Booking`.

## Step 1: Role homes

| Role | Home page | Comes to do |
|---|---|---|
| Requester | `Home_Dashboard` | see own requests by status, start a new one |
| Manager | `MyTasks` | work through approval tasks waiting for them |
| Director | `MyTasks` | work through high-value approvals |
| CFO | `MyTasks` | approve requests above the CFO threshold (CR-02) |
| Finance | `BookingRequest_Overview` (filtered Approved/Ordered via the status filter) | order and receive approved requests |
| Administrator | `Home_Dashboard` | oversee; maintain vendors, threshold, users |

Five roles, three distinct homes: approvers land on their inbox, Finance on the list it works from.

## Step 2: Inboxes and object hubs

| BRD user task | Role | Inbox page | Rows grouped by | Row opens |
|---|---|---|---|---|
| ManagerApproval (WF_BookingRequestApproval) | Manager | `MyTasks` | none, oldest first | `BookingRequest_ApprovalTask` with its `System.WorkflowUserTask` (context = the request) |
| DirectorApproval | Director | `MyTasks` | same | same |
| CfoApproval (CR-02) | CFO | `MyTasks` | same | same |

Hub: the **booking request** is followed over time → hub page `BookingRequest_Detail` (parameter
`Booking.BookingRequest`). Ordering/receipt are buttons on the hub, never menu items.

## Step 3: Per-page table (the contract)

| Page | How reached | Page parameter / context object | Data view source | Nav entry | Role(s) |
|---|---|---|---|---|---|
| `Home_Dashboard` | menu Home; home for Requester, Administrator | none — home | microflow `DS_DashboardStats` (non-persistent stats) | Home | all |
| `BookingRequest_Overview` | menu; home for Finance; dashboard tiles | none — list page | grid: database `Booking.BookingRequest` (entity access limits Requester to own) | Requests | all |
| `BookingRequest_Edit` | New request button (menu bar action + overview + dashboard) via `ACT_BookingRequest_New`; Edit button on `BookingRequest_Detail` (Draft only) | `Booking.BookingRequest` | page parameter | — | Requester, Manager, Director |
| `LineItem_Edit` (popup) | Add / Edit line on `BookingRequest_Edit` | `Booking.LineItem` | page parameter | — | Requester, Manager, Director |
| `BookingRequest_Detail` | row of `BookingRequest_Overview`; row of the dashboard's recent list; after Submit | `Booking.BookingRequest` | page parameter | — | all |
| `BookingRequest_ApprovalTask` | row of `MyTasks` (Open task) | `System.WorkflowUserTask` (context `Booking.BookingRequest`) | page parameter | — | Manager, Director |
| `MyTasks` | menu; home for Manager and Director; dashboard "open tasks" tile | none — inbox list | grid: database `System.WorkflowUserTask`, XPath assignee = current user, state in progress | My tasks | Manager, Director |
| `Admin_Settings` | menu | none — singleton (`DS_ApprovalSettings` returns the one settings row) + vendor grid | microflow `DS_ApprovalSettings`; grid: database `Booking.Vendor` | Settings | Administrator |
| `Vendor_Edit` (popup) | New / Edit on `Admin_Settings` | `Booking.Vendor` | page parameter | — | Administrator |

Screens: 9 including two popups (the small-tier bound counts 7 full pages + 2 popups; recorded in the Stage 3 close-out).

## Step 4: Walk — two objects, two roles

Seed: PR-A (Requester `requester`, total 1,200, Submitted), PR-B (`requester`, total 9,500, Submitted).
- **Manager**, second object: home `MyTasks` → two rows (PR-A, PR-B) → open PR-B row → `BookingRequest_ApprovalTask(task of PR-B)` shows PR-B lines → Approve → PR-B goes to the Director task (9,500 > 5,000); back on `MyTasks` only PR-A remains.
- **Director**, second object: home `MyTasks` → PR-B row → `BookingRequest_ApprovalTask(task of PR-B)` → Approve → PR-B Approved.
- **Finance**, second object: home `BookingRequest_Overview` → status filter Approved → PR-B row → `BookingRequest_Detail(PR-B)` → PO number → Mark ordered.
- **Requester**, second object: home `Home_Dashboard` → recent list → PR-B → `BookingRequest_Detail(PR-B)` shows Ordered with two history rows.
No route goes through "the first one" or a menu stage.
