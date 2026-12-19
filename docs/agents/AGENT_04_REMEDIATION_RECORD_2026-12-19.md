# Agent 04 — Remediation Record (2026-12-19)

## Scope and safety

- Repository: `abdallah1mohmmed2/kasheri-thinkin1`
- Working branch: `agent/04-inventory`
- Pull request: #4, target `integration/supermarket-erp`
- This record does not authorize edits to `integration/supermarket-erp`, `main`, or files owned by Agents 01, 03, 05, 06, or 07.
- PR #4 must remain Draft until every acceptance gate below is implemented and verified.
- This is an implementation handoff and verification record, not a claim that the code defects have already been fixed.

## Source inspection performed

Inspected `lib/features/inventory/data/inventory_repository.dart` on `agent/04-inventory`, including `receivePurchaseStockInTransaction` (around line 917 in the inspected revision).

Verified in source:
1. Purchase receipt accepts `double quantityBase`.
2. It inserts a `stock_batches` row with `unit_cost: 0`.
3. It returns only a `String batchId`.
4. The receipt hook accepts a caller-owned `Transaction` and does not start its own transaction, which is a useful foundation but is insufficient for traceability, valuation, authorization, or idempotency.
5. Existing inventory source also contains zero-cost writes and a transfer path that copies legacy `unit_cost`; these must be reviewed together when adopting the scaled-money sidecar.

Inspected the shared `DatabaseTransactionRunner` source on `integration/supermarket-erp`. Its contract:
- validates active branch session, user, branch, membership, and device binding inside a SQLite transaction;
- runs the supplied operation using that same transaction;
- appends the audit-chain event before commit;
- therefore an operation or audit append failure should roll back the same transaction.

The current inventory repository does not consume this runner/session contract. No safe authenticated session injection point was established in the inventory feature during this inspection. Do not fabricate a session or bypass the app's authentication lifecycle.

## CI and Git verification

- Inspected workflow run: `50150851252`.
- Android job: success (format, analyze, tests, debug APK build).
- Windows job: success (analyze, tests, Windows build).
- Git comparison at inspection: `agent/04-inventory` is 101 commits ahead and 1 behind `integration/supermarket-erp`; the branches have diverged.
- Passing CI proves the checked workflow passed on its tested head. It does not close the functional/security acceptance gates listed below.
- Do not claim a fresh pass for any commit created after this inspection until a new run completes on that exact commit.

## Required code remediation — Agent 04-owned files

### A. Purchase receipt API
Replace the current weak receipt signature with an explicit typed contract:
- caller-owned `sqflite.Transaction`; no nested transaction or independent commit;
- invoice ID and invoice-line ID;
- stable idempotency/request key;
- product and warehouse identity validated against the authorized branch in the same transaction;
- exact base quantity representation (integer/scaled quantity with documented scale; no binary floating-point quantity contract);
- scaled unit/extended cost at money scale 10,000 and explicit currency;
- reject missing/unknown cost; never substitute zero;
- persist batch and movement cost through the canonical `ScaledMoneyStore` in the same transaction;
- persist invoice-line-to-batch allocation and return a typed result with batch/allocation IDs, accepted quantity, exact cost snapshot, and currency;
- deterministic allocation/remainder behavior; partial receipts and multiple batches per source line must be explicit.

Do not decide weighted-average, landed-cost capitalization, discount/tax/freight allocation, or FEFO cost consumption locally. Consume only the written policy approved by Agent 06. If the approved contract supplies line acquisition cost only, preserve that snapshot and keep additional landed-cost allocation out of scope.

### B. Purchase return API
Publish a separate caller-transaction return port:
- references the original invoice line and receipt allocations;
- decrements only the eligible remaining quantity from those exact batches;
- supports partial returns;
- rejects cumulative over-return, duplicate retries, wrong product/warehouse/branch, and invalid source lines;
- returns exact batch/quantity/cost snapshots for Agent 06's supplier-credit workflow;
- does not create journals, supplier balances, or financial postings itself.

### C. Session, authorization, and atomic audit
- Use the canonical `BranchSessionContext` and `DatabaseTransactionRunner` at the outer user-command boundary once Foundation supplies the authenticated-user/session lifecycle and dependency injection.
- Derive branch scope from the validated session, never from an untrusted UI branch ID.
- Keep all SQL for the command on the runner-provided transaction.
- Do not append audit in a second transaction from an internal transaction hook.
- Add explicit branch predicates to branch-owned reads and writes, including warehouse lifecycle, stocktake transitions, and inventory history.
- If Foundation has not supplied an authenticated session injection point, keep the gate blocked and record the exact missing integration point; do not invent one.

### D. Money and transfer consistency
- Read/write `stock_batches.unit_cost`, `stock_movements.unit_cost`, and `stocktake_items.difference_value` through the canonical `ScaledMoneyStore` and exact scale-10,000 integer arithmetic.
- Keep legacy REAL columns only as compatibility mirrors if the migration contract requires them; never use them as calculation inputs.
- Transfer must preserve the exact scaled cost snapshot and currency according to the approved valuation contract.
- Unknown cost must remain unknown/rejected, not silently become zero.
- Stocktake variance valuation and write-off/disposal valuation require an approved cost source and must not be guessed.

### E. Required full-schema tests
1. Exact quantity and cost conservation for receipt allocations.
2. One invoice line split across multiple batches; partial receipt and subsequent receipt.
3. Duplicate receipt request is idempotently rejected/returned without double stock.
4. Missing cost/currency rejected.
5. Batch insert failure and movement insert failure roll back batch, movement, allocation, and caller invoice state.
6. Invalid/revoked session rejected.
7. Branch A cannot read or mutate branch B rows even when it knows row IDs.
8. Audit append failure rolls back inventory and money-sidecar writes.
9. Transfer preserves scaled cost/currency snapshots.
10. Partial purchase return, cumulative over-return rejection, duplicate return rejection, and rollback after injected failure.
11. Run against canonical full Schema v8 plus the approved migration(s), not a reduced fixture.

## Cross-agent dependencies

- Agent 01: authenticated user/session lifecycle and feature dependency injection/navigation registration; canonical runner/session API.
- Agent 06: authoritative inventory valuation, currency, scale, rounding, unknown/zero-cost semantics, receipt/return cost snapshots, and FEFO/stocktake valuation policy.
- Agent 05: purchase invoice-line identity, idempotency key, partial receipt/return orchestration, and caller-owned transaction integration.
- Agent 03: sale stock deduction integration and the approved cost-allocation contract.
- Agent 07: consume stable inventory/purchase/finance adapters only after their contracts are implemented and reviewed.

Draft invoice save/edit must remain stock-neutral. Do not activate purchase receipt or return posting until the caller transaction and rollback tests pass.

## Acceptance decision

**NOT READY TO MERGE.** Keep PR #4 Draft. Re-run Android and Windows CI, full-schema integration tests, analyzer/formatter, and the security quality gate on the final implementation head. Review the actual SonarCloud security findings; do not suppress or waive them without issue-specific analysis.

## Actions performed in this remediation pass

- Re-inspected the actual purchase receipt implementation and confirmed the unresolved `double` quantity, zero-cost batch, and untyped return contract.
- Inspected the shared transaction runner contract on the integration branch.
- Verified Android and Windows success for workflow run `50150851252`.
- Verified branch divergence (101 ahead, 1 behind) and retained the Draft/no-merge decision.
- Added this remediation record on the Agent 04 branch.
- No inventory production code was changed in this pass because the required authenticated session injection point and authoritative Agent 06 valuation contract are not established by the inspected source. Making up either would create a security/accounting defect rather than repair one.
