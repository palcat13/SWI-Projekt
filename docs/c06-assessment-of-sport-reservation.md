# C06 — Assessment Form (CZ)

> Hodnocení projektu týmu **sport_reservation** od týmu Rent-a-Partner, vyplněné 2026-10-21 (assessed
> commit `4bb9ebc`). Obsah formuláře je ponechaný beze změny; tabulku **Owner disposition** vyplňuje
> hodnocený tým, proto je zde prázdná. Hodnocení našeho projektu od jiného týmu je v
> [c06-assessment-by-office-reservation.md](c06-assessment-by-office-reservation.md).

## Projekt

```text
Hodnotící tým: Rent-a-Partner (Pavel Marszalek, Tobias Janča)
Hodnocený tým: sport_reservation (podle git logu: filipmatus / Filipm64, Jakub Petrov / jakub110, vcpt)
Projekt: Rezervační systém sportovišť (Django) — repo sport_reservation
Assessed commit/tag: 4bb9ebc (main = origin/main, „CV05 complete“, 2026-10-18); tag neexistuje
Datum: 2026-10-21
```

Prostředí ověření: Python 3.14.7, Django 6.1.1 (`requirements.txt`), čistá kopie `git archive 4bb9ebc`.
Všechny mutace a dočasné testy proběhly jen v kopii; v repu týmu se nic neměnilo.

## Stavy

`YES / PARTLY / NO / N/A`

Každý řádek musí obsahovat Evidence.

## Baseline

| ID | Odpověď | Evidence / komentář |
|---|---|---|
| B1 Stejná identifikovaná baseline pro docs/code/tests | PARTLY | `4bb9ebc` je jednoznačný a docs, kód i testy v něm k sobě patří: od `d5f3687` („C03 complete“) se měnily jen `docs/` (`git diff --stat d5f3687 4bb9ebc` → `architecture-and-decisions.md`, `evidence-and-evolution.md`). Evidence ale baseline neidentifikuje: C02 uvádí `bfd2ff2` + „Commit ani tag oprav nebyl vytvořen… doplní skutečný výsledný commit/tag“ (`docs/evidence-and-evolution.md:108-112`), C03 jen `762af3d` + „Výsledný hash doplnit po jeho vytvoření“ (`:273-275`), C05 žádný commit („aktuální pracovní strom“, `:307-309`). `git tag -l` je prázdný. Navíc si odporuje stav schválení v0.2: „Tým přijímá v0.2… Datum schválení: 5.10.2026“ (`docs/baseline-approval.md:11-13`) × „formální týmové schválení není doloženo“ (`docs/baseline-v0.2.md:4-5`). |
| B2 Relevantní produkt nebo testy lze spustit | YES | Podle README (sekce „Reprodukovatelné ověření“): `manage.py test reservations` → `Ran 37 tests … OK (skipped=6)`; se `SPORT_BOOKING_TEST_DB=<dočasný soubor>` → `Ran 37 tests … OK` (i 6 souběhových testů). `manage.py check` → `System check identified no issues`; `makemigrations --check --dry-run` → `No changes detected`. Pozn.: README uvádí „prošlo všech 36 testů“, aktuálně je jich 37 (odpovídá `docs/evidence/c03-final-verification.log`). |

## C02 — Engineering Specification

Vybraná operace: **OP-03 Confirm Reservation**
Vybraný business rule / invariant: **BR-02 — dvě `CONFIRMED` rezervace téhož Resource se nesmí časově překrývat** (polouzavřené intervaly, BR-01)

