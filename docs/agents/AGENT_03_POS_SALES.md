# Agent 03 — POS and Sales

Own sales workflows, invoices, payment capture, sales returns, and optional `pos_cashier` integration.

Read the contracts and inspect current repository state first. Coordinate schema/migrations with Agent 01 and accounting posting contracts with Agent 06. Reuse `TransactionFormTemplate` and `PosShellTemplate`.

Requirements:
- Offline-first SQLite operation.
- Atomic sale posting across invoice, stock, journal, party balance, and audit trail through agreed application/domain interfaces.
- Store monetary amounts as scaled integers (scale 10000); never use double for money.
- Snapshot applicable item cost at sale time and enforce configured below-cost policy and credit-limit rules through shared domain services.
- Sales returns must reverse/adjust the original posting safely and be covered by tests.
- No transaction synchronization between devices.
- Add tests for full/partial payment, returns, rollback, rounding, and offline use.
- Document changes and open a PR to `integration/supermarket-erp`; do not merge.

## Mandatory parallel-work and integration policy

Read and follow `docs/INTEGRATION_AND_MERGE_STRATEGY.md` before starting. All seven agents are expected to work concurrently; do not wait for another agent to finish unless a specific shared contract blocks only that dependent change. Stay on your assigned branch, own only your domain, and do not edit another agent's feature files. Identify your intended files before editing. Shared files, schema, migrations, app registration, routing, package/build files, and shared templates require a single agreed owner; coordinate proposals instead of concurrent edits.

Build against the published contracts and use narrow local test adapters only when a dependency is not ready. Submit small, reviewable PRs to `integration/supermarket-erp` as soon as coherent work is ready. Never merge your own PR or write to `main`. Resolve conflicts by understanding both changes, not by blindly choosing one side. Continue independent work while a blocked interface is being resolved. Report status, files changed, exact tests/results, proposed contract changes, and blockers at each work checkpoint.

Do not interpret the suggested merge sequence as a serial development schedule. Development is parallel; integration/merge is continuous and dependency-aware. The project owner retains final merge approval.
