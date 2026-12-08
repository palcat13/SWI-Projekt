# Project Frame

## Reservation domain
Booking a companion for a time-boxed social activity (non-sexual companionship).

## Purpose
The system lets customers book a companion for a time-boxed social activity such as a dinner, a wedding or a cultural event. Companions keep control over their time by approving each booking. The system prevents double-booking of a companion.

## Users / Stakeholders
- **Customer** — creates and cancels reservations.
- **Companion** — approves or cancels reservations of their own time.
- **Administrator** — manages companion profiles.

## Core concepts
- **Reservation** — a request to spend a specific time slot (`start_at`–`end_at`) with one companion; it has an identity (UUID), a state and an owner (customer).
- **Resource (Companion)** — a person offering their time; has their own user account (so they can approve reservations) and can be active or inactive.
- **User (Customer)** — a registered user who creates reservations.
- **Activity** — type of occasion the reservation is for (dinner, event, walk, other).

## Core operations
- Create reservation
- Confirm / approve reservation
- Cancel reservation
- Check availability

The full behaviour of every operation is specified in [specification.md](specification.md) (baseline v0.2).

## Persistent state
**Reservation:** `id` (UUID), `companion` (FK → Companion), `customer` (FK → User), `start_at`, `end_at` (timezone-aware, stored in UTC), `activity` (`DINNER` / `EVENT` / `WALK` / `OTHER`), `status` (`DRAFT` / `PENDING_APPROVAL` / `CONFIRMED` / `CANCELLED` / `REJECTED` / `EXPIRED`), `approval_requested_at`, `approval_deadline`, `decided_by` (FK → User), `created_at`, `updated_at`.

**Companion (Resource):** `id`, `user` (1:1 → User), `display_name`, `bio`, `is_active`, `requires_approval`, `created_at`.

**User:** Django `auth.User` (username, e-mail, password hash, …).

Storage: SQLite through the Django ORM + migrations (see `docs/architecture-and-decisions.md`, D3).

## State-changing operation
Reservation states: `DRAFT`, `PENDING_APPROVAL`, `CONFIRMED`, `CANCELLED`, `REJECTED`, `EXPIRED`.
The transitions below are the state diagram of baseline v0.2; the guards and the operations behind them are in [specification.md](specification.md).

| Transition | Triggered by | Condition |
|---|---|---|
| `[initial] → DRAFT` | Customer creates the reservation | Valid data, existing active companion |
| `DRAFT → CONFIRMED` | Customer confirms | The companion does not require approval; no overlap with a blocking reservation |
| `DRAFT → PENDING_APPROVAL` | Customer confirms | The companion requires approval; deadline = min(now + 24 h, start) |
| `PENDING_APPROVAL → CONFIRMED` | Companion approves | The booked companion, before the deadline, still no overlap |
| `PENDING_APPROVAL → REJECTED` | Companion rejects | The booked companion, before the deadline |
| `PENDING_APPROVAL → EXPIRED` | Passage of time | The approval deadline passed without a decision |
| `DRAFT / PENDING_APPROVAL → CANCELLED` | Customer or companion cancels | Before the start |
| `CONFIRMED → CANCELLED` | Customer or companion cancels | At least 24 h before the start |

## Common business rule
Reservations that block the same companion must not overlap. In baseline v0.1 only `CONFIRMED` blocks; baseline v0.2 adds `PENDING_APPROVAL` while its approval deadline is live (BR-02 in [specification.md](specification.md)).

## Domain-specific business rule
A reservation can move to CONFIRMED only after the booked companion explicitly approves it. Neither the customer nor the system can confirm a reservation on the companion's behalf.

Scope in v0.2: the rule applies to companions with `requires_approval = true`. Baseline v0.1 deliberately had the rule relaxed (direct confirmation) and change C02 brought it back — see *C02 change impact* in [specification.md](specification.md).