| ID | Odpověď | Evidence / komentář |
|---|---|---|
| R1 Operation: input + precondition + postcondition/state | YES | Vstup: ID rezervace, `POST /api/reservations/<id>/confirm/` (`README.md:50`). Precondition: rezervace existuje, patří aktérovi, je `DRAFT` (`docs/baseline-v0.2.md:179`). Postcondition: `DRAFT → CONFIRMED`, nebo `DRAFT → PENDING_APPROVAL` + uložený čas žádosti podle `requires_approval` (`:174-177`, `:181-184`); při chybě se stav nemění (`:194-196`), příklady `:198-200`. |
| R2 Business rule/invariant je jednoznačný | YES | Zakazuje dvě `CONFIRMED` rezervace téhož Resource s překryvem `existing.start < requested.end && requested.start < existing.end`; dotyk na hranici není překryv; `DRAFT`, `PENDING_APPROVAL`, `REJECTED`, `EXPIRED`, `CANCELLED` neblokují; souběh musí dopadnout jako nějaké sériové pořadí (`docs/baseline-v0.2.md:67-74`, `:83-87`; REQ-04 `docs/requirements-review.md:12`). |
| R3 Operation/rule je konzistentní se state modelem | YES | Hrany `DRAFT→CONFIRMED` („confirm; no approval; valid/free“) a `DRAFT→PENDING_APPROVAL` („confirm; approval required; valid/free“) v `docs/images/reservation-state-v0.2.svg:30-33` (a approve hrana `PENDING_APPROVAL→CONFIRMED` na `:44-45`) odpovídají textu OP-03, tabulce vlastníků přechodů (`docs/statechart-ownership.md:12-13`), aktivitě (`docs/baseline-v0.2.md:328-332`) i povoleným přechodům v kódu (`sport_booking/reservations/domain.py:55-65`). Starší `docs/stateDiagram.svg` je výslovně označen jako historický (`docs/c02-audit.md:41-44`). |
| R4 Implementace odpovídá specifikované semantics | YES | `api.py:91-95` → `ReservationService.confirm` (`services.py:42-56`) → `_decide_confirmation` (`services.py:22-32`): čas (`rules.py:12-23`), aktivní Resource, kolize (`rules.py:34-35`, `domain.py:31-32` — stejný vzorec jako BR-02) proti jen `CONFIRMED` intervalům (`persistence.py:76-79`). Kontrola i zápis v jedné transakci `BEGIN IMMEDIATE` (`persistence.py:62-63`, `settings.py:82`), rollback při chybě (`persistence.py:32-35`). Ověřeno dočasnými testy v kopii: PENDING/CONFIRMED → 409; kolize u Resource se schvalováním → 409 a `DRAFT`; start v minulosti → 409 a `DRAFT`; sousední intervaly / překryv → `[200, 200, 409]`. |
| R5 Existuje vhodná verification evidence | PARTLY | Hlavní příklady testy mají: kolize → 409 + `DRAFT` (`tests.py:184-201`), schvalovaný Resource → `PENDING_APPROVAL` (`tests.py:203-207`), neaktivní Resource (`tests.py:347-358`), cizí rezervace → 404 (`tests.py:330-340`), souběh Confirm/Confirm a Confirm/Approve (`test_concurrency.py:60-68`, `:91-98`). Dvě části OP-03, které `docs/requirements-review.md:11` vykazuje jako ověřené („platný čas… žádná kolize“), ale žádný test neověřuje → **F1**. |

## C03 — Architecture

Vybraná responsibility: **ODP-04 — rozhodnutí o přechodu stavu rezervace** (owner: Správa rezervací / `ReservationService`)
Vybraná interaction: **H1 — dvě souběžná schválení stejného termínu** (`docs/design-sequence.md`)
Vybrané ADR/decision: **ADR-01, varianta A — společné rozhodování v aplikaci, chráněné proti souběhu** (`docs/architecture-decision.md`)

