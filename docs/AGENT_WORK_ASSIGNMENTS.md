# Seven-Agent Work Plan

Repository: `abdallah1mohmmed2/kasheri-thinkin1`
Integration branch: `integration/supermarket-erp`
Targets: Android + Windows, Flutter/Dart, local-first SQLite.

## Collaboration protocol
1. Read `README.md`, `docs/ARCHITECTURE_DECISIONS.md`, and `docs/TEMPLATES_AND_MODULES_CONTRACT.md` before work.
2. Inspect actual repository structure and existing code; report the real baseline before editing.
3. Work on a dedicated feature branch based on the integration branch. Open a PR targeting `integration/supermarket-erp`; do not merge it.
4. Respect ownership below. Shared schema/migrations/contracts require coordination with Agent 01.
5. No agent may introduce cross-device transaction sync, automatic merge, conflict resolution, sync outbox, or activate `local_device_transfer`.
6. Add tests and update docs. Report exact commands and observed outcomes; never invent results.
7. No production database writes or destructive migrations.

## Ownership
1. Agent 01 — Foundation/security: app architecture, SQLite lifecycle/migrations, shared contracts, module registry, settings, backup/restore foundation.
2. Agent 02 — Catalog: products, categories, units, barcodes, base prices.
3. Agent 03 — POS/sales: sales, invoices, payments, returns, optional POS module integration.
4. Agent 04 — Inventory: warehouses, stock, counts, disposal, internal stock movements, expiry/FEFO optional module integration.
5. Agent 05 — Purchasing: suppliers, purchase invoices, supplier returns, landed/acquisition cost.
6. Agent 06 — Finance/treasury: accounting engine, journals, balances, «له/عليه», cashboxes, vouchers, currencies.
7. Agent 07 — Reports/integration/QA: reports, official PDFs, thermal printing, cross-feature integration, QA.

## Merge gates
- PR must identify touched files and migrations.
- Required tests must pass locally/CI; failures are documented, not hidden.
- Agent 01 reviews shared contracts/schema changes; Agent 07 performs integration review.
- Project owner approves merge. No direct merge to main.
