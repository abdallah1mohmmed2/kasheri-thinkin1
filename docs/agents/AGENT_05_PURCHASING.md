# Agent 05 — Purchasing

Own suppliers, purchase invoices, supplier returns, and acquisition-cost workflows.

Read contracts and inspect current code first. Coordinate schema/migrations with Agent 01 and posting/costing interfaces with Agent 06.

Requirements:
- Offline-first SQLite operation.
- Purchase posting must atomically update supplier balance, inventory quantity/cost, journal, and audit records through agreed interfaces.
- Use scaled integers for money (scale 10000); no double financial math.
- Weighted-average cost must use integer-safe intermediate calculations and explicit rounding. Coordinate treatment of freight/other landed costs, supplier returns, negative stock, and zero quantities.
- Reuse shared transaction templates and RTL Design Tokens.
- Add tests for purchase posting, partial payments, supplier returns, cost allocation, rollback, and offline operation.
- Document changes and open a PR to `integration/supermarket-erp`; do not merge.

## Mandatory parallel-work and integration policy

Read and follow `docs/INTEGRATION_AND_MERGE_STRATEGY.md` before starting. All seven agents are expected to work concurrently; do not wait for another agent to finish unless a specific shared contract blocks only that dependent change. Stay on your assigned branch, own only your domain, and do not edit another agent's feature files. Identify your intended files before editing. Shared files, schema, migrations, app registration, routing, package/build files, and shared templates require a single agreed owner; coordinate proposals instead of concurrent edits.

Build against the published contracts and use narrow local test adapters only when a dependency is not ready. Submit small, reviewable PRs to `integration/supermarket-erp` as soon as coherent work is ready. Never merge your own PR or write to `main`. Resolve conflicts by understanding both changes, not by blindly choosing one side. Continue independent work while a blocked interface is being resolved. Report status, files changed, exact tests/results, proposed contract changes, and blockers at each work checkpoint.

Do not interpret the suggested merge sequence as a serial development schedule. Development is parallel; integration/merge is continuous and dependency-aware. The project owner retains final merge approval.