| ID | Odpověď | Evidence / komentář |
|---|---|---|
| A1 Responsibility + owner jsou explicitní | YES | ODP-04 „Spravovat životní cyklus rezervace… Ano pro změny stavu“ (`docs/system-responsibilities.md:18`); jediný owner „Správa rezervací“ (`docs/static-architecture.md:13`, `:42-45`, `:50-52`); všech 9 přechodů přiřazeno témuž ownerovi (`docs/statechart-ownership.md:9-24`). |
| A2 Skutečný code ownership odpovídá architektuře | YES | Přechody rozhoduje `ReservationService`: confirm `services.py:42-56`, approve `:58-75`, cancel `:77-87`, expire `:89-100`; zdrojové stavy hlídá `Reservation._transition` (`domain.py:55-74`). Mimo testy se `status` mění jen v `domain.py:58`, `persistence.py:103` ho jen kopíruje do řádku. Vstupy jen delegují (`views.py:9-31`, `api.py:91-111`, `management/commands/expire_reservations.py:10`). Admin má `status` jen ke čtení (`admin.py:31-42`); ověřeno dočasným testem: POST se `status=CONFIRMED` → 302, v DB zůstane `DRAFT`. |
| A3 Dynamic interaction odpovídá skutečnému call path | PARTLY | Kostra H1 sedí s runtime trace (obalené metody + `CaptureQueriesContext`): `authenticate → require_approver → service.approve → load_protected (BEGIN IMMEDIATE) → _expire_if_due → _decide_confirmation → has_conflict → X: save/commit → 200; Y: conflict → rollback → 409`. Kdo vlastní kontrolu deadline, ale H1/H2 uvádějí jinak než kód → **F3**. Drobnost bez dopadu: oprávnění správce se v kódu ověřuje před `load_protected` a dvakrát (`api.py:100`, `services.py:59`), H1 ho má až po ochraně (`design-sequence.md:40-41`). |
| A4 ADR/decision odpovídá současné implementaci | YES | Varianta A je v kódu: Confirm i Approve sdílí `_decide_confirmation` (`services.py:49`, `:69`), expirace jde přes tutéž službu. Ochrana „jako jeden celek“ (`architecture-decision.md:104-107`) = `transaction_mode: IMMEDIATE` (`settings.py:82`) + `persistence.py:37-41,62-68`; trace ukazuje `BEGIN IMMEDIATE` před čtením stavu. Ověřeno mutací: `IMMEDIATE → DEFERRED` shodí 5 ze 6 souběhových testů (`database is locked`, 3 opakování). Přijatý důsledek „serializuje zápisy i pro různá sportoviště“ (`:120`) platí. L2 kontrola (`test_architecture.py:16-65`) není vakuózní: mutace `r.status = 'CONFIRMED'` v `api.py` → FAIL; tým sám uvádí, že kontroluje jen přímé přístupy (`architecture-rule-verification.md:15-17`). |

## C04 — Quality & Measurement

Quality concern: N/A
Criterion: N/A

| ID | Odpověď | Evidence / komentář |
|---|---|---|
| Q1 Criterion je skutečně evaluable | N/A | Cvičení C04 se pro naši skupinu nekonalo (státní svátek v termínu cvičení), takže nebylo zadáno. V repu hodnoceného týmu žádný C04 artefakt není (`grep -rniE "C04\|quality\|měřen" docs README.md` nic relevantního). C06 nesmí hodnotit nic, co C01–C05 nepožadovalo. |
| Q2 Measurement měří criterion ve správném contextu | N/A | Viz Q1. |
| Q3 Decision odpovídá výsledku měření | N/A | Viz Q1. |

## C05 — Detailed Design & Unit Verification

Vybraná software unit: **„Reservation lifecycle and approval gating“** (`docs/architecture-and-decisions.md:3-4`) — `ReservationService.approve` + pravidlo deadline `min(requested_at + 24 h, interval.start)`

