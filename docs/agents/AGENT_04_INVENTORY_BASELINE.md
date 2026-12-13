# Agent 04 — Inventory baseline, implementation and integration status

Status: local-SQLite inventory service slice plus storage-location lifecycle committed. Android and Windows CI passed on run #340. The full inventory module is not yet complete; remaining integration gates are listed below.

## Current repository baseline

The integration branch now contains the Flutter/Dart application bootstrap, package manifest, schema v8 migration SQL, a widget smoke test, and CI workflow. Agent 04 synchronized its branch with the integration commit using a two-parent merge commit, preserving the Agent 04 baseline document. No Agent 01-owned file was edited.

- Runtime: Flutter/Dart, Android and Windows only.
- Database: one local SQLite database per device; local-first and offline capable.
- Schema baseline: `database/migrations/0001_initial_schema.sql`, schema version 8.
- Package dependencies already present: `sqflite`, `sqflite_common_ffi`, `uuid`.
- No transaction synchronization, PostgreSQL runtime, or active `local_device_transfer`.

## Existing schema objects used

The implementation reuses schema v8 tables only:

- `warehouses` — branch, code, name, sales-floor flag, soft-delete timestamp.
- `stock_batches` — product/warehouse batch, batch number, expiry, physical quantity and receipt date.
- `stock_movements` — append-only movement history vocabulary: PURCHASE, SALE, SALE_RETURN, PURCHASE_RETURN, UNPACK_OUT, UNPACK_IN, STOCKTAKE_ADJ, WRITE_OFF, TRANSFER_OUT, TRANSFER_IN, OPENING.
- `stocktakes` and `stocktake_items` — product-level stocktake header/count.
- `products` — product/branch validation.

No parallel inventory schema, table, column, index, or migration was introduced.

## Implemented slice

Owned file: `lib/features/inventory/data/inventory_repository.dart`

- Warehouse list/create/update and safe soft-deactivation (only when total on-hand batch quantity is zero).
- Warehouse/product balance aggregation from existing `stock_batches`.
- Atomic receipt into an existing or new batch with a corresponding stock movement.
- Atomic outbound FEFO allocation, warehouse-scoped and deterministic (expiry, receipt time, batch ID); expired batches are excluded by default for sale-like consumption.
- Negative stock rejection; if any batch movement or ledger insert fails, the SQLite transaction rolls back.
- Stocktake create/count/review/approve; creation verifies the warehouse belongs to the selected branch, count/approval validate product-to-warehouse scope, empty stocktakes cannot be approved, and approval snapshots system quantity, records variance, and posts adjustment movements in the same transaction. Re-approval is rejected by status guard.
- Same-branch internal warehouse transfer, represented by paired TRANSFER_OUT/TRANSFER_IN movements under one `doc_id`, with destination batch metadata preserved. Expired batches are included in physical stocktake/transfer handling so stock is not silently stranded.
- Movement history query and expiry-window query.\n- Storage-location list/create, product-location assignment/removal, and safe soft-deactivation (blocked while positive stock remains in the location).\n- Read-only batch-vs-movement reconciliation query, with warehouse/product filters and configurable tolerance.

Movement convention in this service: inbound movements use positive `qty_base`; outbound movements use negative `qty_base`; stocktake adjustments use signed quantity. Batch quantities remain nonnegative. This convention must be adopted by Agents 03/05/06 when integrating their posting workflows.

Owned test file: `test/features/inventory/inventory_repository_test.dart`

- Receipt then FEFO allocation and balance reconciliation.
- Insufficient stock rejection and rollback of partial FEFO picks.
- Paired warehouse transfer.
- Forced failure on TRANSFER_IN to verify the source decrement, destination batch, and transfer ledger all roll back.\n- Storage-location scope, assignment, soft-deactivation, and stock-presence guards.\n- Batch-vs-movement ledger mismatch detection and clean-ledger behavior.
- Stocktake variance approval and duplicate-approval rejection.
- Cross-branch stocktake warehouse rejection.

Tests use a small SQLite fixture matching the schema v8 columns used by the repository. They do not yet execute the full 150 KB schema migration.

## Important unfinished work and integration gates

1. **Agent 01 / database lifecycle and audit:** inject the official database handle/transaction contract and hash-chained AuditService. The repository accepts an existing `Database` and does not open a parallel connection, but inventory writes are not yet integrated with the official audit writer.
2. **Agent 06 / cost:** no weighted-average cost calculation or financial amount calculation is implemented here. Schema v8 stores `stock_batches.unit_cost` and `stock_movements.unit_cost` as REAL; the service does not calculate with them. Transfer copies the stored source batch cost as an opaque value. Purchase valuation, COGS snapshots, stocktake variance value, and write-off valuation must wait for the scaled-integer cost contract and safe storage decision.
3. **Agent 05 / purchasing:** purchase invoice/return posting adapter is not yet wired. Agent 05 must call the inventory transaction port so invoice, cost update, batch and movement commit/rollback together.
4. **Agent 03 / POS:** sale and sale-return posting adapter is not yet wired. The FEFO allocation primitive is available; sale invoice/payment/COGS remain owned by Agents 03/06.
5. **Disposal:** the stock movement vocabulary includes WRITE_OFF, but a complete disposal workflow must also create `write_offs` with correct warehouse/batch traceability and scaled cost valuation. The current v8 write-off row has no warehouse column and its unit_cost is REAL; no misleading zero-cost disposal document is created by this slice.
6. **UI and reports:** Arabic RTL warehouse, storage-location, stocktake, batch, expiry and movement screens are not yet connected to the app navigation. Query primitives exist, but no UI completion is claimed.
7. **Storage locations:** basic lifecycle and product assignment are implemented. Editing location metadata and dedicated location screens remain pending.
8. **Reconciliation:** a read-only mismatch query is available; no scheduled repair/reconciliation job or automatic stock correction is implemented.

## Tests and build evidence

Flutter CI run #340 (`49128411382`) completed successfully on the current inventory branch head: Android passed dependency resolution, Dart format, analyze, tests, and debug APK build; Windows passed dependency resolution, analyze, tests, and Windows build. The preceding run #339 (`49128406657`) passed Windows but failed Android at Dart formatting; the exact formatter changes were applied to both owned Dart files, and run #340 confirms the correction. No local Dart/Flutter SDK is available in this execution environment.

## Shared decisions requested

- Agent 01: publish database lifecycle/transaction and audit writer interfaces; confirm migration ownership.
- Agent 06: publish scaled-integer weighted-average/cost snapshot contract, zero-stock/rounding behavior, and the safe persistence path for schema v8 REAL unit-cost columns.
- Agents 03 and 05: confirm their sale/purchase transaction hooks and the expected movement sign convention.
- Agent 07: review the new test slice and check CI once the workflow completes.

No other agent's feature files, app navigation, package manifest, migration SQL, or shared database foundation were modified.


## Latest verification update — 2026-12-13

- Verified current branch `agent/04-inventory` against `integration/supermarket-erp`: 42 commits ahead, 0 behind; no integration merge was performed.
- CI run #340 (`49128411382`) is fully green on Android and Windows, including both platform builds.
- Temporary formatter diagnostic workflow was used to identify the exact Dart formatter changes and has been removed after the standard CI passed.
- PR #4 remains open and draft for maintainer review; it has not been merged.
- This CI result validates the current code/test/build state, but does not close the cross-agent audit, cost, purchasing/POS adapter, disposal, UI, or full-schema integration gates listed above.
