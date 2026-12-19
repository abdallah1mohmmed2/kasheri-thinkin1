# Finance and Treasury — Implementation Notes

## Current baseline

- Runtime target: Flutter/Dart with device-local SQLite on Android and Windows.
- Existing schema baseline: database/migrations/0001_initial_schema.sql, ending with PRAGMA user_version = 8.
- Existing finance objects include chart_of_accounts, cash_accounts, journal_entries, journal_lines, vouchers, lah_alayh_ledger, cash_transfers, currencies, and currency_exchange_rates.
- lah_alayh_ledger is documented in SQL as the sole source for party balances. The separate account_balances table named in a later requirement is not present in the inspected v8 migration.
- The v8 migration stores financial amounts in SQLite REAL columns, including journal line amounts, cash account balance, party credit limit, vouchers, ledger amounts, and cash transfers. This does not provide exact scale-10000 integer persistence.

## Exact money contract

- Domain money is a signed 64-bit integer with scale 10000.
- Parsing accepts decimal text only; financial calculations do not pass through double.
- Excess fractional precision is rounded half away from zero at the parse boundary.
- Currency display precision must be supplied explicitly from an approved currency configuration. Schema v8's currencies table does not define minor-unit precision.
- Intermediate arithmetic uses BigInt and rejects signed 64-bit overflow.
- Display rounding is half away from zero; stored values retain all four scaled decimal places.

## Journal lifecycle

1. Build an immutable draft with at least two lines.
2. Validate every line has an account identifier and a positive amount.
3. Sum both internal sides using exact scaled integers.
4. Reject the draft unless the two totals are exactly equal.
5. Persist draft, lines, posting state, balances, source-document link, and audit event in one SQLite transaction once the storage contract is available.
6. Posted entries remain immutable. Corrections must use a new, traceable reversal/correction entry.

The current slice implements steps 1–4 as a pure domain validator. Database posting is intentionally not wired to v8 REAL columns because converting scaled integers into those columns would not guarantee exactness.

## Party balance presentation

The accepted shared contract states positive = له, negative = عليه, zero = settled. The projection from the existing ledger is lah - alayh. User-facing labels are متبقي له, متبقي عليه, and مسدَّد with zero formatted using the configured currency precision (for example, 0 / 0.00 / 0.000).

Credit exposure is the positive amount owed by the party (the magnitude of a negative signed balance). An override is only accepted when the caller has already established authorization; the authorization audit record must be written by the eventual posting transaction.

## Required coordination with Agent 01

- Provide a versioned, non-destructive exact-integer storage strategy for money fields currently declared REAL.
- Define backfill, verification, and rollback behavior before new integer fields become authoritative.
- Confirm the authoritative balance representation. The v8 migration has no account_balances table and derives party balances from lah_alayh_ledger.
- Preserve v8 tables, triggers, views, seed data, and existing installations; do not replace the schema.

No schema file or shared database bootstrap file is modified by Agent 06.

## Current test coverage added

- Exact decimal parsing and rounding.
- Formatting at explicitly supplied currency precision.
- Signed 64-bit overflow rejection.
- Balanced multi-line journal validation and unbalanced/invalid journal rejection.
- Party-balance projection and credit-limit boundary behavior.
- Posting-account eligibility, voucher validation, and same-currency cash-transfer validation.

Tests are authored but must be run in Flutter CI; no local test result is claimed.


## SQLite posting implementation (Agent 06 branch)

The finance persistence slice now consumes Agent 01's shared foundation APIs:
- `DatabaseTransactionRunner.run` validates the active branch session and encloses the complete posting operation plus the chained audit append in one SQLite transaction.
- `ScaledMoneyStore.write` writes every financial value to the scale-10,000 sidecar and mirrors the compatibility REAL field inside that same transaction.
- The existing `idempotency_keys` table is reserved and completed in the posting transaction. Repeated matching requests return the committed document ID; key reuse with a different user, route, method or payload hash is rejected.

Implemented repository operations:
- Manual journal creation: inserts an unposted header, inserts exact scaled lines, then posts the entry so the existing posted-journal trigger validates the complete entry.
- Receipt/payment vouchers: persist voucher, linked journal, party ledger row and cash-account balance change as one unit. The journal must contain the voucher party and the exact amount against the selected cash account. Adjustment vouchers are deliberately rejected pending their own accounting policy.
- Cash transfers: persist transfer, linked balanced journal, source/destination cash balance changes, and optional fee expense line in one unit.
- Party balances: read only `lah_alayh_ledger` scaled sidecar values and compute `lah - alayh` with BigInt intermediate arithmetic.

Rollback coverage:
- `finance_posting_service_test.dart` injects a failure after the voucher, journal, cash balance and party ledger writes. It asserts that all documents, journal rows, ledger rows, idempotency rows, audit rows and scaled cash changes are rolled back.

Integration dependency and limits:
- Agent 01 foundation is merged into `integration/supermarket-erp` (merge `2f485829e46c041d81e60efb9e7e9991c46586d1`). This finance branch now carries the exact shared audit/session/transaction/scaled-money source files from that integration contract; this is source adoption only, not proof of passing CI.
- This commit adds persistence services, not UI screens or a posting-account configuration wizard.
- Receipt/payment journal account selection is supplied by the caller and validated against the selected cash account and party. No automatic chart-of-account mapping is invented.
- Currency conversion/FX vouchers and adjustment vouchers are outside this slice.
- CI is the acceptance gate; code commits alone are not proof of successful tests or native builds.


