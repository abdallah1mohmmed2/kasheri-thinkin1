# Agent 02 — Catalog schema baseline and migration proposal

**Owner:** Agent 02 — Catalog Management  
**Feature branch:** `agent/02-catalog`  
**Integration branch:** `integration/supermarket-erp`  
**Status:** schema audit complete; catalog vertical slice now implemented; Foundation monetary migration contract pending  
**Reference:** approved Library artifact `supermarket_erp_sqlite_schema_repaired.sql`, version 1, 2,123 lines

## 1. Repository inspection

At the initial audit checkpoint, the integration branch contained project policy and architecture documentation but no Flutter package manifest or Dart application source. The Agent 02 branch was documentation-only at that point. This historical finding is retained to explain why the first PR commit contained only a schema proposal.

**Current repository update (2026-12-11):** the integration branch now contains a Flutter scaffold, `pubspec.yaml`, and `database/migrations/0001_initial_schema.sql`. Agent 01's branch now preserves the canonical v8 source at `database/schema/supermarket_erp_sqlite_schema_v8.sql` and documents `PRAGMA user_version=8`. Agent 02 has since added catalog models, validation, SQLite repository/service, RTL screens, and tests on its own branch. See `IMPLEMENTATION_STATUS.md` for the current implementation and verification status.

## 2. Approved existing catalog schema

The owner approved the existing SQLite schema artifact in the ChatGPT Library as the catalog reference. The existing tables to reuse are:

| Table | Existing responsibility |
|---|---|
| `product_categories` | Hierarchical product categories via `parent_id` |
| `products` | Operational product identity, code, name, category, base unit, stock thresholds, expiry/scale flags, catalog identity |
| `product_units_barcodes` | Product unit conversion, per-unit barcode, retail/wholesale/purchase prices, base/default-sale unit flags |
| `central_reference_catalog` | Catalog identity/description metadata; no prices or stock |
| `central_catalog_units` | Reference-catalog unit names, conversion factors and optional barcode |

Relevant source ranges in the approved file:
- Lines 166–203: central catalog identity and reference units.
- Lines 204–260: product categories, operational products, product units/barcodes and their indexes.

**Do not create replacement catalog tables or a second database.** Agent 01's current branch identifies `database/schema/supermarket_erp_sqlite_schema_v8.sql` as the canonical source and confirms schema version 8. This Foundation-owned file is not yet on the integration branch; Agent 02 will not copy or modify the shared schema file.

## 3. Catalog monetary columns requiring scaled integers

Scale is exactly **10,000 integer units per currency unit**.

| Existing column | Domain | Proposed representation |
|---|---|---|
| `products.avg_cost REAL` | Monetary average cost | INTEGER scaled by 10,000 |
| `product_units_barcodes.retail_price REAL` | Monetary retail price | INTEGER scaled by 10,000 |
| `product_units_barcodes.wholesale_price REAL` | Monetary wholesale price | INTEGER scaled by 10,000 |
| `product_units_barcodes.purchase_price REAL` | Monetary purchase price | INTEGER scaled by 10,000 |

Column naming (for example, `*_scaled` versus retaining the existing name with INTEGER storage) is intentionally pending Agent 01's shared convention. Do not write a migration until the Foundation migration registry, version, transaction, rollback and conversion/rounding contracts are confirmed.

### Migration safety requirements

1. Preserve existing user data and use an additive/versioned migration.
2. Before conversion, inspect all existing monetary values and identify values that cannot be represented exactly at four decimal places.
3. Define one deterministic conversion/rounding rule and test boundary cases.
4. Keep a reversible backup/old-value path until row counts, nullability, non-negative checks and converted values are validated.
5. Run migration and rollback tests against a copy of the existing database; do not overwrite the user's production database.
6. No blanket REAL-to-INTEGER conversion.

## 4. REAL columns that are not money

Do not convert these to monetary integers:
- `product_units_barcodes.conversion_factor` and `central_catalog_units.conversion_factor`: unit ratios.
- `products.stock_base_qty`, `min_stock_qty`, `max_stock_qty`: quantities.
- `products.target_margin_percent`: percentage/rate.

Other domains' monetary fields (sales, returns, inventory movement, purchasing, price history and finance) remain with their domain owners and must not be changed by Agent 02.

## 5. Catalog behavior contract to implement

Once the Flutter package and shared contracts are available, Agent 02 will implement against the existing schema:

- Product create/update/archive with unique product code and validated required name.
- Category hierarchy with parent validation and cycle prevention.
- Product units and positive conversion factors, exactly one active base unit per product.
- Barcode lookup and duplicate prevention across active unit-barcode rows; normalize and validate digit-only barcodes before insert.
- Per-unit retail/wholesale/purchase price persistence using scaled integers only.
- Search/filter/sort with parameterized SQL and stable pagination.
- Import/export with row-level validation and an all-or-nothing import transaction (or an explicit preview/error report before commit).
- Optional image handling only if an existing local attachment/storage contract is available.
- Arabic RTL Android and Windows UI, using shared templates/design tokens rather than inventing replacements.
- Fully offline operation using the existing local SQLite database; no device-to-device sync.

## 6. Cross-agent coordination

Issue opened for Agent 01:
https://github.com/abdallah1mohmmed2/kasheri-thinkin1/issues/2

Requested from Foundation:
- Canonical checked-in schema file path and current schema version.
- Confirmation of monetary integer column naming.
- Migration registry/API and transaction/rollback contract.
- Shared SQLite connection/repository and error-handling interfaces.
- Confirmation of which migration file(s) Foundation will own and how Agent 02 submits catalog-only migration SQL/tests without editing shared files.

Agent 02 will continue independent catalog domain/UI work when a Dart package and stable interface surfaces exist. This document does not claim that application code or tests have been implemented.
