# Final project submission / Závěrečné odevzdání

## 1. Identification / Identifikace

- **Project / reservation domain:** Rent-a-Partner — booking a companion (a person with their own user
  account, the exclusive resource) for a social activity in a half-open time interval
  ([intent-and-change.md — Project Frame](docs/intent-and-change.md#project-frame),
  [specification.md — Actors and system boundary](docs/specification.md#actors-and-system-boundary)).
- **Team / exercise group:** Rent-a-Partner / C/03 (Wednesdays 16:00–17:30)
- **Members (name, student ID):** Pavel Marszalek (MAR0964), Tobias Janča (JAN0895)
- **Repository URL:** https://github.com/palcat13/SWI-Projekt (C08–C12 were developed on branch `c08-c12-final` and merged
  into `main` by PR #4, `325625f`; the submitted state is the tag `submission` on `main`)
- **Final submitted commit/tag:**
  - Product release candidate: tag **`v1.0-rc1`** = commit `450d5e8` (decision READY for the stated scope, see §5).
  - Submission snapshot: tag **`submission`** = `v1.0-rc1` + documents (C09–C12 records, logs, this file)
    + commit `b957186`, which changes one line in each of `scripts/ci.sh`, `tc_c08.sh` and `ops_c10.sh`
    (they print the commit instead of the tag-object hash). `src/`, `requirements-lock.txt`,
    `.python-version`, `pytest.ini` and `.github/` are identical to `v1.0-rc1`. GitHub Actions passed on
    `v1.0-rc1`, on every later commit of the branch and on the merge into `main` (C09).
  - The ZIP is a fresh `git clone` of the repository checked out at the `submission` tag, **including
    `.git`** with the whole history and all tags, so every historical baseline below can be checked out
    (`v0.2`, `c08-review`, `v1.0-rc1`, `submission` and the commits named in the documents), and the
    scripts that export revisions with `git archive` (`scripts/ci.sh`, `sandbox.sh`, `tc_c08.sh`,
    `ops_c10.sh`) work from the unpacked ZIP. It contains no virtual environment, cache or database file.
- **Build, run, test instructions:** [README.md — Build & run](README.md#build--run); one command for the
  whole check (the same as CI): `PY=python scripts/ci.sh`.
- **Test data/configuration instructions:** [README.md — Build & run](README.md#build--run)
  (non-secret environment variables, `scripts/sandbox.sh` for an isolated instance with seed data,
  `scripts/readback.py` for an independent read of the stored state). No real secret is stored:
  `SECRET_KEY` falls back to the public placeholder `dev-only-insecure-secret-key`
  (`src/config/settings.py`), test users have the dummy password `x`, sandbox seed users have none.

## 2. Product status / Stav produktu

Verified = an executed test with an oracle on `v1.0-rc1` (whole suite **85 passed**, Python 3.14.5,
[C09 record](docs/evidence-and-evolution.md#c09--integration-ci-and-release-record)).

| Function / rule | Specified | Designed | Implemented | Verified | Evidence or known gap |
|---|---|---|---|---|---|
| Create Reservation (OP-01) | YES | YES | YES | YES | [OP-01](docs/specification.md#op-01--create-reservation); `src/reservations/serializers.py`, `views.py` `ReservationCreateView`; `tests/test_cp1_create_reservation.py` (row read back from the DB, a negative case per validation rule) |
| Check Availability (OP-02) | YES | YES | YES | YES | [OP-02](docs/specification.md#op-02--check-availability); `availability.py` `blocking_reservations()` / `assess()` (one query); `tests/test_availability.py` (touching intervals, a pending request blocks until its deadline) |
| Confirm Reservation (OP-03) | YES | YES | YES | YES | [OP-03](docs/specification.md#op-03--confirm-reservation); `lifecycle.py` `confirm()`; `tests/test_confirm.py`, `tests/test_concurrency.py` (real race, one `200` + one `409`), [TC-C08-01/02](docs/evidence-and-evolution.md#c08--controlled-change-test-cases). Limit: a write lock held > 5 s still ends in `500` (R-03 (a), not verified) |
| Cancel Reservation (OP-04) | YES | YES | YES | YES | [OP-04](docs/specification.md#op-04--cancel-reservation); `lifecycle.py` `cancel()`; `tests/test_cancel.py` (24 h notice boundary, idempotent second cancel, actor rules) |
| Approval workflow (C02 v0.2: OP-05 Approve, OP-06 Reject, deadline/expiry) | YES | YES | YES | PARTLY | [OP-05](docs/specification.md#op-05--approve-reservation-new), [OP-06](docs/specification.md#op-06--reject-reservation-new), [C05 DD](docs/architecture-and-decisions.md#c05--detailed-design-approval-handling); `approval.py`, `lifecycle.py` `_decide()`; `tests/test_approve.py`, `tests/test_approval_policy.py`. Gaps: no parallel test of Approve; expiry is materialised by `manage.py expire_pending_approvals` run by hand (no scheduler, K-2) — availability is still correct because it evaluates the deadline at read time |
| Relevant business rules / invariant (BR-01 half-open intervals, BR-02 no overlapping blocking reservations of one companion) | YES | YES | YES | PARTLY | [Domain rules](docs/specification.md#domain-rules-and-invariants), [ADR-01](docs/architecture-and-decisions.md#adr-01--where-the-authoritative-confirmation-decision-is-made-and-what-enforces-br-02-under-concurrency) + [addendum](docs/architecture-and-decisions.md#adr-01-addendum--2026-10-21-sqlite-immediate-transactions); enforced on every API path by design (every status write is in `lifecycle.py`, checked by `scripts/check_architecture.py`) and, since CR-01, on the admin (`tests/test_admin.py`). Verified: sequential Confirm and Approve, a two-thread Confirm × Confirm race (`tests/test_concurrency.py`), the admin. Not verified: an Approve × Confirm race (R-03 (b)). Gap: writes through `manage.py shell` or straight into the SQLite file are not protected (developer access, ADR-01 consequence 2) |

Bare module names (`lifecycle.py`, `availability.py`, `approval.py`, …) and `tests/…` paths in this file are
relative to `src/reservations/`. Every test name with its result: [docs/logs/tests-verbose-v1.0-rc1-src.txt](docs/logs/tests-verbose-v1.0-rc1-src.txt).

## 3. Declared completed functionality / Deklarovaná dokončená funkcionalita

- **Selected functionality:** **OP-03 Confirm Reservation with the BR-02 invariant** — the C03 / C05 /
  C07 thread.
- **User goal, scope and success outcome:** a customer turns a draft into a binding booking of the
  companion; the system must never let two blocking reservations of one companion overlap, also when two
  confirmations race. Success: `200` with `CONFIRMED` (or `PENDING_APPROVAL` for a companion who
  approves); an overlap is refused with `409 OVERLAP` and the draft stays `DRAFT`.
- **Relevant main and alternative/failure scenario IDs:** REQ-04, BR-01, BR-02, OP-03 main path and
  failure paths (`OVERLAP`, `INVALID_STATE`, `INACTIVE_RESOURCE`, `PAST_INTERVAL`, `FORBIDDEN_ACTOR`);
  the race of two confirmations (REQ-04); the admin write path (CR-01).

| Existing artifact / claim | Exact path + locator |
|---|---|
| Requirements, scenarios and acceptance conditions | [specification.md — OP-03](docs/specification.md#op-03--confirm-reservation) (REQ-04, pre/postconditions, verification examples); [Requirement acceptance check](docs/specification.md#requirement-acceptance-check) |
| Use case, activity and state views; business rules/invariants | [Use-case view (v0.2)](docs/specification.md#use-case-view-v02); [Activity — Confirm reservation (OP-03)](docs/specification.md#activity--confirm-reservation-op-03) and [the approval process](docs/specification.md#activity--the-approval-process-op-03--op-05--op-06); [Reservation lifecycle (v0.2)](docs/specification.md#reservation-lifecycle-v02); [Domain rules and invariants](docs/specification.md#domain-rules-and-invariants) |
| Architecture (ownership, interfaces, static/runtime view), relevant ADR | AS-IS: [C03 Part A, A1–A8](docs/architecture-and-decisions.md#c03-part-a--as-is-mapping-of-one-scenario) (historical, before the refactor). TO-BE: [C2 responsibilities](docs/architecture-and-decisions.md#c2--system-responsibilities), [G2 static](docs/architecture-and-decisions.md#g2--to-be-static-architecture), [G3 transition ownership](docs/architecture-and-decisions.md#g3--transition-ownership-in-the-v02-statechart), [G4 runtime](docs/architecture-and-decisions.md#g4--runtime--deployment-mapping); [ADR-01](docs/architecture-and-decisions.md#adr-01--where-the-authoritative-confirmation-decision-is-made-and-what-enforces-br-02-under-concurrency) + [addendum](docs/architecture-and-decisions.md#adr-01-addendum--2026-10-21-sqlite-immediate-transactions); conformance [L2](docs/architecture-and-decisions.md#l2--architecture-conformance), `scripts/check_architecture.py` |
| Design sequence and class diagram | [H1 — Design sequence diagram: Confirm Reservation](docs/architecture-and-decisions.md#h1--design-sequence-diagram-confirm-reservation); [H2 — Focused design class diagram](docs/architecture-and-decisions.md#h2--focused-design-class-diagram); [C1 — Domain class model](docs/architecture-and-decisions.md#c1--domain-class-model) |
| Detailed design (unit, contract, significant logic and branches) | [C05 DD-1 … DD-6](docs/architecture-and-decisions.md#c05--detailed-design-approval-handling): [Key interface and contract](docs/architecture-and-decisions.md#key-interface-and-contract), [Algorithm — the deadline](docs/architecture-and-decisions.md#algorithm--the-deadline), [Decision table](docs/architecture-and-decisions.md#decision-table--effective-status), [Detailed sequence](docs/architecture-and-decisions.md#detailed-sequence-inside-the-unit) — C05 details the approval branch of OP-03 (`ApprovalPolicy.deadline_for` contract and algorithm, T-1/T-2/T-9) and the BR-02 re-check on approve. The main `CONFIRMED` path and the `OVERLAP` branch are designed at C03 level only (H1 `alt`, H2 `lifecycle.confirm`, ADR-01 addendum) |
| Actual implementation and persistent state handling | `src/reservations/lifecycle.py` `confirm()` (transaction, BR-02 check, the single status write), `_decide()`; `src/reservations/availability.py` `blocking_reservations()` (the one definition of BR-02); `src/config/settings.py` `"transaction_mode": "IMMEDIATE"`; `src/reservations/models.py` `Reservation`; `src/reservations/admin.py` (view-only, CR-01) |
| Verification cases (positive + relevant negative/boundary) | Positive: `tests/test_confirm.py::test_customer_confirms_draft`, `::test_touching_intervals_can_both_be_confirmed`, `::test_companion_requiring_approval_goes_to_pending`; negative: `::test_rejects_overlap_with_confirmed` (OVERLAP), `::test_rejects_inactive_companion`, `::test_rejects_started_interval`, `::test_rejects_wrong_actor` (FORBIDDEN_ACTOR), `::test_rejects_non_draft_state` (INVALID_STATE), `::test_only_one_of_two_conflicting_confirmations_wins`; concurrency: `tests/test_concurrency.py::test_two_racing_confirmations_end_with_exactly_one_winner`; architecture rule: `tests/test_architecture.py::test_application_obeys_the_architecture_rules`; approve: `tests/test_approve.py::test_approval_is_refused_when_the_slot_got_taken`; admin: `tests/test_admin.py`; system level over HTTP: [TC-C08-01/02](docs/evidence-and-evolution.md#c08--controlled-change-test-cases) (`scripts/tc_c08.sh`) |
| Executed test results / oracle / tested version | [C09 record](docs/evidence-and-evolution.md#c09--integration-ci-and-release-record): `v1.0-rc1`, Python 3.14.5, 85 passed ([per-test log](docs/logs/tests-verbose-v1.0-rc1-src.txt)), TC-C08-01/02 PASS, GitHub Actions passed ([export](docs/logs/c09-github-actions-runs.txt)), clean checkouts by the author and, independently, by Pavel Marszalek ([log](docs/logs/c09-clean-checkout-pavel-0fe3716.txt)); [C08 TCs](docs/evidence-and-evolution.md#c08--controlled-change-test-cases) on the before baseline `9ba8f7c`; [C07 part A](docs/technical-design-review.md) (80 passed on `8eaeb40`) |
| Related findings, changes and relevant operational/validation evidence | C06 findings F1–F3 and our disposition: [C06 Internal Evidence Assessment](docs/evidence-and-evolution.md#c06-internal-evidence-assessment); controlled change [C08 / CR-01](docs/intent-and-change.md#c08--cr-01--controlled-change-card-the-reservation-admin-must-not-bypass-the-lifecycle-and-br-02); operations [C10](docs/evidence-and-evolution.md#c10--operational-situations-and-logs) (successful confirmation, refused collision, outage, restart); validation: [C12](docs/evidence-and-evolution.md#c12--validation-execution) method A run on 2026-12-08 with one participant outside the team (proxy): A1 binding booking `CONFIRMED` and A2 cancel `CANCELLED` without help, verified by read-back ([log](docs/logs/c12-session-v1.0-rc1.txt)) |

- **Known limitations / unverified claims within this scope:** REQ-04 holds only within SQLite's 5 s busy
  timeout (a longer lock gives `500`, R-03 (a), not tested); Approve has no parallel test (R-03 (b)); C12 validation
  has one proxy participant and did not exercise the approval path; writes through
  the developer shell or directly into the database file bypass BR-02; the API has no authentication (the
  actor is `actor_user_id` in the body, D6/D7); `runserver` is a development server.

## 4. Index of existing deliverables / Index existujících výstupů

| Assignment | Existing artifact locations, version / evidence / gap |
|---|---|
| C01 — Project Frame, review, engineering spike, walking skeleton | [Project Frame](docs/intent-and-change.md#project-frame) and [Selected future pressure](docs/intent-and-change.md#selected-future-pressure); [C01 Engineering Spike](docs/evidence-and-evolution.md#c01-engineering-spike) (spike A Persistence, `tests/test_persistence_spike.py`); walking skeleton [README — CP1 walking skeleton](README.md#cp1-walking-skeleton), `tests/test_cp1_create_reservation.py`. Change + review loop: PR #1 (author Pavel Marszalek, `dcf7735`) served as the task "C01 engineering spike" (no separate issue); Tobias Janča (GitHub `SirValecekLuis`) approved it on 2026-09-14 without review comments, 10 s before merging it — [export](docs/logs/c01-pr1-review.txt). Team of two instead of 3–4 with the instructor's exception (no written record in the repository); the workload risk is R-04; decisions D1–D7 in [architecture-and-decisions.md](docs/architecture-and-decisions.md#decisions). Commits `dcf7735`, PR #1 `999d210`, PR #2 `2984819` |
| C02 — Specification v0.1/v0.2, approval change, behavior verification | [specification.md](docs/specification.md) (v0.1: OP-01–OP-04; [C02 change impact](docs/specification.md#c02-change-impact); v0.2: OP-05, OP-06, diagrams, consistency checks); [Evidence C02](docs/evidence-and-evolution.md#evidence-c02-specification--running-application) (52 tests, `scripts/demo_c02.sh` output); tag **`v0.2`** = `f764c83` (baseline v0.2 approved by Tobias Janča on 2026-09-21 with that review commit). The text as approved: `git show v0.2:docs/specification.md`; later edits `49e90eb` (C05 clarification) and `4069177` (C03/C05 review fixes). Two diagram/code mismatches found on 2026-12-08 are recorded in [Consistency check (v0.2)](docs/specification.md#consistency-check-v02) |
| C03–C04 — AS-IS, architecture, decisions, design, implementation/conformance | [C03 Part A — AS-IS](docs/architecture-and-decisions.md#c03-part-a--as-is-mapping-of-one-scenario); [C03 — Architecture](docs/architecture-and-decisions.md#c03--architecture-from-the-as-is-implementation-to-an-accepted-design) (B–L2, ADR-01); [C03 — Architecture Evidence](docs/evidence-and-evolution.md#c03--architecture-evidence); [C03/C05 review fixes](docs/evidence-and-evolution.md#c03c05-review-fixes-2026-10-21). Diagrams: A7 AS-IS, C1 domain model, E1 alternatives, G1 context, G2 static, G3 transition ownership, G4 runtime, H1 sequence, H2 class. Commits `64192d3`, `3d28f6e`, `ea9e794`, `4069177`. **C04 Quality & Measurement: N/A** — the seminar did not take place for our group (public holiday); the final assignment does not require it |
| C05 — Detailed design, derived tests, execution and DD/code consistency | [C05 — Detailed Design](docs/architecture-and-decisions.md#c05--detailed-design-approval-handling) (DD-1–DD-6); [C05 — DD Verification Evidence](docs/evidence-and-evolution.md#c05--dd-verification-evidence); `tests/test_approval_policy.py` (T-1 … T-9, results in the [per-test log](docs/logs/tests-verbose-v1.0-rc1-src.txt)). Commits `6505316`, `49e90eb`, `4069177` (T-9 fix) |
| C06 — Assessment of another team, received findings and owner disposition | Received assessment with our disposition: [c06-assessment-by-office-reservation.md](docs/c06-assessment-by-office-reservation.md); verification and decisions: [C06 Internal Evidence Assessment](docs/evidence-and-evolution.md#c06-internal-evidence-assessment) (F1–F3, own observation; the own observation about the admin was later closed by CR-01, see C08). Assessed baseline `51111fa`, recorded in `093d516`. Our own assessment of another team (sport_reservation, their commit `4bb9ebc`, 2026-10-21; F1/F2 verified by mutation, F3 by a temporary test and a runtime trace; handed over through the course LMS according to the team's recollection, added to this repository on 2026-12-08 unchanged): [c06-assessment-of-sport-reservation.md](docs/c06-assessment-of-sport-reservation.md) |
| C07/C08 (CP1) — A Technical Review, B Risks, C Six-slide Status Report | A: [technical-design-review.md](docs/technical-design-review.md); B: [C07–C08 Risk Assessment](docs/evidence-and-evolution.md#c07c08-risk-assessment-part-b) (R-01–R-04, issues, assumptions; R-01/R-02 updated 2026-12-07, the register closed on 2026-12-08); demo `scripts/demo_c08.sh`; C: the original status report `docs/c08-project-status.pptx` (unchanged). Reporting baseline tag **`c08-review`** = `9ba8f7c` (code = `8eaeb40`). The tag had never been pushed and was created on 2026-12-07. Parts A and B say it points at the hash-recording follow-up `208a948`; it points at `9ba8f7c` instead, which differs from `208a948` only by the final version of the presented PPTX, so A, B and C share one tag and the application code is the same |
| C08 — Controlled Change, baseline tests, impact/options and decision | [C08 / CR-01 Change Card](docs/intent-and-change.md#c08--cr-01--controlled-change-card-the-reservation-admin-must-not-bypass-the-lifecycle-and-br-02) (request, AC-01–AC-06, impact matrix, options A–F, ACCEPT A); [test cases TC-C08-01/02/03](docs/evidence-and-evolution.md#c08--controlled-change-test-cases) executed on the before baseline `9ba8f7c`, raw output `docs/logs/c08-tc-01-02-before-9ba8f7c.txt`, `docs/logs/c08-tc-03-before-9ba8f7c.txt`; new tests `src/reservations/tests/test_admin.py`. Peer review by Pavel Marszalek: **approved** in PR #4 on 2026-12-08 ([export](docs/logs/c08-pr4-review.txt)); his remarks and their disposition are in the Change Card |
| C09 — Change outcome, review, integration/regression, build/CI, clean checkout, release | [C09 — Integration, CI and Release Record](docs/evidence-and-evolution.md#c09--integration-ci-and-release-record): change `29dbbc5`, release candidate `v1.0-rc1` = `450d5e8`, `requirements-lock.txt`, `.python-version`, `.github/workflows/ci.yml`, `scripts/ci.sh`; GitHub Actions: six green runs, among them 47845710340 on `v1.0-rc1` and 48118536719 on the merge into `main` — [export](docs/logs/c09-github-actions-runs.txt); local CI and clean-checkout logs `docs/logs/c09-*.txt`; artifact hash; clean checkout by the author and an independent one by Pavel Marszalek (Arch Linux, Python 3.14.7, 85 passed, [log](docs/logs/c09-clean-checkout-pavel-0fe3716.txt)); review of the change: PR #4 approved by Pavel Marszalek ([export](docs/logs/c08-pr4-review.txt)); decision **READY** for the stated scope |
| C10 — Four operational situations, observed outcomes and logs | [C10 — Operational situations and logs](docs/evidence-and-evolution.md#c10--operational-situations-and-logs); `scripts/ops_c10.sh`; logging change `35309f1`; raw output `docs/logs/c10-ops-before-9ba8f7c.txt` (before baseline) and `docs/logs/c10-ops-v1.0-rc1.txt` (`v1.0-rc1`; its `rev=3d5365f` is the tag object of `v1.0-rc1` = commit `450d5e8`) |
| C11 — All four validation plans A–D | [C11 — Validation plans A–D](docs/evidence-and-evolution.md#c11--validation-plans-ad) (shared context, participant cards, internal protocols, recording forms) |
| C12 — Executed validation, findings and conclusion | [C12 — Validation execution](docs/evidence-and-evolution.md#c12--validation-execution) — method A (observed user tasks), run on 2026-12-08 with P1 (outside the team, proxy) on `v1.0-rc1`: A1 and A2 succeeded without help; findings, decision and limits in the record; raw evidence [`docs/logs/c12-session-v1.0-rc1.txt`](docs/logs/c12-session-v1.0-rc1.txt), handout [`docs/logs/c12-handout-p1.html`](docs/logs/c12-handout-p1.html) |

## 5. Final engineering conclusion / Závěrečné technické zhodnocení

- **What can actually be delivered and demonstrated?** All six operations of baseline v0.2 are
  implemented and pass their tests on `v1.0-rc1` (85 tests through the Django/DRF request stack); Create,
  Confirm and Cancel were also run over real HTTP against a running server with an independent read of the
  database file (TC-C08-01/02, C10). BR-02 is enforced on every application write path by design (ADR-01:
  every status write is in `lifecycle.py` inside one `IMMEDIATE` transaction, checked by
  `scripts/check_architecture.py`; the admin is view-only since CR-01). It is verified for sequential Confirm
  and Approve, a real two-thread Confirm × Confirm race and the admin (tests that fail on the old code and
  pass on the new one); the whole check passes in GitHub Actions and in clean checkouts by both members, one of them
  independent of the author
  ([C09](docs/evidence-and-evolution.md#c09--integration-ci-and-release-record)).
- **Most important engineering decision and its trade-off:**
  [ADR-01](docs/architecture-and-decisions.md#adr-01--where-the-authoritative-confirmation-decision-is-made-and-what-enforces-br-02-under-concurrency)
  with its [addendum](docs/architecture-and-decisions.md#adr-01-addendum--2026-10-21-sqlite-immediate-transactions):
  one Lifecycle element owns every status change and checks BR-02 in the same `IMMEDIATE` transaction,
  instead of a PostgreSQL exclusion constraint. Gained: the time-dependent pending part of BR-02 is
  covered, and the project runs from a clean checkout with only Python. Paid: one writer at a time, a
  5 s lock limit, and no protection for writes outside the application.
- **What is still incomplete, failed, blocked or not verified?** R-03 (a): a write lock held over 5 s
  returns `500` instead of a defined refusal (not tested). An Approve × Confirm race is not tested (R-03 (b)).
  Expiry has no scheduler. No authentication (D6/D7). Two optional admin tests suggested in the peer review (a
  non-superuser staff user, bulk delete) are not added, and staff have no BR-02-safe data-repair path
  (repair = raw shell or SQL, out of scope). C12: one participant outside the team (a proxy) reached a binding booking and
  cancelled one without help (2026-12-08); this does not generalise, and the approval path was not validated.
  Practical limit: a single-user development deployment (`runserver`, SQLite).
- **Release decision:** **READY** for the stated scope (a single-instance demonstration of the six
  operations of v0.2 on `v1.0-rc1`), owner Tobias Janča, 2026-12-08: CONDITIONAL on 2026-12-07, and all
  three conditions set then are now evidenced — green GitHub Actions, the peer review of CR-01 and an
  independent clean checkout by the second member
  ([C09 — release candidate decision](docs/evidence-and-evolution.md#c09--integration-ci-and-release-record)).
  READY does not cover production use, which would further require authentication (D6/D7) and a
  production server, and it does not rest on C12 (run later the same day; it supports Confirm, see §4).
