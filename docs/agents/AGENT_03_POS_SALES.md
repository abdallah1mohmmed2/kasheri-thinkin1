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
