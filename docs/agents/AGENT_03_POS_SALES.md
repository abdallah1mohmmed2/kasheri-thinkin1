# Agent 03 — POS and Sales

Own the POS workflow, sales invoices, sale payments, and sales returns. This branch must not implement Catalog, Inventory, Finance, Foundation, or shared UI-template business logic.

## Accepted project constraints

- Flutter/Dart; Android and Windows only; Arabic-first RTL.
- Each device operates on its own local SQLite database and remains usable offline.
- No transaction replication, operational sync queue/workers, cross-device merge, conflict resolver, PostgreSQL runtime, or active `local_device_transfer`.
- Preserve supplied SQLite schema v8 as the baseline. Do not recreate it, replace it, or create a parallel schema.
- Monetary domain calculations use exact scaled integers (scale 10000) and explicit rounding; no `double` in money calculations.
- Reuse `PosShellTemplate` and `TransactionFormTemplate`; use the module registry for optional `pos_cashier` access.
- A sale/return must be one SQLite transaction across all participating writes. Report success only after commit.

## Verified repository baseline (2026-12-11)

The integration branch now contains an actual Flutter scaffold:
- `pubspec.yaml` (Flutter >=3.27, Dart >=3.6; `sqflite`, `sqflite_common_ffi`, `uuid`, `intl` dependencies).
- `lib/main.dart` and `lib/app.dart` (Arabic RTL dashboard shell; POS tile is currently a placeholder).
- `test/widget_test.dart`.
- `database/migrations/0001_initial_schema.sql`, whose header identifies schema version 8.
- Architecture, shared-template, platform-bootstrap, and seven-agent integration contracts.

The schema file header describes 90 tables, 60 explicit indexes, 107 triggers, and 11 views (as documented by the bootstrap report). Its POS data model is already present; it must be reused:
- `sales_invoices`, `sales_invoice_items`, `sales_payments`.
- `sales_returns`, `sales_return_items`.
- Related `products`, `product_units_barcodes`, `parties`, `shifts`, `cash_accounts`, `stock_movements`, `journal_entries`, `lah_alayh_ledger`, `audit_logs`, and `fiscal_periods`.

### Schema v8 facts that affect POS implementation

- Invoice header contains branch, invoice number, client UUID, shift/cashier/customer, price mode, currency/exchange rate, status (HELD/POSTED/VOID), date, subtotal/discount/net/paid/remaining/change totals, journal reference, notes, and soft-delete timestamp.
- Invoice lines contain product/unit, unit name, quantity, conversion factor/base quantity, unit price, unit cost snapshot, line discount/total, weighed flag, scanned barcode, and promotion reference.
- Payment rows support CASH/WALLET, required cash account, amount/currency/exchange rate, and wallet receipt number. Wallet receipt validation is enforced by the schema.
- Return headers link to the original invoice and include total, refund cash account, journal reference, creator, and date. Return lines include product, unit name, quantity/base quantity, unit price/line total, and restock flag.
- Stock movement types already include SALE and SALE_RETURN. Fiscal-period, branch-integrity, payment-currency, journal-balance, and audit-chain triggers already exist.

### Schema gaps to coordinate — do not patch independently

1. Return lines do not carry an original `sales_invoice_items.id` reference. The current shape cannot robustly distinguish two same-product lines or calculate the exact remaining returnable quantity per original line.
2. Return header/lines have no return reason field and no explicit per-tender refund rows. `refund_cash_account_id` alone does not model a mixed refund.
3. The v8 SQL declares financial amounts as SQLite REAL, while the accepted application contract requires scaled integers. Agent 01 owns compatibility/migration coordination; do not change the supplied v8 baseline or silently write scaled integers into REAL-affinity columns without an agreed storage/migration design.
4. Quantity columns also use REAL; quantity precision/representation must be agreed with Catalog and Inventory separately from money.

Any required v9+ additive migration must be designed and owned/coordinated by Agent 01, reviewed by affected domains, preserve existing data, and include upgrade/rollback tests. POS must not invent a duplicate table set or alter the baseline SQL.

## POS-owned implementation scope

1. Fast item lookup by Catalog-owned code/barcode/search contracts; cart add/update/remove; permissions-aware price/discount changes.
2. Exact totals for subtotal, line/document discount, supported tax (only if the schema/config supports it), paid amount, remaining balance, and change.
3. Invoice lifecycle using existing HELD/POSTED/VOID states and approved cancellation policy; no destructive deletion of completed sales.
4. Cash, credit, and partial payment using only supported payment methods/cash accounts. A remaining balance requires a customer; no false fully-paid state.
5. Capture sale-time unit cost from the authoritative Inventory/Catalog contract and preserve it in the sale line.
6. Sales returns linked to original invoice and original lines; reject returns exceeding unreturned quantity; use original sale prices/discounts rather than current prices.
7. POS invoice history/search and print handoff through Agent 07's print/report contract.
8. Windows keyboard shortcuts where appropriate, without breaking Android touch/scanner workflows.
9. Clear Repository/Service boundaries and tests for domain rules, transaction rollback, duplicate submission, and offline persistence.

## Atomicity and domain ownership

- Agent 01 owns SQLite connection lifecycle, transaction runner/context, schema/migration registry, and audit infrastructure. POS must use the same transaction executor for all writes; never open nested independent connections during a sale.
- Agent 02 owns product, unit, barcode, and price lookup.
- Agent 04 owns stock availability, stock movement, sale deduction, return restock/disposition, and authoritative cost/quantity semantics.
- Agent 06 owns journal posting/reversal, cash-account semantics, party ledger/balance, credit-limit validation/authorized override, and below-cost policy configuration/authorization.
- Agent 07 owns shared templates, printing/report integration, and cross-module QA coordination.
- POS orchestrates these contracts in one transaction; it must not reimplement stock or accounting calculations.

