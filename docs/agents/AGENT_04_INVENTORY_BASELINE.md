# Agent 04 — Inventory baseline and implementation contract

Status: baseline inspection complete; production implementation blocked by the repository baseline, not by another agent's completion.

## Repository evidence

- The integration branch currently contains project documentation only: `README.md` and `docs/*.md`. It has no `lib/`, `app/`, `test/`, `pubspec.yaml`, SQLite bootstrap, repository layer, or application code.
- The assigned branch `agent/04-inventory` exists, but its current tree is also documentation-only.
- The supplied schema is `supermarket_erp_sqlite_schema_repaired(1).sql`, schema version 8, supplied outside the Git repository. It must be treated as the existing database baseline; Agent 01 owns its integration and migration registry.
- The approved runtime is Flutter/Dart on Android and Windows, with one independent SQLite database per device. No operational cross-device sync is in scope. `local_device_transfer` remains deferred and disabled.

## Existing inventory schema inventory

The supplied schema already defines these relevant objects:

| Object | Existing responsibility | Notes |
|---|---|---|
| `warehouses` | Branch warehouse master | `branch_id`, code, name, sales-floor flag |
| `storage_locations` | Aisle/shelf/label | Belongs to a warehouse |
| `product_locations` | Product-to-location mapping | Composite primary key |
| `stock_batches` | Product/warehouse batch | Batch number, expiry, `qty_base REAL`, `unit_cost REAL`, receipt date |
| `stock_movements` | Inventory movement ledger | Includes PURCHASE, SALE, returns, unpack, stocktake adjustment, write-off, transfer in/out, opening |
| `stocktakes` | Stocktake header | COUNTING/REVIEW/APPROVED/CANCELLED; optional warehouse |
| `stocktake_items` | Product count | Counted/system/difference quantities and value; no batch-level count |
| `write_offs` | Disposal document | Product, optional batch, quantity, cost, reason; no explicit warehouse column |
| `unpack_events` | Unit conversion history | Records package-to-base-unit conversion |
| `purchase_invoice_items` | Receipt source | Batch number/expiry and received base quantity |
| `purchase_return_items` | Supplier-return source | Product, optional batch, base quantity and unit cost |

## Verified gaps and compatibility risks

1. There is no transfer header/detail document in the supplied schema. The movement enum already has `TRANSFER_OUT` and `TRANSFER_IN`, so internal transfer can be represented by paired movements under one document ID, but a transfer document contract and constraints are still needed.
2. `stock_movements.warehouse_id` is nullable. A posted stock-affecting movement should be warehouse-specific except where an explicitly documented opening/legacy case applies.
3. `write_offs` has no `warehouse_id`; when `batch_id` is null, its source warehouse cannot be reliably determined.
4. Stocktake items are product-level rather than batch-level. The stocktake header may omit a warehouse. Blind count is supported by the header flag, but approval must snapshot system quantity and calculate variance inside one transaction.
5. Quantity fields and inventory unit costs are declared as SQLite REAL. Inventory quantity needs an agreed exact representation and conversion policy; unit cost is financial and must use the accepted scaled-integer money policy before any financial calculation.
6. Existing `stock_movements` is a ledger with no evident transfer-document foreign key. Reversals should be compensating movements; historical posted movements must not be edited or deleted.
7. FEFO index is `(product_id, expiry_date)` for positive batch quantities. Consumption must additionally scope by warehouse, exclude expired/empty batches according to the agreed policy, and use deterministic tie-breakers (expiry date, received_at, id).

No schema object is being added, dropped, renamed, or altered by this baseline document.

## Proposed Agent 04 application contracts

These are proposals for coordination; they do not assume new production APIs already exist.

- `InventoryRepository`: read warehouse/product/batch balances and movement history using the existing SQLite connection supplied by Agent 01.
- `StockPostingPort`: post a typed movement within a caller-owned SQLite transaction; validate warehouse/product/batch ownership; append an immutable movement; update batch quantity atomically.
- `StockCostPort` (Agent 06): obtain the current weighted-average unit cost and request a cost-layer update for a positive receipt. Money is represented as scaled integers (scale 10000); no `double` arithmetic.
- `ReceiptPort` (Agent 05): post purchase receipt quantity and batch metadata in the same local database transaction; do not create a sync event.
- `SaleStockPort` (Agent 03): consume requested base quantity using FEFO within the selected warehouse and return the exact batch allocations and cost snapshot inside the sale transaction.
- `StocktakeService`: create/count/review/approve/cancel; approval writes only the net difference as compensating movement(s), with audit record, atomically.
- `DisposalService`: validate available batch/warehouse quantity; post write-off document, stock movement, cost snapshot and audit record atomically.
- `WarehouseTransferService`: validate source/destination differ and both belong to the same local branch/device database; post paired transfer-out/in movements with a shared document ID atomically. This is not cross-device transfer.

## Decisions required from shared owners

### Agent 01 — SQLite/schema owner
- Confirm which exact supplied schema artifact/version is the migration baseline and publish the SQLite connection/transaction API.
- Agree how inventory migrations are proposed and reviewed; Agent 04 will not edit the shared migration registry or schema directly.
- Decide the non-destructive path for existing REAL quantity/unit-cost columns and the missing transfer/disposal warehouse relationships.

### Agent 06 — costing/accounting owner
- Confirm weighted-average storage and API contract using scaled integers (scale 10000).
- Decide policy for outbound movement that would produce negative stock: default recommendation is reject atomically; no silent negative batches.
- Decide return valuation: sale returns restore original cost snapshot only when returned goods are restockable; supplier returns remove quantity at current applicable weighted-average cost unless the original receipt layer is explicitly tracked.
- Define zero-stock behavior: retain the last average cost as informational only, but do not use it as a divisor; first positive receipt establishes the new average.
- Confirm integer-safe rounding rule for weighted-average calculations and disposal/write-off cost posting.

### Agent 03 / Agent 05
- Agree on sale FEFO allocation and purchase receipt/return posting signatures. Agent 04 owns stock mutation; Agents 03/05 retain ownership of their invoice workflows.

## Implementation sequence after shared interfaces are published

1. Build repository/domain services around the existing tables without a second schema.
2. Add transaction-level unit tests for receipt, sale consumption, return, stocktake approval, disposal, and paired warehouse transfer.
3. Add rollback tests by forcing a late write failure and verifying documents, movements, batch quantities, cost updates, and audit rows all roll back.
4. Add FEFO tests for expiry ordering, ties, warehouse isolation, expired batches, partial batch allocation, and insufficient stock.
5. Add reconciliation that compares batch quantities with movement-derived balances and reports discrepancies without silently rewriting history.
6. Add Arabic RTL Android/Windows screens only after the shared UI templates and module registry are available. Expiry alerts must be gated by `expiry_alerts`.

## Current test status

No Dart/Flutter test or build can be run from the current Git repository because no package manifest, source tree, or test harness exists in either the integration branch or assigned branch. The supplied SQL has not been modified or executed as part of this documentation-only change. No production feature or test success is claimed.

## Files and ownership

This document is owned by Agent 04. Shared schema, migration registry, database bootstrap, package/build files, shared templates, and other agents' feature files are intentionally untouched.