## POS sale posting integration — blocked on upstream contracts

A source inspection on 2026-12-14 found that Agent 03's `agent/03-pos-sales` branch currently exposes POS domain value objects (`SaleMoney`, `SaleCart`, `SalePayment`) under `lib/features/pos/domain/`, but no invoice persistence/use-case contract was present under `lib/features/pos` at the inspected branch head.

Agent 04's `InventoryRepository.deductSaleStockInTransaction` accepts a caller-owned `Transaction` and returns `List<BatchAllocation>`. The current `BatchAllocation` contains batch ID and quantity only; it does not expose an exact scaled cost allocation. The inventory repository also currently uses `double` for base quantities and batch costs.

Consequently, this branch does not add a speculative `SaleFinancePostingDraft` or COGS calculation. A safe implementation requires:
- Agent 03 to publish the persisted/approved sale header and line contract, including branch, party, currency, exact net/discount/payment amounts, and the caller-owned transaction boundary.
- Agent 04 to publish an exact scaled cost allocation result for each consumed batch (and clarify whether inventory movement/cost valuation is already written by the same transaction).
- Finance to consume those contracts without re-deducting stock, deriving cost from selling price, or opening a nested transaction.

Until those contracts exist and a shared transaction integration test can exercise them, POS sale journal/party/COGS posting remains unimplemented and this PR must remain draft.


## Review and corrective work — 2026-12-19

### Repository and branch scope

- Repository: `abdallah1mohmmed2/kasheri-thinkin1`.
- Working branch: `agent/06-finance-treasury`.
- Integration comparison target: `integration/supermarket-erp`.
- No changes were made to the integration branch or to another agent's branch.
- The branch comparison reported `diverged`, 89 commits ahead and 105 behind at the time of review. This is a merge-readiness warning; it is not safe to merge this branch blindly.

### Files inspected

- `lib/core/accounting/finance_posting_service.dart`
- `lib/core/accounting/treasury_validator.dart`
- `lib/core/accounting/treasury_models.dart`
- `lib/core/accounting/party_balance.dart`
- `lib/core/accounting/money.dart`
- `lib/core/database/database_transaction_runner.dart`
- `lib/core/database/scaled_money_store.dart`
- `database/migrations/0001_initial_schema.sql`
- `test/core/accounting/finance_posting_service_test.dart`
- `.github/workflows/finance-format-probe.yml`

### Confirmed behavior

- Voucher and cash-transfer posting execute through the caller's `DatabaseTransactionRunner` transaction boundary.
- The transaction runner validates active user, branch membership and session before executing the operation, then appends the audit event before commit.
- Scaled-money writes mirror the compatibility column and update the scale-10,000 sidecar in the same transaction.
- The existing test suite covers voucher rollback injection points, transfer posting, same-request replay, and scaled cash balance updates.
- The party balance view in Schema v8 uses `SUM(lah_amount) - SUM(alayh_amount)`; the domain projection uses the same sign convention.

### Corrective change in this review

Added a regression test to `test/core/accounting/finance_posting_service_test.dart`:

- First post a receipt voucher using a request id and amount 10.00.
- Reuse the same request id with a changed amount of 11.00.
- Assert that the second request is rejected.
- Assert that exactly one voucher, journal, ledger row, idempotency record and audit row remain.
- Assert that the cash balance remains at the result of the first posting only, including the scale-10,000 sidecar value.

This closes a test-coverage gap around idempotency-key reuse with a different payload. It does not claim a new service behavior: the existing service already compares user, request hash, method and route and rejects a mismatch.

### Remaining blockers — explicitly not represented as completed

1. **Purchases:** no public finance posting API was found that accepts the purchasing invoice contract and the caller-owned transaction to atomically post supplier liability, inventory value, adjustments and partial payments. This must be implemented after confirming the purchasing and inventory contracts. Do not create a parallel stock receipt or invent accounting mappings.
2. **POS:** sale finance/COGS posting remains blocked on Agent 03's persisted sale contract and Agent 04's exact batch-cost allocation contract. Do not calculate COGS from selling prices or deduct stock again.
3. **Full-schema verification:** the finance service tests currently construct a reduced in-memory schema. They are not a substitute for integration tests against the complete Schema v8 migration plus v9 migration.
4. **CI:** no passing Android/Windows workflow result is asserted by this review. Run Flutter formatting, analysis, tests and native builds on the updated branch and record the actual run URLs/results.
5. **Branch divergence:** reconcile the 105-commit behind state against the integration branch through a reviewed integration strategy. Do not merge or rebase blindly and do not change the integration branch as part of this agent task.

### Verification status

- Regression test authored and committed.
- No local Flutter execution was available during this review.
- CI execution and Android/Windows build status remain pending; source changes alone are not evidence of a passing build.


### CI workflow inspection and cleanup

- Inspected `.github/workflows/flutter-ci.yml`. It already runs on pushes to `agent/**` and defines Android and Windows jobs with formatting, analysis, tests and native builds.
- Queried workflow runs for the corrective documentation commit; the GitHub Actions connector returned no run records for that commit. Therefore no Android/Windows success is claimed.
- Removed the temporary `.github/workflows/finance-format-probe.yml`; the repository's full Flutter CI workflow is the intended acceptance gate.
- The corrective test and documentation commits are on the agent branch, but the CI result must still be checked from GitHub Actions after the branch push is processed.
