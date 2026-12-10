# Seven-Agent Work Plan

Repository: `abdallah1mohmmed2/kasheri-thinkin1`
Integration branch: `integration/supermarket-erp`
Targets: Android + Windows, Flutter/Dart, local-first SQLite.

## Parallel execution is mandatory

All seven agents work concurrently in the same development period. The work is not sequential: Agent 02–07 must not wait for Agent 01 to finish unrelated foundation tasks. Every agent works only on its dedicated branch and business domain. Shared contracts and files have explicit owners; no two agents may concurrently edit the same shared file.

Read `docs/INTEGRATION_AND_MERGE_STRATEGY.md` before starting. It is the controlling document for parallel execution, file ownership, coordination, PR gates, continuous integration, conflict resolution, and release readiness.

## Collaboration protocol

1. Read `README.md`, `docs/ARCHITECTURE_DECISIONS.md`, `docs/TEMPLATES_AND_MODULES_CONTRACT.md`, and `docs/INTEGRATION_AND_MERGE_STRATEGY.md` before work.
2. Inspect actual repository structure and existing code; report the real baseline before editing.
3. Work on the assigned dedicated branch based on the integration branch. Open PRs targeting `integration/supermarket-erp`; do not merge them.
4. Identify intended files and respect exclusive ownership below. Shared schema/migrations/contracts require coordination with Agent 01.
5. No agent may introduce cross-device transaction sync, automatic merge, conflict resolution, sync outbox/workers, or activate `local_device_transfer`.
6. Add tests and update docs. Report exact commands and observed outcomes; never invent results.
7. No production database writes or destructive migrations.
8. Continue independently when another agent is blocked; raise only the exact shared dependency and use agreed interfaces/test adapters meanwhile.
9. Submit small reviewable PRs as soon as coherent slices are ready. Do not wait for all seven agents before integration begins.

## Branches and ownership

| Agent | Branch | Exclusive ownership |
|---|---|---|
| 01 Foundation/security | `agent/01-foundation-security` | Existing SQLite integration, lifecycle/migrations coordination, kernel, module registry, settings, backup/restore |
| 02 Catalog | `agent/02-catalog` | Products, categories, units, barcodes, base prices |
| 03 POS/sales | `agent/03-pos-sales` | POS, sales invoices, sale payments, sales returns |
| 04 Inventory | `agent/04-inventory` | Warehouses, stock, stocktakes, disposal, internal stock movements, expiry/FEFO |
| 05 Purchasing | `agent/05-purchasing` | Suppliers, purchase invoices, supplier returns, acquisition/landed cost |
| 06 Finance/treasury | `agent/06-finance-treasury` | Accounting engine, journals, balances, party ledger, cashboxes, vouchers, currencies |
| 07 Reports/integration/QA | `agent/07-reports-integration-qa` | Reports, official PDFs, thermal printing, end-to-end QA, integration coordination |

Ownership is by business domain, not permission to edit any file. Each agent must inspect the real tree and list intended files in its work plan. If multiple agents need one file, nominate one owner and coordinate an interface/proposal; never edit it concurrently.

## Coordination dependencies (not serial start gates)

- Agent 01 publishes schema/database and shared foundation contracts; it does not block unrelated domain work.
- Agents 02–06 may start domain models, validation, UI, and tests against approved contracts in parallel.
- Agent 03 coordinates sales posting interfaces with Agent 06.
- Agent 04 coordinates stock/cost interfaces with Agent 06.
- Agent 05 coordinates purchase/cost interfaces with Agents 04 and 06.
- Agent 07 maintains the integration status/dependency map and prepares end-to-end tests continuously.
- If a contract is missing, raise a specific request, use a clearly isolated test adapter where reasonable, and continue independent tasks.

## Continuous integration and merge gates

- PR target is `integration/supermarket-erp`, never `main`.
- PRs are submitted incrementally when coherent, not all at the end.
- Every PR lists owned/touched files, schema/migration impact, contracts used, exact tests and results, limitations, and cross-agent dependencies.
- Agent 07 reviews integration/QA; Agent 01 reviews shared database/schema/migration surfaces; affected domain owners review changes to their interfaces.
- Conflicts must be resolved semantically with affected owners. Never blindly select one side.
- After each accepted merge, affected agents integrate the updated integration branch on their own branches and rerun relevant tests.
- The suggested dependency-aware merge sequence is not a development sequence. All seven agents continue working in parallel.
- Project owner retains final merge/release approval. No agent merges its own PR or writes directly to `main`.

## Required status report

At each work checkpoint: status; completed deliverables; files changed; tests actually run and exact outcomes; proposed schema/contract changes; blockers and specific decision needed; next independent task.

## Prohibited product changes

No transaction replication, operational sync queue/workers, automatic cross-device merge, conflict resolution, or active `local_device_transfer`. Full database backup/restore is not synchronization. Preserve the existing SQLite schema and follow its compatibility/migration instructions.

## Mandatory parallel-work and integration policy

Read and follow `docs/INTEGRATION_AND_MERGE_STRATEGY.md` before starting. All seven agents are expected to work concurrently; do not wait for another agent to finish unless a specific shared contract blocks only that dependent change. Stay on your assigned branch, own only your domain, and do not edit another agent's feature files. Identify your intended files before editing. Shared files, schema, migrations, app registration, routing, package/build files, and shared templates require a single agreed owner; coordinate proposals instead of concurrent edits.

Build against the published contracts and use narrow local test adapters only when a dependency is not ready. Submit small, reviewable PRs to `integration/supermarket-erp` as soon as coherent work is ready. Never merge your own PR or write to `main`. Resolve conflicts by understanding both changes, not by blindly choosing one side. Continue independent work while a blocked interface is being resolved. Report status, files changed, exact tests/results, proposed contract changes, and blockers at each work checkpoint.

Do not interpret the suggested merge sequence as a serial development schedule. Development is parallel; integration/merge is continuous and dependency-aware. The project owner retains final merge approval.