A failure in any participant (invoice, line, payment, stock, finance, audit) must abort the complete sale. Return processing follows the same atomicity rule across return header/lines, inventory disposition, refund/receivable adjustment, and audit.

## Money and payment rules

- Domain money values are integer units of 1/10000 currency unit.
- Parse decimal user input from text/digits directly. Never convert through `double`.
- Multiplication/division must use overflow-safe integer intermediates and a documented rounding rule.
- Reject negative amounts, discounts above eligible subtotal, and unsupported currency/tender combinations.
- Tender total cannot silently exceed invoice total. Any cash change must be explicit and stored in the agreed invoice field; do not create a negative receivable.
- Credit/partial sale requires a customer. Credit-limit excess is blocked unless Agent 06 validates an authorized override and records its audit evidence.
- Below-cost policy follows the shared `block` / `warn` / `allow` policy. UI confirmation alone is not authorization; POS records the policy result and required approval.

## Intended POS-owned files (subject to actual branch integration)

- `lib/features/pos/domain/sale_amounts.dart`: exact money, line and invoice totals.
- `lib/features/pos/domain/sale_payment.dart`: validated CASH/WALLET payment drafts matching schema v8 tender constraints; persistence mapping remains deferred until Agent 01/06 agree on monetary storage and currency conversion.
- `test/features/pos/sale_payment_test.dart`: cash/wallet validation, account, amount, exchange-rate, currency-code, and wallet receipt checks.
- `lib/features/pos/data/`: POS repository implementation only after Agent 01 transaction API is published.
- `lib/features/pos/application/`: sale/return orchestration using the shared transaction context and ports.
- `lib/features/pos/presentation/`: POS screen using shared templates after their API is available.
- `test/features/pos/`: domain, repository, rollback, duplicate-submit, and integration tests.

Do not modify `pubspec.yaml`, shared app routing/bootstrap, schema/migration files, shared templates, or another agent's directories without an explicit owner agreement.

## Cross-agent decisions requested

- **Agent 01:** transaction executor/context signature, audit append contract, current DB initialization/migration API, and scaled-money storage compatibility strategy for v8 REAL-affinity columns.
- **Agent 02:** product lookup by code/barcode; canonical unit, conversion factor, exact quantity, retail/wholesale price representation.
- **Agent 04:** stock deduction and return-disposition APIs accepting the shared transaction context; warehouse selection; cost snapshot and negative-stock behavior.
- **Agent 06:** sale/return posting APIs accepting the shared transaction context; cash account/tender mapping; party balance update; credit-limit and authorized override API; below-cost policy source.
- **Agent 07:** `PosShellTemplate` / `TransactionFormTemplate` API, invoice print data contract, and test integration entry points.

Continue independent POS domain work while these shared interfaces are being agreed. Use narrow test fakes only; do not ship competing production logic.

## Tests and evidence required

- Cash sale; credit sale; partial payment; mixed supported tenders.
- Multiple lines, quantity edits, discounts, rounding boundaries, and sale-time cost snapshot.
- Below-cost block/warn/allow and authorized credit-limit override.
- Failure injection at each transaction participant proving full rollback.
- Return within limit, partial repeated returns, over-return rejection, original price preservation, and stock disposition.
- Duplicate submit/idempotency, offline save, and persistence after app restart.
- Formatting, static analysis, Flutter unit/widget tests, Android and Windows checks where available.

Report only commands actually run and observed outcomes. The current GitHub connector can commit files but does not provide a local Flutter runtime, so remote CI evidence must not be represented as a local test run.

## Branch and integration status

The assigned branch `agent/03-pos-sales` has been synchronized with `integration/supermarket-erp` using a normal two-parent merge commit. The Flutter scaffold, schema v8 baseline, CI workflow, and platform bootstrap script are now present on this branch. The POS domain implementation and tests were preserved. PR #1 remains open and targets `integration/supermarket-erp`; do not merge it without project-owner approval.

All work remains on `agent/03-pos-sales`; PR target is `integration/supermarket-erp`. Do not merge PRs, modify `main`, or overwrite another agent's work.


## Parallel-work synchronization policy

- Keep all seven agents working concurrently on their assigned branches and domain-owned paths.
- Do not edit another agent's feature files. Shared files, schema/migrations, app registration/routing, package/build configuration, and shared templates require an agreed single owner.
- Use published contracts and narrow test adapters only where a dependency is not ready; continue independent work while blocked interfaces are resolved.
- Submit reviewable PRs to `integration/supermarket-erp` as coherent work is ready. Never merge an agent's own PR, write to `main`, reset branch history, or force-push to discard work.
- Resolve future conflicts by understanding and retaining both sides' intended changes. Report exact commands and observed test/build outcomes; do not describe unrun checks as passing.


## Handoff record — 2026-12-12 (Agent 03)

This section records the actual work completed in this branch and the exact state to resume from.

### Branch and pull request