## External / system boundary
**Notification Service** — notifies the companion that a new reservation is waiting for approval, and notifies the customer when a reservation is confirmed or cancelled. The reservation system calls it; a failure or timeout of the notification must not roll back the change of the reservation's state. Not implemented in CP1; will be accessed through an interface so it can be stubbed.

## Assumption
Companions respond to a pending reservation within 24 hours.

## Unknown
What should happen to a `PENDING_APPROVAL` reservation when the companion never responds — should it expire automatically, and after how long?

Decided in v0.2 (C02): it expires at `min(request + 24 h, start)` and stops blocking the companion. The 24 h comes from the assumption above; it has no external source and is the first value to revisit with real data.

# Selected future pressure

Category: C (Changeability)

Concrete pressure: Pending reservations that the companion does not approve within 24 h must expire automatically (new state `EXPIRED`).

Why it is relevant to our reservation system: The approval step is the core of our domain. A new state affects the state machine, the availability check and the notifications.

# C08 / CR-01 — Controlled Change Card: the reservation admin must not bypass the Lifecycle and BR-02

**Status:** ACCEPTED 2026-12-07; implementation, verification and release: C09 (see
[C09 — Integration, CI and Release Record](evidence-and-evolution.md#c09--integration-ci-and-release-record)).
Test cases and their executions: [C08 — Controlled Change test cases](evidence-and-evolution.md#c08--controlled-change-test-cases).

**Request source and concrete project need.** Our own risk register (risk
[R-01](evidence-and-evolution.md#r-01--the-django-admin-edits-reservations-around-the-lifecycle-and-br-02),
Security / Privacy, MEDIUM 3, action P1 of the C07–C08 status report) and decision (b) on slide 01 of the
status report: *must BR-02 hold for the Django admin too?* Answer of Tobias Janča (2026-12-07): **yes**;
Pavel Marszalek (peer review, 2026-12-08): **yes** as well (see the peer review line below). BR-02 is the main
invariant of the project (C07 part A); a booking system whose staff screen can store a double booking
without any error does not keep the promise "one companion is never booked twice".

**Before baseline.** Commit **`9ba8f7c`** (`main`, 2026-11-09; code identical to the C06-assessed
`51111fa` and to the C08 reporting baseline `8eaeb40`). Rule: BR-02 and BR-01
([Domain rules and invariants](specification.md#domain-rules-and-invariants)), actors
([Actors and system boundary](specification.md#actors-and-system-boundary)), ADR-01 with its accepted
negative consequence 2 ([ADR-01](architecture-and-decisions.md#adr-01--where-the-authoritative-confirmation-decision-is-made-and-what-enforces-br-02-under-concurrency)).
Schema: migrations `0001`–`0003` (latest `0003_companion_requires_approval_and_more`). Configuration:
`src/config/settings.py` at `9ba8f7c`, SQLite, no secrets. Runtime of the before executions: Python
3.10.12, Django 5.2.17, DRF 3.18.1 (the before baseline has no lock file). Isolated data:
`scripts/sandbox.sh REV DIR` exports exactly that revision into a fresh directory with its own SQLite file
and seed data, so nobody's working database is touched.

**Old accepted behaviour / observable limitation.** The API keeps BR-02: every status change goes through
`lifecycle.py` and its BR-02 check inside one transaction. The admin at `/admin/` does not:
`ReservationAdmin` (`src/reservations/admin.py:12` at `9ba8f7c`) is a plain `ModelAdmin`, so a staff user
can add a reservation, change `status`, `companion`, `start_at`, `end_at`, `approval_deadline`, and delete
a reservation — all through generic `ModelForm` code. Reproduced on the before baseline: an admin POST
turned a `DRAFT` that overlaps a `CONFIRMED` reservation into `CONFIRMED`, i.e. BR-02 broken in the stored
data ([TC-C08-03](evidence-and-evolution.md#tc-c08-03--admin-write-paths-on-the-before-baseline-negative-control)).
The specification never gave the Administrator this power: the actor table limits the Administrator to
companion profiles (`is_active`, `requires_approval`), "outside the four core operations".

**New intended behaviour, scope, out of scope.**
- In scope: the admin shows reservations read-only; it cannot add, change or delete a reservation, for
  any staff user including a superuser. Companion profiles stay editable in the admin (the Administrator's
  specified role).
- Out of scope: writes through `manage.py shell` or straight into the SQLite file (developer access; ADR-01
  accepted consequence 2 stays for these), authentication of the API (D6/D7), a database-level constraint.

**Acceptance conditions.**

| ID | Kind | Condition |
|---|---|---|
| AC-01 | positive / regression | The Administrator still sees the reservation list and one reservation's detail (`200`), and can still change a companion profile (`is_active`, `requires_approval`), which is stored |
| AC-02 | negative | A change submitted through the admin reservation form — here `DRAFT` → `CONFIRMED` for an interval that overlaps a `CONFIRMED` reservation — is refused (`403`); the stored row is unchanged and no overlapping `CONFIRMED` pair exists in the database |
| AC-03 | negative | Adding a reservation through the admin is refused (`403`); no row is created |
| AC-04 | negative | Deleting a reservation through the admin is refused (`403`); the row stays (withdrawal is OP-04 Cancel, which keeps the record) |
| AC-05 | boundary | AC-02 … AC-04 hold for a **superuser** — the highest privilege, which Django otherwise lets do everything |
| AC-06 | regression | API behaviour unchanged: touching intervals are both confirmed (TC-C08-01), an overlap is refused with `409 OVERLAP` and stays `DRAFT` (TC-C08-02), the whole automated suite and the ADR-01 architecture rules pass |

**Impact analysis method / evidence reviewed.** Started from AC-02 ("an admin write cannot store an
overlap"), listed every production module that touches `Reservation` with
`grep -rln Reservation src/reservations --include=*.py | grep -v tests` and read each one for writes
(writers: `lifecycle.py` — the API owner; `admin.py` — the bypass; `serializers.py` — creates `DRAFT`
only, `status` is read-only there; `management/commands/expire_pending_approvals.py` — calls
`lifecycle.reconcile_overdue_approvals()`), followed the admin
route `src/config/urls.py:5` → `admin.site.urls` → `ReservationAdmin`, then checked schema, settings,
tests and documents that state the admin's behaviour.

| Dimension / exact artifact | CHANGE / CHECK / NO IMPACT + why | Needed delta / verification | Owner / evidence |
|---|---|---|---|
| Spec / BR / state — `specification.md` actors, BR-02, statechart | **CHECK** — the spec already limits the Administrator to companion profiles and BR-02 already says "never"; no new state, no new transition. The change makes the code obey the existing text | None in the spec; AC derived from the existing text | Tobias Janča / this card |
| Architecture / ownership — ADR-01 accepted consequence 2, L2 conformance | **CHANGE** — consequence 2 ("nothing outside the application protects BR-02 … the Django admin, the shell …") narrows: the admin write path is closed, shell and direct DB writes remain | Dated note on ADR-01 consequence 2 | Tobias Janča / ADR-01 note |
| Detailed design / code — `src/reservations/admin.py` | **CHANGE** — `ReservationAdmin`: `has_add_permission`, `has_change_permission`, `has_delete_permission` return `False` (view permission stays). `CompanionAdmin`: **NO IMPACT**, must stay editable | 3 methods; `CompanionAdmin` untouched | Tobias Janča / C09 commit |
| API / permissions — `views.py`, `lifecycle.py`, actor rules | **NO IMPACT** — the API does not go through the admin; actor checks unchanged | Regression: whole suite + TC-C08-01/02 | CI / C09 record |
| Data / schema / migration | **NO IMPACT** — no model change. Rows already stored are not reinterpreted. Local databases in which someone edited reservations through the admin before the change are untrusted (R-01 contingency: recreate them) | `makemigrations --check` → no changes | C09 record |
| Configuration / CI / release | **CHECK** — no setting changes for CR-01. The release identity (lock file, runtime, CI) is built in C09 for the whole product, not for this CR | Release manifest | C09 record |
| Tests / integration / risks | **CHANGE** — new `src/reservations/tests/test_admin.py` (AC-01 … AC-05, through the real admin views and a raw SQL read of the stored row); regression TC-C08-01/02; R-01 actual residual re-assessed only after the tests pass | 5 new tests, written and run against the before code first | C08 TC records, C09 record |
| Operation / recovery | **CHECK** — staff lose the admin as a data-repair tool. The Lifecycle functions in `manage.py shell` keep BR-02, but they only perform the normal transitions with their actor and time checks (`FORBIDDEN_ACTOR`, `TOO_LATE` inside the BR-03 window) and cannot move an interval or change the companion, so real repair means raw shell or SQLite writes, which bypass BR-02 (ADR-01 consequence 2, out of scope). Reopen trigger: real staff need to repair data — that needs a designed staff operation. *(Reworded 2026-12-08 after the peer review, remark 3.)* Rollback = revert the commit, no data to migrate back | Note in the C09 record | Tobias Janča |
| User / Administrator | **CHECK** — the Administrator sees reservations but cannot edit them; this matches the specified role | AC-01 | test_admin |

**Alternatives and comparable criteria.**

| Option | Meets AC? | Benefit | Cost / failure / rollback | Verification |
|---|---|---|---|---|
| **A — view-only reservation admin** (3 permission methods) | AC-01 … AC-06: yes | Smallest change, matches the specified Administrator role, keeps the read view for support | Staff cannot repair data in the admin (developer shell remains). Rollback: revert one commit | Admin tests through the real views + stored-state SQL; regression suite |
| **B — `readonly_fields`** for the 7 fields that decide BR-02 and the lifecycle, `has_add_permission = False` (the treatment planned in R-01) | AC-02, AC-03, AC-05: yes; **AC-04: no** (delete still possible) | `activity` / `customer` stay editable | More code to keep in step with the model: a new field that affects BR-02 must be added to the list by hand, and a delete still bypasses OP-04 | Same tests + a test per read-only field |
| **C — unregister `ReservationAdmin`** (AVOID) | AC-02 … AC-05: yes; **AC-01: no** (no read view) | Nothing left to misuse | Support loses the only screen that shows stored reservations | Admin URL returns 404 |
| **D — route admin saves through the Lifecycle** (`save_model` calls `lifecycle.confirm` …) | Partly: overlap would be refused, but the admin form still offers arbitrary field edits that have no Lifecycle operation (moving `start_at`, changing `companion`) | Admin stays a full tool | A second entry into every transition, new error paths in the admin, more code than the problem | Tests per transition through the admin |
| **E — PostgreSQL exclusion constraint** (`btree_gist`) for `CONFIRMED` | Partly: protects every writer against CONFIRMED–CONFIRMED overlaps, **not** the time-dependent pending part of BR-02 and not invalid state edits | Database-level guarantee | Changes the stack (ADR-01 rejected it; D3 "runs from a clean checkout with only Python"), all evidence re-measured, Postgres needed by every member and by CI | Constraint test on Postgres |
| **F — NO_CHANGE** (keep R-01 accepted) | No | No work | BR-02 can be broken in stored data by any staff user, reproduced in TC-C08-03; no compensating control except "do not use the admin" | — |

**Inaction consequences / feasible compensation.** Without the change, any staff user can store a
double booking or a state the statechart forbids, silently (TC-C08-03 shows it on `9ba8f7c`). The only
compensation is a procedural rule ("do not edit reservations in `/admin/`"), which nothing enforces.

**Peer reviewer and challenged assumption.** Pavel Marszalek — **APPROVED** on 2026-12-08 (17:26Z) in
PR #4 on commit `0fe3716` (`src/` identical to `v1.0-rc1`), before he merged it into `main`; export
[logs/c08-pr4-review.txt](logs/c08-pr4-review.txt). Verdict: he agrees with option A, and to decision (b)
— must BR-02 hold for the admin too — **yes**. Assumption put to the reviewer: *the Administrator needs no
write access to reservations* (basis: the actor table of the specification) — **confirmed**: every
legitimate write to a reservation already has an owned operation (OP-01 create, confirm, approve/reject,
OP-04 cancel, expiry), and a withdrawal is OP-04 Cancel, which keeps the record, so no hard delete is
needed. Scope of the review: CR-01 in depth (`admin.py`, `test_admin.py`, this card, the ADR-01 note,
TC-C08-03, R-01), the rest of PR #4 briefly, plus an independent clean checkout (C09).

| Reviewer's remark (none blocking) | Disposition |
|---|---|
| 1. A staff user who is not a superuser but holds `change_reservation` is not tested | **DEFER** — the three methods return `False` for every user, so the code covers the case; a test would change `src/` after the release candidate. Follow-up test |
| 2. Bulk delete (`delete_selected`) is closed but not tested | **DEFER** — Django offers the action only when `has_delete_permission` is true; a test would change `src/` after the release candidate. Follow-up test |
| 3. The recovery row promised a BR-02-safe repair path that does not exist | **ACCEPTED** — the row "Operation / recovery" above is reworded; "real staff need to repair data" is the reopen trigger |
| 4. This line said PENDING | **ACCEPTED** — updated here and in the C09 record |
| 5. R-01 owner and the planned treatment B | **ACCEPTED** — Pavel Marszalek agrees with dropping B and with moving R-01 to Tobias Janča |
| 6. The review covers CR-01 in depth, the rest of the PR only briefly | Noted — stated as the scope of the review above |

**Decision:** **ACCEPT option A**, owner Tobias Janča (author of the change; R-01 owner moved from Pavel
Marszalek), 2026-12-07. Reason: it meets all acceptance conditions with the smallest change, it makes the
code obey the specification's actor role instead of adding a new rule, and the negative control proves the
risk is real. **E is DEFERRED** with the ADR-01 reconsider triggers (more than one concurrent user, a
second process writing the reservation table, a move to PostgreSQL for another reason). B, C, D and F are
rejected for the reasons in the table.

**Smallest change and acceptance tests for C09.**
- Delta: `ReservationAdmin.has_add_permission / has_change_permission / has_delete_permission → False`
  in `src/reservations/admin.py`; nothing else in the application.
- New test basis: `src/reservations/tests/test_admin.py` — `test_admin_can_still_view_reservations`
  (AC-01), `test_admin_cannot_confirm_an_overlapping_reservation` (AC-02, AC-05),
  `test_admin_cannot_add_a_reservation` (AC-03, AC-05), `test_admin_cannot_delete_a_reservation` (AC-04,
  AC-05), `test_admin_can_still_manage_companion_profiles` (AC-01). Oracle: the HTTP status **and** a raw
  SQL read of the stored row / overlapping pairs, not the response alone. All run as the pytest-django
  `admin_client`, i.e. a logged-in **superuser** (AC-05).
- Regression: TC-C08-01/02 (`scripts/tc_c08.sh`), the whole suite, `scripts/check_architecture.py`.
- Hand-off to C09: commit of the change, CI run, clean checkout, release candidate decision.

**Open uncertainty and next trigger.** The developer shell and direct SQLite writes still bypass BR-02
(ADR-01 consequence 2, out of scope). Trigger to reopen: a second process or service with write access
to the reservation table, real staff users who need to repair data, or a move to PostgreSQL (then
option E becomes cheap).
