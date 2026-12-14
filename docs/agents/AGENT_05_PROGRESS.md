# Agent 05 — Purchasing Progress

Updated: 2026-12-13

## Foundation synchronization
- Working branch: `agent/05-purchasing`.
- Integration base: `integration/supermarket-erp`.
- Synchronized by fast-forward to `10119c0b2ca656890fed1a0cfcd50c39ae08d5fa`.
- The required Flutter foundation files and Schema v8 migration are present on the synchronized base.
- No Android/Windows runner directories are committed; CI generates them through `scripts/bootstrap_platforms.sh`.
- No Schema v8 replacement or project regeneration was performed.

## Implemented in this branch
- `lib/features/purchasing/data/supplier_repository.dart`
  - Supplier records reuse the existing `parties` table and its SUPPLIER party type.
  - Reads and writes are scoped by branch.
  - Supports create, get, search/list, update, and soft deactivation.
  - Validates required branch/name and non-negative payment terms.
  - Does not calculate or write financial balances.
- `test/features/purchasing/supplier_repository_test.dart`
  - Covers create/read, branch isolation, search, active filtering, soft deactivation, and validation.
- `lib/features/purchasing/data/purchase_invoice_draft_repository.dart`
  - Creates purchase invoice draft headers with status `DRAFT`, and supports validated editing plus soft deletion while the header remains a draft.
  - Validates active supplier eligibility (`SUPPLIER` or `BOTH`), same-branch ownership, currency, date, and optional warehouse.
  - Lists, searches, and retrieves drafts with branch scoping; deleted drafts are excluded from normal reads.
  - Does not create invoice item rows, payments, journal entries, stock batches/movements, or supplier balances.
- `test/features/purchasing/purchase_invoice_draft_repository_test.dart`
  - Covers draft creation without posting, supplier validation, branch isolation, warehouse/currency/date validation, search, and duplicate invoice numbers.
- `lib/features/purchasing/data/purchase_invoice_draft_items_repository.dart`
  - Adds an isolated `purchase_invoice_draft_items` table lazily with `CREATE TABLE IF NOT EXISTS`; Schema v8 migration remains unchanged.
  - Stores quantity, bonus quantity, unit conversion, unit cost, discount and line total as SQLite INTEGER values scaled by 10,000.
  - Supports adding, editing, removing, listing and totaling draft lines.
  - Validates that the invoice is still a DRAFT in the requested branch; product is active and belongs to that branch or is a shared catalog product; optional unit belongs to that product; and quantity/cost/discount/expiry inputs are valid.
  - Uses integer/BigInt arithmetic for line totals. It does not write to `purchase_invoice_items`, invoice REAL totals, supplier balances, journals, cash, batches or stock movements.
- `test/features/purchasing/purchase_invoice_draft_items_repository_test.dart`
  - Covers scaled integer totals, shared and branch products, branch/status isolation, invalid units/values, update and removal.

## Draft item storage and deliberate scope
Schema v8 remains at version 8. Draft line data is stored in a separate lazily-created local table using scaled INTEGER values (scale 10000), so item drafts can be edited without placing money in the legacy REAL-valued invoice-item table. The line total is calculated with integer arithmetic and is exposed as a draft-only total; it is not copied into the legacy invoice header totals.

## Shared-contract blocker and deliberate scope
Schema v8 currently stores monetary fields in `REAL` in purchase invoices/items, supplier returns, vouchers, cash accounts, and journal lines. The shared templates and Agent 05/06 contracts require scaled-integer money (scale 10000).

The draft repository intentionally stores only a header. Item valuation and item persistence are not implemented until an approved additive schema/contract supports scaled-integer money. No financial posting, payment allocation, accounting entries, inventory receipt/return, or acquisition-cost calculation is performed.

Coordination issue: https://github.com/abdallah1mohmmed2/kasheri-thinkin1/issues/10

## Verification
- Flutter CI run #219 (run ID `49014725980`) on commit `e052983aa74a1d94f2ad5d38ce081e980692b50d` completed successfully for the earlier supplier-only slice.
- CI run #599 (run ID `49159618615`) exposed a Dart formatting failure in the two new draft files. Windows analysis and tests passed; the Windows build was still running at the time of inspection. Android analysis/tests/build were skipped after formatting failed.
- The two files have now been formatted and committed; a fresh CI run is required to verify both platforms.
- CI run #626 (run ID `49160725719`) completed successfully for Android and Windows on the header-only commit `334b7230be9edc77862924b46292c94a9c444ead`.
- CI run #798 (run ID `49383374969`) caught formatting differences in the new draft-item repository and test; Android stopped at the formatting gate before analysis/tests/build. The canonical Dart formatter output was applied to the repository and tests.
- CI run #820 (run ID `49384438848`) completed successfully for both Android and Windows: dependency resolution, analysis, all Flutter tests, APK build and Windows build passed on the implementation before the formatting-only follow-up commits.
- CI run #823 (run ID `49385672807`) is the strict pull-request verification on the latest formatted branch head; its Android format gate and both platform builds are pending completion.
- Draft header and line persistence are implemented; no UI flow, posting, payment, accounting, or stock receipt is claimed by this repository slice.