| ID | Odpověď | Evidence / komentář |
|---|---|---|
| D1 Design intent je explicitní a pochopitelný | YES | Responsibilities (`docs/architecture-and-decisions.md:24-34`), ownership (`:36-45`), kontrakt approve s pre/post/failures (`:47-67`), class diagram (`:69-128`), sequence (`:130-160`), operace (`:162-188`), pseudokód a pravidlo deadline (`:190-221`). |
| D2 DD odpovídá skutečné implementaci | PARTLY | Signatury, stavy a algoritmus sedí: `services.py:58-75` odpovídá pseudokódu `:193-213` včetně pořadí kontrol; deadline `domain.py:39-40` = `:219`; `rules.py:25-29` = `:176-177`. Ale popis chování při chybě odporuje kódu i vlastnímu pseudokódu, a evidence tvrdí „Neshoda nenalezena“ (`docs/evidence-and-evolution.md:294`) → **F2**. Drobnější rozdíly: DD sekvence (`:141-160`) nemá kontrolu not-pending ani `commit()` po expiraci; class diagram TimeRules (`:81-86`) nemá `validate_approval`, který kód volá (`services.py:24`). |
| D3 Unit/component tests jsou odvoditelné z DD | PARTLY | Jmenované testy existují (`tests.py:234`, `:252`, `:265`, `test_architecture.py:103`), ale „Tests derived from DD“ (`docs/evidence-and-evolution.md:279-283`) jsou jen čtyři pravidla bez párování na testy. C05 krok 5 chtěl tabulku DD element → test (min. 5) a u dvou testů zdůvodnění úrovně; to chybí. Položka „`Reservation lifecycle` unit tests v doméně a službě“ (`:286`) neodkazuje na žádný test a žádný test neimportuje `domain` ani `rules` (jen patch `rules.TimeRules.now`). C05 (`3e05867`, `4bb9ebc`) nepřidal žádný test; jde o testy z C03 přiřazené dodatečně. |
| D4 Relevantní branches/boundaries/states/failures jsou ověřeny | PARTLY | Ověřeno: not-pending → 409 (`tests.py:296`, `:418`), reject (`:252`), nový konflikt (`:234`), forbidden (`:258`), obě složky deadline přesně v `now == deadline` (`:385-407`), souběh (`test_concurrency.py:70`, `:91`, `:112`). Neověřeno: approve při nedostupném Resource (DD `:205`), chybějící `approval_request` = expirace (DD `:177`), `invalid_input` na úrovni služby, `not_found` u approve. Mutace omezené na tyto větve přežijí celou sadu (`Ran 37 tests … OK`, se `SPORT_BOOKING_TEST_DB`): kontrola nedostupného Resource jen v approve větvi (`services.py:27` → `if not reservation.resource.is_available and not reservation.is_pending():`) a `approval_request is None` → `False` v `rules.py:27`. (Úplné odstranění `services.py:27-28` sada zachytí přes `test_inactive_resource_and_invalid_availability`, protože Confirm s nedostupným Resource otestovaný je.) |
| D5 Vybraný test má smysluplný oracle/expected result | YES | `test_expiry_exact_deadline_on_approve_cancel_and_command` (`tests.py:385-407`): očekává 409 + `EXPIRED` přesně v `now == deadline` pro obě složky `min()`, odvozeno ze specifikace (`docs/baseline-v0.2.md:91`, `:399` „Při now = deadline již žádost vypršela“) a DD (`:219-220`), čas je zafixovaný mockem. Mutace v kopii: `>=` → `>` v `rules.py:28` → FAILED (failures=7); `min(...)` → jen `requested_at + 24 h` v `domain.py:40` → FAILED (failures=3). |

## Candidate findings

### F1

```text
Source:
C02

Engineering claim:
OP-03 Confirm znovu ověří platný čas a aktuální kolize (i u Resource se
schvalováním, před nastavením PENDING_APPROVAL); revize požadavků tvrdí,
že REQ-03 („platný čas, aktivní Resource a žádná kolize“) je ověřený testy.

Expected:
docs/baseline-v0.2.md:174-177 a :194-196 (neplatný interval / kolize → chyba,
stav se nezmění); aktivita docs/baseline-v0.2.md:328-331 (kolize se kontroluje
před větví „Vyžaduje schválení?“); docs/requirements-review.md:11 (REQ-03
ověřeno testy test_confirm_conflict_is_rejected_and_normal_confirm_succeeds,
test_inactive_resource_and_invalid_availability,
test_approval_request_does_not_block_until_staff_approves).

Observed:
Kód obě kontroly má (services.py:26 → rules.py:12-23; services.py:49 před
:50-51), ale žádný test je neověřuje: Confirm s už neplatným intervalem se
netestuje vůbec a kolize při Confirm se testuje jen u Resource bez schvalování
(tests.py:184-201); u schvalovaného Resource jen bez kolize (tests.py:203-220).

Evidence:
docs/requirements-review.md:11; sport_booking/reservations/services.py:22-32,
:42-56; sport_booking/reservations/tests.py:184-220.

Verification performed:
Mutace v kopii 4bb9ebc, celá sada se SPORT_BOOKING_TEST_DB:
- M3: _decide_confirmation volaný jen pro Resource bez schvalování
  → „Ran 37 tests … OK“ (mutant přežil). Dočasný test: originál
  409 „Reservation interval is already taken.“ + DRAFT; mutant 200 PENDING_APPROVAL.
- M4: v DRAFT větvi přeskočená validate_interval → „Ran 37 tests … OK“.
  Dočasný test: originál 409 „Reservation cannot start in the past.“ + DRAFT;
  mutant 200 CONFIRMED.

Result: VERIFIED FINDING
```

### F2