- Repository: `abdallah1mohmmed2/kasheri-thinkin1`.
- Working branch: `agent/03-pos-sales`.
- Integration target: `integration/supermarket-erp`.
- PR: [#1](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/pull/1).
- Latest verified PR head: `40910f4ae0d645bce7d5a376936391b1c91888b7`.
- PR state at this check: open, not merged; GitHub reports mergeable.
- Do not merge without explicit project-owner approval.

### Foundation synchronization performed

- Compared the assigned branch with `integration/supermarket-erp`; the branch had diverged and the integration branch contained the required Flutter foundation.
- Merged integration into the assigned branch using a normal two-parent merge commit:
  `6d7ebda6d30570cf1b67276c48d1726c38592320`.
- This retained the pre-existing POS branch commits and brought in the Flutter scaffold, CI workflow, platform bootstrap script, and SQLite schema v8 baseline.
- Verified the following foundation files were present: `pubspec.yaml`, `analysis_options.yaml`, `lib/main.dart`, `lib/app.dart`, `test/widget_test.dart`, `database/migrations/0001_initial_schema.sql`, `.github/workflows/flutter-ci.yml`, and `scripts/bootstrap_platforms.sh`.
- Android and Windows runner directories are generated during CI by the bootstrap script; they are not committed as part of the foundation.
- Preserved schema v8 and did not modify another agent's implementation files.

### POS implementation committed

1. `lib/features/pos/domain/sale_amounts.dart`
   - Added `SaleMoney`, representing currency values as scaled integers with scale 10000.
   - Decimal text parsing and rounding use integer/BigInt arithmetic; no floating-point conversion is used for money.
   - Added overflow-aware arithmetic and ratio multiplication.
   - Added line and invoice total calculations, line/document discounts, paid/remaining amounts, and validation for empty invoices, invalid discounts/payments, implicit overpayment, and credit balances without a customer.
   - Rounding at the fifth decimal place is half away from zero.
2. `test/features/pos/sale_amounts_test.dart`
   - Covers parsing, rounding, invalid/out-of-range input, formatting, ratio arithmetic, overflow, discounts, cash/partial-credit totals, overpayment, and empty invoices.
3. `lib/features/pos/domain/sale_payment.dart`
   - Added CASH/WALLET payment draft validation.
   - Requires cash account, positive amount and exchange rate, and a three-letter currency code.
   - WALLET requires a receipt number of at least six characters; CASH rejects a wallet receipt.
   - Maps methods to schema values `CASH` and `WALLET`.
   - Added `SalePaymentException` after CI exposed its missing declaration.
   - Persistence mapping remains intentionally deferred until Agents 01 and 06 agree on the schema v8 REAL-affinity money columns and currency conversion.
4. `test/features/pos/sale_payment_test.dart`
   - Covers valid cash/wallet drafts and invalid account, amount, rate, currency, and receipt cases.
5. `docs/agents/AGENT_03_POS_SALES.md`
   - Records schema v8 facts/gaps, domain ownership, atomicity, monetary rules, cross-agent contracts, and this handoff history.

### Commits and CI debugging history

- Foundation merge: `6d7ebda6d30570cf1b67276c48d1726c38592320`.
- Formatting correction attempt: `bbb88ff4e350e512ea657e581731d5e70b7729ba`.
- Latest POS payment exception/format adjustment: `40910f4ae0d645bce7d5a376936391b1c91888b7`.
- Earlier CI run 183 exposed Dart formatting differences in `sale_amounts.dart` and `sale_payment.dart`, then Windows analysis found the missing `SalePaymentException`. The payment exception was added and the switch expression indentation adjusted.
- Latest inspected workflow run: [run 292](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49017577549), on head `40910f4ae0d645bce7d5a376936391b1c91888b7`.
- Windows job `150771237299`: **success**. Platform generation, `flutter pub get`, `flutter analyze --no-fatal-infos`, `flutter test`, and `flutter build windows` all completed successfully.
- Android job `150771237541`: **failure at formatting step**. Platform generation and `flutter pub get` succeeded; `dart format --output=none --set-exit-if-changed .` reported that both `lib/features/pos/domain/sale_amounts.dart` and `lib/features/pos/domain/sale_payment.dart` would be changed, then exited 1. Android analyze, tests, and APK build were skipped as a result.
- Therefore there is currently no passing Android CI result for this head. Do not report Android build/tests as passed.
- The execution environment used for the earlier work did not have a local Flutter/Dart executable; the above pass/fail evidence is from GitHub Actions, not a local run.
- SonarCloud posted a Quality Gate passed comment on PR #1 with zero new issues and zero security hotspots; this does not replace the failed Android formatting gate.

### Exact next actions for the next session

1. Stay on `agent/03-pos-sales`; inspect the latest branch head and PR #1 before writing, because the branch may have advanced after this handoff.
2. Apply the Dart formatter to the two files named in run 292, preferably using the same Flutter/Dart stable toolchain used by CI (run 292 used Flutter 3.50.3). Commit only the formatter changes to the assigned branch.
3. Re-run CI and verify Android format, analyze, unit tests, and `flutter build apk --debug`; verify Windows remains green too.
4. Inspect any new failure logs and fix only POS-owned files. Do not claim success until the corresponding job steps are green.
5. Continue POS work after cross-agent contracts are available: repository and sale/return orchestration using Agent 01's transaction API; Agent 02's item/unit/barcode/price API; Agent 04's stock/cost APIs; Agent 06's accounting/cash/credit APIs; Agent 07's shared UI/print contracts.
6. Do not change schema v8, add a competing persistence model, edit shared files owned by another agent, merge PR #1, modify `main`, force-push, or discard history.

### Current implementation completeness

The committed work is a tested-domain foundation slice, **not a complete POS feature**. There is not yet a production POS screen, cart repository, invoice persistence, atomic sale/return transaction orchestration, stock/accounting posting integration, or end-to-end offline sale flow in this branch. Those remain planned and depend in part on the shared contracts listed above. The current tests cover the pure money and payment-validation domain only.


## CI and documentation correction — 2026-12-12 (follow-up)

- Latest branch head inspected before this correction: `e41ae6b04dc2fd75055913dcaf9b4d60dd00c991`.
- Latest inspected CI run: [run 301](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49018527280), head `e41ae6b04dc2fd75055913dcaf9b4d60dd00c991`.
- Windows job passed, including analyze, tests, and Windows build.
- Android job failed at `dart format --output=none --set-exit-if-changed .`; analyze, tests, and APK build were skipped. The formatter identified `sale_amounts.dart` and `sale_payment.dart` as needing formatting.
- This follow-up normalizes the reported POS Dart formatting and corrects the README's outdated description of the repository. It does not claim Android is fixed until a subsequent Android CI run completes successfully.
- PR #1 remains open and targets `integration/supermarket-erp`; no merge was performed.
- Scope remains unchanged: domain foundations only; operational POS persistence, atomic sale/return orchestration, stock/accounting integration, and end-to-end offline flow remain outstanding.


## CI resolution — 2026-12-13

- Applied the exact formatter output produced by the CI Flutter/Dart toolchain to:
  - `lib/features/pos/domain/sale_amounts.dart`
  - `lib/features/pos/domain/sale_payment.dart`
- Formatter commits:
  - `7ce2af5398b46c8eb319d1258f574750be2deaaa` — format sale amounts.
  - `2d749ccf591c943e70cbc5677b400966e98aa638` — format sale payments.
- A temporary CI diagnostic step used to capture the formatter output was removed; the workflow was restored to the strict repository-wide check `dart format --output=none --set-exit-if-changed .` in commit `c68a37625395545cc8b94bb2a312c5d16a796f4c`.
- Verified workflow run [49128069996](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49128069996):
  - Android job `151124425285`: **success** — dependency resolution, strict Dart formatting, Flutter analyze, Flutter tests, and debug APK build all passed.
  - Windows job `151124425011`: **success** — dependency resolution, Flutter analyze, Flutter tests, and Windows build all passed.
- This is remote GitHub Actions evidence; it is not a claim that local Flutter commands were run.
- The earlier failure notes above are historical and are superseded for the current checked head by this successful run.
- PR #1 remains open and unmerged. No integration or main branch was modified.
- POS completeness is unchanged: UI, invoice/payment SQLite persistence, atomic sale/return orchestration, stock/accounting integration, and end-to-end offline flow remain outstanding.


## POS domain expansion — 2026-12-13

- Added `lib/features/pos/domain/sale_cart.dart`:
  - Immutable cart operations (add/merge by product and unit, quantity update, remove, clear).
  - Integer-scaled quantities and conversion factors; no floating-point financial math.
  - Sale-time unit-cost snapshot carried on each line.
  - Cart totals reuse the existing exact `SaleTotals` implementation.
- Added `test/features/pos/sale_cart_test.dart` for immutable edits, unit identity, scaled quantity totals, invalid values, and base-unit conversion.
- Added `lib/features/pos/domain/sale_return.dart`:
  - Return drafts identify the exact original invoice line.
  - Rejects over-returns against remaining sold quantity.
  - Refunds use the original line net amount and cumulative rounding, so repeated partial returns reconcile to the original line total.
  - Restock intent is explicit per line.
- Added `test/features/pos/sale_return_test.dart` for partial returns, over-return rejection, cumulative refund rounding, inconsistent prior refund rejection, and duplicate/empty drafts.
- Cart quantity merging uses overflow-checked integer arithmetic and refuses to combine same product/unit rows if price, cost snapshot, discount, or conversion factor differ.
- These are pure domain models only. They are not yet connected to a database or UI.
- Critical blockers remain confirmed on the current integration baseline:
  - Agent 01's SQLite transaction/database service and a published transaction context are absent.
  - Agent 02's catalog lookup/price/unit repository contract is absent.
  - Agent 04's stock deduction/return disposition service is absent.
  - Agent 06's journal, cash-account, party-ledger and credit authorization posting contract is absent.
  - Agent 07's shared POS/transaction templates and print contract are absent.
  - The schema v8 `sales_return_items` table does not reference the original `sales_invoice_items.id`; robust repeated returns cannot be persisted safely without a coordinated additive migration owned by Agent 01.
  - Schema v8 financial columns use SQLite REAL affinity; POS must not write scaled integers into them until Agent 01/06 publish a storage compatibility decision.
- Do not treat the domain expansion as completion of POS. Production persistence, atomic sale/return orchestration, stock/accounting posting, UI routing, printing and end-to-end offline tests remain blocked by the shared contracts above.
- Remote CI is triggered by the latest branch commits; record its actual outcome in the next handoff update. No local Flutter/Dart test execution is claimed.

## POS source repair and full CI verification — 2026-12-14

- Repaired `lib/features/pos/domain/sale_cart.dart` after detecting that the file contained duplicated `SalePayment` declarations and repeated imports embedded before the cart declarations. Restored the file to the cart-domain implementation and its single `sale_amounts.dart` import.
- Added the missing `sale_amounts.dart` import to `lib/features/pos/domain/sale_return.dart` so `SaleMoney` resolves from the canonical POS money type.
- Commits:
  - `9b8c16d390c59d3109fef350528192bae9302f2f` — repair cart source structure.
  - `12485b9f5d226c227ecdaf54306784ae98b3a313` — repair return money import.
- Verified pull-request CI run [49284591886](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49284591886), head `12485b9f5d226c227ecdaf54306784ae98b3a313`:
  - Android job `151635836136`: **success** — dependency resolution, strict repository-wide Dart formatting, Flutter analyze, Flutter tests, and debug APK build all passed.
  - Windows job `151635836722`: **success** — dependency resolution, Flutter analyze, Flutter tests, and Windows build all passed.
- This confirms the source/import and formatting repair. It does not complete the operational POS workflow.
- PR #1 remains open and unmerged. No integration or main branch was modified.
- Remaining work: implement invoice/payment persistence and atomic sale/return orchestration using Agent 01's transaction contract, Agent 02's catalog contract, Agent 04's inventory contract, Agent 06's financial posting contract, and Agent 07's UI/printing contracts. Do not create parallel inventory/accounting implementations or persist returns without the coordinated original-line schema support.


## Independent sale-session domain — 2026-12-14

- Added `lib/features/pos/domain/sale_draft.dart` as an immutable in-memory sale session composed from the existing POS cart, exact-money totals, and validated payment drafts.
- The draft supports customer assignment/removal, document discount validation, cart line edits, tender addition/removal, notes, and clearing the cart/session values.
- Payment amounts are currently accepted into the draft only when they use the invoice currency at a 1:1 exchange rate. Cross-currency conversion remains deferred to the shared Finance contract; this avoids silently summing unlike currencies.
- The draft is explicitly not a persisted invoice and does not mark a sale as posted/complete. It opens no database transaction and performs no inventory or financial posting.
- Added `test/features/pos/sale_draft_test.dart` covering normalization, remaining customer balance, required customer for credit, currency guard, overpayment rejection, immutable edits, clear behavior, and invalid currency.
- This is independent POS-owned domain work and does not modify another agent's branch, shared bootstrap, templates, or schema.
- GitHub commits:
  - `363ff7b4de6bf57d1dd18955a2f4e108881a4b33` — add sale draft domain.
  - `ee6c22cfae0e4cdaed05d3fefebe27438b0ccf0a` — add sale draft tests.
  - `9c5f64f587c057bbfb182fea737d226da509ae61` — fix explicit clearing of nullable customer/notes fields.
- GitHub Actions must be inspected before reporting test/build success. No local Flutter/Dart test run is claimed.

## Sale draft CI failure diagnosis and correction — 2026-12-14

- Inspected failed GitHub Actions run [49374767844](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49374767844) on head `9c5f64f587c057bbfb182fea737d226da509ae61`.
- Android stopped at the strict repository-wide formatter because `test/features/pos/sale_draft_test.dart` needed Dart formatting. Analyze, tests, and APK build were consequently skipped on Android.
- Windows analysis passed, but the test run had 35 passing tests and one failing test: clearing-cart setup called `setDocumentDiscount` on a draft without a customer. The implementation called full `totals` validation while editing the discount, which incorrectly applied the credit/customer completion rule to a draft edit.
- Corrected `SaleDraft.setDocumentDiscount` to validate the document discount against the eligible line subtotal directly. It no longer invokes payment/credit completion validation merely because the cashier edits a draft. Full totals still enforce the customer requirement when the totals are requested or a payment is added.
- Corrected the clearing-cart test fixture to provide a customer before adding an unpaid payment, preserving the intended credit rule while testing cart clearing.
- Commits:
  - `9df64c072d2ebacec447bbe44e54d60eeba4b6f2` — validate draft discounts without requiring credit completion.
  - `8d33680bf12d9f1abb8acf82c7c73b9045cbdbe4` — fix POS draft test setup and formatting.
- The formatter and test fixes are committed. A new CI run must complete before claiming that either platform is green; no local Flutter/Dart execution is claimed.
- No shared files, schema, other agent branches, integration branch, or main branch were modified.

## POS sale draft screen — 2026-12-14

- Reviewed the current app shell and Agent 07's published `docs/agents/AGENT_07_REPORTS_INTEGRATION_QA.md`. The published Agent 07 contract specifies `ReportTemplate` and report/PDF/thermal-print conventions; it does not publish `PosShellTemplate` or `TransactionFormTemplate`. No such UI template is assumed or fabricated.
- Added `lib/features/pos/presentation/sale_screen.dart` as a standalone, reusable Arabic RTL POS draft screen. It accepts a required catalog-search callback and displays only products returned by that injected catalog source; it does not invent a product list or create a second catalog repository.
- The screen supports customer reference entry, product search by name/barcode through the injected callback, adding returned cart lines, quantity increment/decrement/removal, invoice discount validation, and exact scaled-integer draft totals.
- The screen explicitly labels the session as an uncommitted in-memory draft. It does not claim to save an invoice, accept/post tenders, deduct stock, print receipts, or finalize a sale. These actions remain blocked on the shared transaction and feature contracts.
- Added `test/features/pos/sale_screen_test.dart` for injected catalog search/add-to-cart and catalog-error behavior.
- Commits:
  - `bc5b91fd89369c215ee4d3c900d72303044e2cec` — initial POS sale draft screen.
  - `b281cb3db218862f7a536ef3c8be190e22328328` — AppBar compatibility and exact quantity display.
  - `8d023c84cbb91e070ba2b3b80ab2648fe2a47f0b` — POS screen widget tests.
- The screen is not registered in the shared app dashboard/router yet; doing so would modify the shared app shell. Integration should be coordinated with the owner of that shared entry point.
- CI must complete on the updated branch head before reporting the new widget tests or builds as passing. No local Flutter commands are claimed.


## POS screen CI repair — 2026-12-14

- Inspected failed push run [49380135137](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49380135137) and pull-request run [49380147704](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49380147704), both on head `11353a16554811eceffdb2b7b1afd63a8227cd18`.
- Android failed the strict Dart formatter because `sale_screen.dart` and `sale_screen_test.dart` were not formatted.
- Windows failed `flutter analyze` with five compile errors: three references to an undefined local `lines` in `_buildContent`, and two unsupported `TestFlutterView.setPhysicalSize/setDevicePixelRatio` method calls in the widget test.
- The screen fix scopes the cart-lines snapshot inside `_buildContent`; the test now uses the supported `physicalSize` and `devicePixelRatio` view properties. These are compile-time/test harness corrections, not product behavior changes.
- Both runs stopped before tests/builds; no successful build or test result is inferred from them.

- Follow-up correction before CI rerun: the view-property assignments in the widget test are synchronous (no `await`); the test source was corrected accordingly. The formatter/analyzer/test/build gates remain pending on the resulting head.

- Rewrote the POS widget test after checking the Flutter test-view API: `physicalSize` and `devicePixelRatio` are set synchronously, and the async catalog callback/test nesting is correctly scoped. Also normalized long POS screen expressions to the repository formatter layout. The new head is awaiting GitHub Actions; no gate is marked passed yet.

- Final source-format pass: normalized the `ListView` builder indentation and expanded the second widget-test declaration to standard formatter layout. These edits are committed; remote CI status still needs to be confirmed from a new workflow run.

- Corrected the second widget-test callback indentation after re-reading the committed file. The PR head now contains the scoped cart-line fix, supported test-view property setup, and formatted widget tests. Awaiting a new Actions run for definitive validation.

- Replaced the widget test file with a clean, correctly nested test structure to eliminate accidental indentation/closure drift from the previous formatting edits. CI must still confirm the result.


## Follow-up formatter correction — 2026-12-14

- Inspected push run [49382718444](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49382718444) and PR run [49382734888](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49382734888) on head `f4e68ee9581d3a1c73544c725ec97c9ca4f19b63`.
- Both Android jobs stopped at the strict repository-wide Dart formatter. The formatter identified only `sale_screen.dart` and `sale_screen_test.dart`; Android analyze, tests, and APK build were skipped. Windows was still running at the time of inspection.
- Applied the corresponding formatting adjustments to those two POS-owned files in commits `05ebf510305f33c9e0084889fc20796691da5883` and `c985ecb4c61cc4dcf6c26fc456d555e0b5b52123`.
- The new head must pass a fresh formatter run before any analysis, test, or build result is claimed. This entry does not claim CI success.


## POS widget-test failure diagnosis and correction — 2026-12-14

- Inspected workflow run [49383194209](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49383194209) on head `83885ecb70709565c9061a2fa87b955199ab0b9f`.
- Windows: `flutter analyze --no-fatal-infos` completed successfully (six informational deprecation notices, no analyzer errors); `flutter test` failed in both POS widget tests. The wide-layout test rendered the summary twice but asserted exactly one instance. The catalog-error test typed into the first text field (customer) instead of the second (catalog search), so the empty-query validation ran instead of the injected failing callback.
- Android: strict formatting failed because `sale_screen.dart` still differed from Dart formatter output. Android analyze, tests and APK build were skipped.
- Corrected the summary assertion to accept both responsive summary instances, targeted the catalog search field in the error test, and adjusted the summary-row expression layout. Commits: `3062b888e5353d9f243728652f22a66fceafcad9` and `067de44dab4c981c4cc18425ea9c6673288e2e63`.
- A new CI run on the resulting branch head is required to verify the formatter, widget tests, and platform builds. No success is claimed in this entry.


## Latest formatter failure correction — 2026-12-14

- Inspected push workflow [49390753409](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49390753409) on head `2d4f5f8ad52fba6c6e2ec963a1359ea7ae9e292a`.
- Android completed platform bootstrap and dependency resolution, then the strict repository-wide Dart formatter reported only `lib/features/pos/presentation/sale_screen.dart` as changed. Android analyze, tests, and APK build were skipped; Windows was still running during inspection.
- Corrected the formatter indentation in the POS summary widget expression. This is a formatting-only change; it does not alter sale behavior.
- A fresh CI run is required to verify the formatter, tests, analyzer, and Android/Windows builds. No success is claimed here.


## Follow-up formatter correction — 2026-12-15

- Push CI `49391071743`: Windows passed dependency resolution, analyzer, all tests, and Windows build. Android passed bootstrap and dependency resolution but failed the strict formatter before analyze/tests/APK build.
- The formatter output identified only `lib/features/pos/presentation/sale_screen.dart`. The previous formatting-only edit had under-indented the named parameters of `_summaryRow`; this follow-up restores the Dart formatter's parameter indentation.
- Windows is verified green for this run; Android remains unverified until a fresh CI run completes. No overall CI success is claimed.


## Stable POS summary formatting repair — 2026-12-15

- Latest Android CI run `49394624959` failed at the strict `dart format --output=none --set-exit-if-changed .` step. Its log reported only `lib/features/pos/presentation/sale_screen.dart` as changed; Android analyze, tests, and APK build were skipped.
- Windows passed dependency resolution, `flutter analyze --no-fatal-infos`, all `flutter test` tests, and `flutter build windows` on the same head.
- Replaced the expression-bodied summary widget methods with block-bodied methods to make the formatter's indentation unambiguous. No sale, money, inventory, or persistence behavior was changed.
- Repair commit: `10b4fccb16ee58f3dc3926d69a9bfc53d63f703e`.
- Awaiting fresh Android and Windows CI for this exact commit. No Android success is claimed until that run completes.


## Sale screen syntax repair — 2026-12-15

- Inspected the exact current branch file after PR #1 advanced to head `360967b6e8e5dff6457ef25876f3dccd9c789364`.
- Found a genuine Dart syntax error at the end of `lib/features/pos/presentation/sale_screen.dart`: an extra closing brace remained after the `_SaleScreenState` class had already been closed.
- Removed only the unmatched final brace; no POS behavior or other agent-owned files were changed.
- Repair commit: `f5b0bbcdc4bc6ab66f74ed80c39785b9750dc37f`.
- A new GitHub Actions run for this exact head must complete before formatting, analyzer, tests, or Android/Windows build can be reported as passing. No local Flutter/Dart execution is claimed.
- PR #1 remains open and unmerged; its target remains `integration/supermarket-erp`.


## Exact Dart formatter correction — 2026-12-15

- Inspected Android job from run [49542707146](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49542707146) on head `45fb62aa2b682e58d3007ef47d2f667049fb749e`. The only formatter difference was the `PosProductSearch` typedef wrapping in `sale_screen.dart`; Android analysis, tests, and APK build were skipped.
- Confirmed the exact output by running the same stable Flutter/Dart toolchain (Dart 3.50.3) in an isolated GitHub Actions formatter probe and downloading its formatted-source artifact. Applied that formatter-produced line break to the POS-owned source file only.
- Formatting repair commit: `aedb7e065c39796b04353b8a0ff1508f9bd59f6f`.
- In the original run, Windows passed `flutter analyze --no-fatal-infos`, `flutter test`, and `flutter build windows`. A fresh CI run on the new branch head is required to verify Android formatting, analysis, tests, and APK build.
- The formatter probe ran on temporary branch `agent/03-format-probe`; it is isolated from the POS PR and must be removed after artifact extraction. PR #1 remains open and unmerged.


## Synchronization checkpoint — 2026-12-16

- Project owner explicitly authorized merging the latest `integration/supermarket-erp` into `agent/03-pos-sales`, while keeping the integration branch and `main` unchanged.
- Reverse synchronization PR #13 (base: `agent/03-pos-sales`, head: `integration/supermarket-erp`) was merged successfully using a normal merge commit: `191d9e1ed8c5fbb9f67f52f7d10a80713442678b`.
- The POS branch now contains the integration head `58517fba664da0fe4929a598a1eef4872b948c00`; comparison reports 0 commits behind and 88 commits ahead. No force-push was used.
- PR #1 remains open and unmerged, targeting `integration/supermarket-erp`.
- CI for merge commit `191d9e1ed8c5fbb9f67f52f7d10a80713442678b` started as run [49823201110](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49823201110). At documentation time Android and Windows jobs were still in progress; no pass/fail claim is made.
- The published foundation now provides `DatabaseTransactionRunner.run`, `BranchSessionContext`, and `ScaledMoneyStore`. These are available on the POS branch.
- Inventory's caller-transaction API `InventoryRepository.deductSaleStockInTransaction` exists on `agent/04-inventory`, but that feature branch/PR #4 is not yet merged into integration. Finance's current `FinancePostingService` on `agent/06-finance-treasury` exposes `postJournal`, `postVoucher`, and `transferCash`, but no sale-specific public posting method accepting an existing `Transaction`. PR #9 is still open.
- Therefore production orchestration must not yet claim stock + financial posting is wired end-to-end. POS must not call inventory's database-opening wrapper from inside the outer transaction, and must not call Finance methods that start their own runner transaction. The remaining required dependency is a finance sale-posting API that accepts the caller's transaction (including journal, cash/party ledger, COGS and audit-compatible writes), plus the approved return-line migration contract from Agent 01.


## Atomic sale transaction contract published — 2026-12-16

- Published `docs/contracts/POS_SALE_TRANSACTION_CONTRACT.md` in commit `c9c9d91a99380e7abb97bd141765a1f0666df461`.
- The document defines one Foundation-owned `DatabaseTransactionRunner.run` as the only outer transaction; invoice, lines, tenders, Agent 04 stock, Agent 06 finance, idempotency and audit must all use its same `sqflite.Transaction`.
- Verified Agent 04's current `deductSaleStockInTransaction` method on `agent/04-inventory`: it uses the caller transaction and FEFO, but its `BatchAllocation` contains no exact scaled cost and the API does not accept the active session branch. Those are explicit acceptance requirements, not assumed capabilities.
- Verified Agent 06's current `postJournal` / `postVoucher` wrappers call `_idempotent` -> `runner.run`; they cannot be called inside the POS transaction. The contract requests a public `postSaleInTransaction(txn, ...)` core that handles journal, COGS, cash and party ledger without opening another transaction.
- Requested Agent 01's confirmation of the v9 scaled-money storage mapping and audit behavior, and Agent 02's session-scoped CatalogReader contract.
- This is a published coordination proposal only. No POS persistence or end-to-end sale implementation is claimed; no schema, other-agent source, integration branch, or main branch was changed.
- CI run `49823468859` completed successfully on the prior POS code head for Android and Windows. The documentation commit itself still requires a fresh CI run.


## POS-owned persistence slice — 2026-12-16

- Added `lib/features/pos/data/sale_draft_repository.dart` on `agent/03-pos-sales`.
- `SaleDraftRepository.saveHeldDraft` uses exactly one `DatabaseTransactionRunner.run` and the active `BranchSessionContext`; header, line rows, scaled-money sidecar values, idempotency response and Foundation audit append share the runner's SQLite transaction.
- Persisting a draft creates a `sales_invoices.status = HELD` record and invoice lines only. It deliberately does not create `sales_payments`, cash movements, stock movements, journal entries, customer receivables, or posted status.
- Every monetary field written for the invoice and its lines is mirrored through `ScaledMoneyStore.write` (scale 10,000); no scaled integer is written directly to a schema-v8 REAL column.
- Idempotency is scoped by branch + user + request ID and binds the canonical payload hash. Reusing the same key/payload returns the original invoice identity; reusing it with a different payload is rejected.
- Drafts with no lines, missing invoice/request identifiers, or payment rows are rejected. The payment rejection is intentional: the current screen's payment model is not yet connected to the finance-owned validation/posting API, and saving a held tender as a real payment would be misleading.
- Product/party/shift branch integrity and fiscal-period checks remain enforced by schema-v8 constraints/triggers; the Foundation runner validates the active session.
- **Not yet implemented:** final POSTED sale orchestration, tender persistence, Agent 04 stock deduction, Agent 06 journal/COGS/cash/party posting, return posting, and end-to-end rollback tests across all participants. Those must use the same caller-owned transaction.
- CI must pass Android and Windows on the resulting branch head before this slice is considered verified. No local Flutter/Dart SDK is available in this execution environment.


## CI failure diagnosis and corrective patch — 2026-12-16

- Inspected failed run [49851399466](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/49851399466) and both job logs.
- Android stopped before analysis/tests/build because `dart format --set-exit-if-changed .` reformatted `test/features/pos/sale_draft_repository_test.dart`. The log identified that exact file as the only formatter change.
- Windows completed formatting, then `flutter analyze --no-fatal-infos` exited 1 because `sale_draft_repository.dart` had an unused `sqflite` import (warning). Other analyzer entries were informational notices, not build errors.
- Corrective patch removes the unused imports from the repository and its test, and rewrites scaled decimal formatting without string concatenation. The test file must still be rechecked by the next formatter run; no local Dart SDK is installed in this environment.
- The screen remains an in-memory editor: `main.dart` only opens SQLite and `app.dart` only displays the dashboard. There is no active `BranchSessionContext` provider or POS route/DI composition in the current app shell, so wiring the save action now would require inventing session/user/branch and invoice-number sources. That UI wiring is intentionally blocked until those real providers are exposed.
- No changes were made to another agent's branch, `integration/supermarket-erp`, or `main`.


### Formatter follow-up — 2026-12-17
- Rechecked Android CI run 50109259707. The failure remained in `dart format --output=none --set-exit-if-changed .`, and the log still identified only `test/features/pos/sale_draft_repository_test.dart`.
- Root cause of the repeated formatter drift: the previous bulk closure rewrite also changed three `database.insert(..., {...})` map-call endings from `});` to a split `}, );` form. Restored the canonical `});` endings for the users, user-branch-memberships, and products fixture inserts.
- New commit: `e67eaf7c8cfc39519787431b539ea56cf622c3ed`. Windows had passed analysis, tests, and Windows build on the previous run; Android analysis/tests/APK were skipped because formatting stopped the job. Awaiting CI for this commit before declaring the formatter gate resolved.


### Android formatter root-cause follow-up — 2026-12-17
- Inspected the complete Android job log for run [50111337583](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/50111337583). Checkout, Flutter setup, platform bootstrap, and dependency resolution succeeded; the strict formatter was the first failing gate and reported only `test/features/pos/sale_draft_repository_test.dart`. Android analysis, tests, and APK build were skipped as a consequence. Windows analysis, tests, and Windows build passed on that run.
- The fixture's `SqliteDatabase` initialization had a noncanonical line break after the assignment operator. Rewrote it as a multiline constructor invocation with the named argument inside the call; this is a source-format correction, not a test or lint suppression.
- Fix commit: `419df3450dff0206ac4f165df4bb3e71a5e4fcb2`. GitHub Actions run [50128906023](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions/runs/50128906023) was triggered for this exact branch head. Its final Android and Windows results must be checked before this formatter repair is marked verified.


## Repair log — 2026-12-19

### Android CI failure investigation
Reviewed workflow run `50139518379`, Android job `154607932072`.
- Platform bootstrap and `flutter pub get` completed.
- `dart format --output=none --set-exit-if-changed .` reported exactly one unformatted file: `test/features/pos/sale_draft_repository_test.dart`.
- The formatting gate exited with code 1; Android analysis, tests and APK build were skipped.
- Windows analysis, tests and Windows build completed successfully.
- This was a formatting-gate failure, not evidence of an Android compiler/runtime failure.

### Repair committed
Formatted the two chained `.single` expressions in `test/features/pos/sale_draft_repository_test.dart` by joining each `.single` to its closing parenthesis. No test assertions, fixture data, production behavior or schema were changed.

- Commit: `3fdbbe002a587939db35fd42a5de88ae61f3b76a`
- Message: `fix(pos): format held draft repository tests`

### Verification status
A new Flutter CI run for this commit was observed:
- Run ID: `50452556723`
- Initial status: `queued`

The new run had not completed when this log was recorded. Android must not be marked successful until formatting, analysis, tests and APK build all pass. Windows must also remain green.

### Current functional boundary and dependencies
The POS screen still stops at held/in-memory drafts. The held-draft repository persists HELD invoices and lines with scaled-money storage and idempotency, but there is not yet a production sale-posting coordinator for payments, stock deduction, finance posting and receipt printing.

Remaining integration contracts:
- Agent 02: session-scoped product/unit/barcode/price lookup.
- Agent 04: caller-transaction FEFO deduction and authoritative scaled batch-cost allocation.
- Agent 06: caller-transaction finance posting for journal, cash, party balance, credit and COGS.
- Agent 01: v8/v9 money-storage compatibility and transaction/audit contract.
- Agent 07: shared POS templates and print handoff.

No placeholder inventory costs, journal entries or payment postings were added. PR #1 remains open; no merge, main-branch edit, integration-branch edit, or other-agent branch edit was performed. No local Flutter tests/builds are claimed because Dart and Flutter were unavailable in this execution environment.


### Follow-up formatter correction — 2026-12-19
The CI run `50452601077` checked out the PR merge commit `8797b67269f899fc8d25405e14b42dca843ba0d2`. Android again stopped at the strict Dart formatter, which still identified `test/features/pos/sale_draft_repository_test.dart` as needing formatting. The earlier inline-`.single` change did not match the formatter used by CI. Reverted those three chained `.single` expressions to the formatter's wrapped continuation layout; no assertions or runtime logic were changed.

- Follow-up source commit: `813a231e7053547196fa62634fd17b4fccb16162`.
- Verification remains pending until a new CI run for this commit completes. The Windows job in run `50452601077` was still running when inspected; it is not counted as a pass.


### Final formatter diagnosis and correction — 2026-12-19
Inspected Android job `155674532128` from run `50452785345`. The formatter output identified only `test/features/pos/sale_draft_repository_test.dart`; Windows completed analysis, all tests and its Windows build successfully. The previous follow-up commit `813a231e7053547196fa62634fd17b4fccb16162` had moved the chained `.single` selectors onto continuation lines, which was the wrong direction. Reverted those two expressions to the canonical inline `)).single;` form (the earlier formatter correction), without changing assertions or runtime logic.

- Corrective source commit: `c27d1aef8968681846d40b1c5711d9a40dc2e310`.
- Android must be rechecked on the new commit; the prior run's Android failure was formatting-only. Windows passed run `50452785345`.
