# Agent 06 — Finance and Treasury

Own the accounting engine, journals, account balances, party ledger presentation, cashboxes, vouchers, and currency handling.

Read the contracts and inspect current code first. Coordinate shared schema/migrations with Agent 01 and posting interfaces with Agents 03–05.

Mandatory rules:
- Internal double-entry journals must balance; user-facing UI/reports/PDFs display «له/عليه» only and do not expose debit/credit terminology.
- `account_balances.le_minus_alayh_scaled`: positive = له, negative = عليه, zero = settled.
- Money uses scaled integers with scale 10000. No double for financial calculations. Define rounding and currency precision explicitly.
- Enforce atomic SQLite posting/edit/soft-delete across journal, stock where relevant, balances, and audit.
- Implement/test `recalculateAllAccountBalances()` and coordinate `recalculateWarehouseStock()` with Agent 04.
- Enforce credit limits and authorized override audit records.
- Weighted-average cost uses integer-safe calculations; agree edge cases with Agents 04–05.
- Add invariants, property/rounding tests, rollback tests, and reconciliation tests.
- Update docs and open a PR to `integration/supermarket-erp`; do not merge.

## Mandatory parallel-work and integration policy

Read and follow `docs/INTEGRATION_AND_MERGE_STRATEGY.md` before starting. All seven agents are expected to work concurrently; do not wait for another agent to finish unless a specific shared contract blocks only that dependent change. Stay on your assigned branch, own only your domain, and do not edit another agent's feature files. Identify your intended files before editing. Shared files, schema, migrations, app registration, routing, package/build files, and shared templates require a single agreed owner; coordinate proposals instead of concurrent edits.

Build against the published contracts and use narrow local test adapters only when a dependency is not ready. Submit small, reviewable PRs to `integration/supermarket-erp` as soon as coherent work is ready. Never merge your own PR or write to `main`. Resolve conflicts by understanding both changes, not by blindly choosing one side. Continue independent work while a blocked interface is being resolved. Report status, files changed, exact tests/results, proposed contract changes, and blockers at each work checkpoint.

Do not interpret the suggested merge sequence as a serial development schedule. Development is parallel; integration/merge is continuous and dependency-aware. The project owner retains final merge approval.