```text
Source:
C05

Engineering claim:
DD approve: „Chování při chybě: vrací konflikty nebo `expired` bez ukládání
terminálního stavu.“ Evidence C05: „Design ↔ implementation mismatch:
Neshoda nenalezena.“

Expected:
docs/architecture-and-decisions.md:188 (a EXPIRED je podle :21 terminální
stav); docs/evidence-and-evolution.md:294.

Observed:
Kód při expiraci stav EXPIRED uloží a commitne a teprve pak vrátí chybu
(services.py:34-40, komentář „The expiry is committed even though the
requested action is refused.“). Stejně to má vlastní pseudokód DD
(docs/architecture-and-decisions.md:196-200: expire(); save(); commit();
raise expired) a vyžadují to testy (tests.py:275, :407 assert EXPIRED).
DD si tedy odporuje sám se sebou a evidence rozpor nezachytila.

Evidence:
docs/architecture-and-decisions.md:188 × :196-200;
sport_booking/reservations/services.py:34-40; tests.py:275, :407;
docs/evidence-and-evolution.md:294.

Verification performed:
V kopii implementováno chování podle :188 (z _expire_if_due odstraněno
store.save + store.commit) → FAILED (failures=4):
test_expiry_exact_deadline_on_approve_cancel_and_command (approve/cancel ×
timeout/start). Kód i testy terminální stav ukládají; :188 neplatí.

Result: VERIFIED FINDING
```

### F3

```text
Source:
C03

Engineering claim:
V H1 deadline schválení (BR-07) vyhodnocuje TimeRules.validate_approval()
(„Platný čas“); H2: TimeRules.validate_approval() „používá
ApprovalRequest.deadline()“.

Expected:
docs/design-sequence.md:44-45; docs/design-classes.md:90 (a vazby :74-75,
třída TimeRules :24-28).

Observed:
validate_approval je jen validate_interval (rules.py:31-32) a deadline
nekontroluje. Deadline rozhoduje TimeRules.is_expired (rules.py:25-29),
volaný z ReservationService._expire_if_due (services.py:34-40, volání :65),
který uvnitř Approve commitne EXPIRED a vrátí 409. Ani is_expired, ani
_expire_if_due nejsou v H1 ani v H2. Výsledné chování je správné; neodpovídá
design: kdo deadline vlastní a jakou operací. Kontext: C05 DD už is_expired
uvádí správně (docs/architecture-and-decisions.md:83 class diagram, :145
sekvence), zastaralé jsou tedy jen C03 pohledy H1/H2, které se po C05
neaktualizovaly. H1 je scénář schválení „před deadline“ (design-sequence.md:6),
deadline tedy není jeho jádro, ale H1 i H2 výslovně uvádějí, která operace ho
kontroluje.

Evidence:
docs/design-sequence.md:44-45; docs/design-classes.md:90;
sport_booking/reservations/rules.py:25-32; services.py:34-40, :65.

Verification performed:
Dočasný test v kopii: pending rezervace s requested_at před 25 h a startem
za 1 den → deadline passed: True, validate_approval(...) → None (bez výjimky),
is_expired(...) → True; API approve → 409 {"error": "Approval request
expired.", "status": "EXPIRED"}, v DB EXPIRED. Runtime trace ukazuje
_expire_if_due → is_expired před _decide_confirmation.

Result: VERIFIED FINDING
```

## Owner disposition

*Vyplní hodnocený tým.*

| Finding | ACCEPTED / REJECTED / DEFERRED | Reason/evidence | Action / no-change |
|---|---|---|---|
| F1 | | | |
| F2 | | | |
| F3 | | | |

---

### Poznámky pro hodnocený tým (mimo 3 findings, informativní)

- Kontroly, které jsme zkoušeli a **zamítli** jako finding: souběhové testy REQ-04 opravdu chrání
  serializaci (mutace `IMMEDIATE → DEFERRED` je shodí); `select_for_update()` na SQLite nic nedělá,
  ale ochranu zajišťuje `BEGIN IMMEDIATE`, jak tvrdí ADR-01; admin lifecycle neobchází.
- Commit/tag v evidence C02/C03/C05 chybí nebo je placeholder (viz B1) — stojí za doplnění při
  zápisu C06 do `docs/evidence-and-evolution.md`.
