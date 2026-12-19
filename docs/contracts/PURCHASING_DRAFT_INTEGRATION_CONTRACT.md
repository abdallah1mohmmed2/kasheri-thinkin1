# Purchasing Draft Integration Contract

Status: proposed by Agent 05; draft-only boundary is active on `agent/05-purchasing`.
Owner: Agent 05 — Purchasing.
Scope: supplier validation and purchase-invoice draft headers/lines only.
Related PR: [#11](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/pull/11).

## 1. Current persistence contract

- Header source: existing Schema v8 `purchase_invoices`, with `status = 'DRAFT'`.
- Draft-line source: additive `purchase_invoice_draft_items`, created with `CREATE TABLE IF NOT EXISTS`; it does not rewrite Schema v8.
- Header and line operations include explicit branch/document predicates and revalidate supplier, warehouse, product and unit references.
- **Session/audit adoption is not yet complete:** the current purchasing repository constructors accept a raw `Database`, and mutation methods accept `branchId`; they do not themselves accept `BranchSessionContext` or execute through `DatabaseTransactionRunner`. The workspace's session gate is not a substitute for repository-level validation inside the transaction. Before treating these writes as foundation-compliant, Agent 05 must route session-scoped mutations through the shared runner and prove audit rollback, or obtain an explicit reviewed exception from Agent 01.
- Supplier must exist in the same branch, be active/not deleted, and have party type `SUPPLIER` or `BOTH`.
- Optional warehouse must belong to the same branch and not be deleted.
- Currency must exist and be active.
- Product must be active/not deleted and belong to the active branch or be a shared catalog product (`branch_id IS NULL`).
- Selected unit must belong to the selected product, match its unit name, and match the stored conversion factor. Base unit must match the product's base unit and factor 1.0000.
- Invoice/expiry dates are canonical calendar dates in `YYYY-MM-DD`; date-times and impossible calendar dates are rejected.
- Quantity and conversion factor must be positive; bonus quantity, unit cost and discount must be non-negative. Discount cannot exceed gross line amount.
- Draft line quantity and money values are stored as signed SQLite INTEGER values at scale 10,000. Line multiplication and aggregate totals use integer-safe/BigInt intermediates and reject signed-int64 overflow.
- **Scaled-money sidecar decision remains open:** `purchase_invoice_draft_items` is an additive table not present in the current v9 `ScaledMoneyStore` allowlist. Its integer values are exact and never mirrored to v8 REAL fields, but Agent 01 must confirm whether draft-only values are intentionally exempt from `ScaledMoneyStore` or publish the approved sidecar extension/adapter. Do not write these values to legacy REAL columns.
- Duplicate internal invoice numbers are rejected by the database unique constraint; the failed insert leaves no second draft.

## 2. Draft data exposed to other agents

The purchasing repositories expose:
- Header: `id`, `branchId`, `invoiceNo`, `supplierId`, `invoiceDate`, `currencyCode`, `supplierInvoiceNo?`, `warehouseId?`, `notes?`, and explicit `status = DRAFT`.
- Line: `id`, `invoiceId`, `productId`, `unitId?`, `unitName`, `quantityScaled`, `bonusQuantityScaled`, `conversionFactorScaled`, `unitCostScaled`, `discountAmountScaled`, `lineTotalScaled`, `batchNo?`, and `expiryDate?`.
- Draft line total is the sum of `lineTotalScaled` values; it is a draft preview only and is not written to legacy header totals or the v8 invoice-item table.
- Currency is inherited from the parent invoice header; consumers must not aggregate draft amounts across currencies.

Consumers must validate the active branch session and load the header through `getById(branchId:, id:)`; do not trust an invoice ID or branch ID supplied only by UI state. Draft lines must be loaded through `list(branchId:, invoiceId:)`. Repository-level session/runner enforcement remains a required follow-up as stated above.

## 3. Agent hand-off boundaries

### Agent 01 — Foundation/security
- Owns migrations, shared database lifecycle, branch sessions, transaction runner, money sidecar and audit infrastructure.
- Agent 05 does not edit foundation-owned migration/schema/bootstrap files.
- For future posting/receipt orchestration, use the shared managed database and one caller-owned SQLite `Transaction`; do not open an independent production connection.
- **Review request:** confirm the intended money-sidecar policy for the new draft-only line table and the required `DatabaseTransactionRunner`/audit pattern for draft create/update/delete.

### Agent 04 — Inventory
- Agent 05 does not create batches, stock rows, stock movements, stock receipts, or update stock quantity/cost while saving drafts.
- Current inspected owner-branch port: `InventoryRepository.receivePurchaseStockInTransaction(Transaction txn, { productId, warehouseId, quantityBase, documentId, documentType, batchNo, expiryDate, createdBy })`. It creates a batch and PURCHASE movement in the caller transaction and currently initializes `unit_cost` to zero.
- This receipt port is not called by draft save. Before any future receipt is enabled, Agent 04 and Agent 05 must agree on scaled quantity/cost, purchase-line-to-batch allocation, audit ownership, and rollback tests. The inspected inventory repository still uses `double` for base quantities; no purchase-return/over-return transaction port was found in the inspected current branch.
- Draft creation or draft-line editing must never call the receipt API.

### Agent 06 — Finance/treasury
- Agent 05 does not create journal entries, cash/payment rows, supplier ledger entries, or update supplier balances.
- Current finance owner branch exposes journal/voucher/cash-transfer operations and `partyBalance(partyId:, currencyCode:, branchId:)`; the inspected `FinancePostingService` does **not** expose purchase-invoice posting on a caller-owned `Transaction`.
- A future purchase-posting operation must be Agent 06-owned, accept the validated purchase document snapshot and explicit/inherited currency, use scaled money and audit in the same caller transaction, and reject duplicate/replayed posting requests. Account mapping, payable direction, discounts/tax/freight, partial payment and reversal semantics must be approved by Agent 06.
- No draft total may be interpreted as a posted payable or financial balance.

### Agent 07 — Reports/integration QA
- Draft listings may be reported as operational draft counts/line previews, clearly separated from posted purchase reports.
- Draft amounts must not be included in purchases expense, supplier balance, cash flow, inventory valuation, or posted financial reports.
- The current `REPORT_DATA_CONTRACTS.md` states that Agent 07 must not invent purchase totals or calculate accounting/inventory values. Its current report contract does not yet define a concrete purchasing draft query/adapter or prove exclusion tests.
- Add read-only draft operational query contract and tests proving draft rows are excluded from posted reports and draft previews agree with source lines. Posted purchase totals must wait for authoritative Agent 05/06/04 lifecycle contracts.

### Agent 02/03 — Catalog and POS
- Purchasing reads active products and unit metadata only. It does not change catalog prices, stock, sales, or customer balances.
- Shared product/unit identity is treated as reference data; the purchasing feature does not own catalog mutations.

## 4. Explicitly deferred behavior

The following are out of scope for this draft slice:
- Financial posting, journal creation, supplier balance/payable update, payments, cashbox movement, or partial payment.
- Inventory receipt, stock quantity/cost changes, batches, stock movements, weighted-average cost updates, or FEFO allocation.
- Purchase returns, landed-cost allocation, freight apportionment, and supplier credit notes.
- Cross-device synchronization or database merging.

These actions require separately reviewed contracts and tests. No UI action labelled "ترحيل" or "استلام" is exposed by the current draft workflow.

## 5. Required integration acceptance tests

- Invalid/inactive/cross-branch supplier, warehouse, currency, product or unit is rejected without partial persistence.
- Invalid date, non-positive quantity/conversion, negative bonus/cost/discount, excessive discount, and invalid expiry are rejected.
- Line and invoice total calculations use exact scaled integers and reject signed-int64 overflow.
- Cross-branch, deleted and non-DRAFT invoice access is rejected for line add/update/remove/list/total.
- Draft creation/edit/deletion leaves legacy invoice totals, payments, journals, supplier balances, stock, batches and stock movements unchanged.
- Session validation and audit append happen in the same transaction as branch-scoped draft mutations; injected audit failure rolls back the draft mutation.
- Sidecar policy for draft monetary fields is explicitly approved by Agent 01 and covered by round-trip/reconciliation tests.
- Agent 04/06/07 future adapters are tested independently; no dependency is activated by draft save.

## 6. Contract change process

This is a proposal for cross-agent review, not permission to implement posting or receipt. Any future change to the hand-off payload or atomic transaction boundary must be agreed with the owning agent and recorded here before implementation. PR #11 remains Draft until review and integration gates are satisfied.

## 7. Cross-agent review findings — 2026-12-17

The following is a source-level review of the owner branches at the inspected heads; it is not an approval to begin posting or receipt:
- Agent 01 foundation contract is binding on `integration/supermarket-erp`; purchasing's raw-Database/branchId-only repository API has not yet demonstrated runner/session/audit adoption.
- Agent 04 has a caller-transaction receipt primitive, but it seeds batch unit cost to zero and does not expose purchase-item allocation or purchase-return allocation. It is a stock movement primitive, not a complete purchase receipt/costing contract.
- Agent 06 has finance posting and party-balance services, but no composable purchase invoice posting API accepting the same caller transaction was found.
- Agent 07 has a read-only report contract and finance party-balance adapter; no purchasing draft report adapter/exclusion integration test was found.
- Accordingly, the current draft slice remains operational-only. The four items above are explicit integration gates; no posting, receipt, report-total, or cross-agent completion is claimed.


## 8. Session/audit and sidecar implementation update — 2026-12-18

The previous open implementation items in sections 1, 3 and 5 have now been addressed in the Agent 05 branch:
- All supplier, draft-header and draft-line mutations call `DatabaseTransactionRunner.run` with the required `BranchSessionContext`. The runner revalidates the active session, active user/branch and membership inside the transaction; it updates the session heartbeat and appends the audit record before commit. Audit failure therefore aborts the same transaction.
- Repository constructors require the validated session. Branch arguments retained for compatibility with current presentation call sites are checked for exact equality with `session.branchId`; SQL scope is restricted to that validated branch.
- Read methods validate the session before branch-scoped reads.
- Draft line monetary fields `unit_cost_scaled`, `discount_amount_scaled`, and `line_total_scaled` use the approved `ScaledMoneyStore.scaledOnlyFields` policy and `writeScaledOnly/readScaledOnly`. The draft table columns remain zero placeholders and are not treated as monetary source values.
- Draft-line deletion removes all corresponding `money_scaled_values` rows inside the same transaction as the source-row deletion.
- Tests include revoked-session rejection, cross-branch rejection, audit-write failure rollback, sidecar persistence and sidecar cleanup.

This implementation is committed to `agent/05-purchasing`; acceptance remains conditional on successful Android and Windows CI and source review of the resulting head. This does not authorize financial posting, stock receipt, supplier balance mutation, payment, journals, or inventory movements. PR #11 remains Draft.


## 9. Immutable snapshot and one-time status transition — 2026-12-19

Agent 05 publishes the following read-only/guard API for the future Agent 06 orchestrator:

```dart
final snapshots = PurchasePostingSnapshotRepository();
final snapshot = await snapshots.loadPostablePurchaseSnapshot(
  txn, session, invoiceId,
);
// Agent 06 orchestrates inventory + finance with this same txn.
// After all posting writes succeed, still inside that txn:
await snapshots.markPurchasePostedInTransaction(
  txn, session, invoiceId, snapshot.snapshotHash, postingId,
);
```

### Snapshot guarantees
- The caller supplies the exact SQLite transaction and active `BranchSessionContext`; the service opens no transaction of its own.
- The header must still be a non-deleted DRAFT in the session branch. Supplier, currency, required warehouse, products and units must be active and valid in the same branch (shared products with `branch_id IS NULL` remain supported).
- Empty invoices, invalid dates, missing sidecar amounts, invalid quantities, changed conversion factors, line-total mismatches and signed-int64 overflow are rejected.
- Quantity, bonus, conversion, base quantity, unit cost, discount, line total and invoice totals are exposed as scale-10000 integers. The snapshot also carries line IDs, product/unit IDs, warehouse, supplier, currency, batch and expiry metadata.
- Invoice totals are recalculated from the immutable line data using BigInt; legacy Schema v8 REAL totals remain untouched and are not treated as authoritative.
- `snapshotHash` is SHA-256 of canonical JSON containing the validated header and every posting-relevant line field.

### Atomic transition and idempotency
- `markPurchasePostedInTransaction` revalidates the session and reloads the current snapshot within the same transaction.
- A hash mismatch rejects stale/tampered snapshots.
- The header changes conditionally from DRAFT to POSTED and a unique guard row records invoice ID, posting ID, snapshot hash, branch and timestamp.
- Unique invoice and posting IDs reject replay. The caller's outer transaction controls rollback: failure after this method removes both the guard and status transition when the outer transaction rolls back.
- This service deliberately does not append audit itself. The orchestrator must append the audit event in the same outer transaction, after completing inventory and finance operations.

### Tests added
- Exact scaled totals and immutable line collection.
- Tampered sidecar line total rejected.
- DRAFT→POSTED and duplicate posting rejection.
- Injected downstream failure proves status and guard rollback.
- Revoked session rejected.

### Activation gates remain
This contract does not provide a production purchase-posting orchestrator. Agent 04 must still publish and test exact scaled receipt cost/quantity, purchase-line-to-batch allocation and return semantics. Agent 06 must still publish the caller-transaction finance posting contract, account mapping, partial payment, reversal and idempotency rules. Full-schema tests must then prove invoice + stock + finance + audit rollback and replay behavior. Until those gates pass, the purchasing UI remains draft-only and no posting/receipt action may be exposed.
