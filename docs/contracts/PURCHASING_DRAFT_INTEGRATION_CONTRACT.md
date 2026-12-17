# Purchasing Draft Integration Contract

Status: proposed by Agent 05; draft-only boundary is active on `agent/05-purchasing`.
Owner: Agent 05 — Purchasing.
Scope: supplier validation and purchase-invoice draft headers/lines only.
Related PR: [#11](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/pull/11).

## 1. Current persistence contract

- Header source: existing Schema v8 `purchase_invoices`, with `status = 'DRAFT'`.
- Draft-line source: additive `purchase_invoice_draft_items`, created with `CREATE TABLE IF NOT EXISTS`; it does not rewrite Schema v8.
- Every read/write is scoped by the validated branch session and explicit `branch_id` predicate on the header.
- Supplier must exist in the same branch, be active/not deleted, and have party type `SUPPLIER` or `BOTH`.
- Optional warehouse must belong to the same branch and not be deleted.
- Currency must exist and be active.
- Product must be active/not deleted and belong to the active branch or be a shared catalog product (`branch_id IS NULL`).
- Selected unit must belong to the selected product, match its unit name, and match the stored conversion factor. Base unit must match the product's base unit and factor 1.0000.
- Invoice/expiry dates are canonical calendar dates in `YYYY-MM-DD`; date-times and impossible calendar dates are rejected.
- Quantity and conversion factor must be positive; bonus quantity, unit cost and discount must be non-negative. Discount cannot exceed gross line amount.
- Money and quantity fields stored in draft lines are signed SQLite INTEGER values at scale 10,000. Line multiplication and aggregate totals use integer-safe/BigInt intermediates and reject signed-int64 overflow.
- Duplicate internal invoice numbers are rejected by the database unique constraint; the failed insert leaves no second draft.

## 2. Draft data exposed to other agents

The purchasing repositories expose:
- Header: `id`, `branchId`, `invoiceNo`, `supplierId`, `invoiceDate`, `currencyCode`, `supplierInvoiceNo?`, `warehouseId?`, `notes?`, and explicit `status = DRAFT`.
- Line: `id`, `invoiceId`, `productId`, `unitId?`, `unitName`, `quantityScaled`, `bonusQuantityScaled`, `conversionFactorScaled`, `unitCostScaled`, `discountAmountScaled`, `lineTotalScaled`, `batchNo?`, and `expiryDate?`.
- Draft line total is the sum of `lineTotalScaled` values; it is a draft preview only and is not written to legacy header totals or the v8 invoice-item table.

Consumers must revalidate the active branch session and load the header through `getById(branchId:, id:)`; do not trust an invoice ID or branch ID supplied only by UI state. Draft lines must be loaded through `list(branchId:, invoiceId:)`.

## 3. Agent hand-off boundaries

### Agent 01 — Foundation/security
- Owns migrations, shared database lifecycle, branch sessions, transaction runner, money sidecar and audit infrastructure.
- Agent 05 does not edit foundation-owned migration/schema/bootstrap files.
- When a later posting use case is approved, use the shared managed database and `DatabaseTransactionRunner`; do not open an independent production connection.

### Agent 04 — Inventory
- Agent 05 does not create batches, stock rows, stock movements, stock receipts, or update stock quantity/cost.
- A future explicit receipt operation must be an Agent 04-owned API that consumes an approved draft snapshot, validates branch/warehouse/product/unit data again, and writes stock/batch/movement/cost/audit atomically under the shared transaction contract.
- Draft creation or draft-line editing must never call that API.

### Agent 06 — Finance/treasury
- Agent 05 does not create journal entries, cash/payment rows, supplier ledger entries, or update supplier balances.
- A future posting operation must be an Agent 06-owned posting interface. It must accept the validated purchase document snapshot and explicit currency, apply the shared scaled-money store and audit runner in one SQLite transaction, and reject duplicate/replayed posting requests.
- No draft total may be interpreted as a posted payable or financial balance.

### Agent 07 — Reports/integration QA
- Draft listings may be reported as operational draft counts/line previews, clearly separated from posted purchase reports.
- Draft amounts must not be included in purchases expense, supplier balance, cash flow, inventory valuation, or posted financial reports.
- Do not recalculate journal or supplier balances from draft rows. Use Agent 06's approved read/query contract for posted financial reports.
- Add tests proving draft rows are excluded from posted reports and that draft totals agree with the source draft lines.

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
- Agent 04/06/07 future adapters are tested independently; no dependency is activated by draft save.

## 6. Contract change process

This is a proposal for cross-agent review, not permission to implement posting or receipt. Any future change to the hand-off payload or atomic transaction boundary must be agreed with the owning agent and recorded here before implementation. PR #11 remains Draft until review and integration gates are satisfied.
