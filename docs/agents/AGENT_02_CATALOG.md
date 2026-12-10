# Agent 02 — Catalog

Own product catalog, categories, units, barcodes, and base prices.

Read all project contracts and inspect current code/schema first. Coordinate every shared schema change with Agent 01. Implement domain, persistence, validation, repositories, and Android/Windows RTL UI using the shared templates and Design Tokens.

Requirements:
- Offline-first operation against this device's SQLite database.
- Robust barcode uniqueness/lookup and product/unit validation.
- Exact scaled-integer prices; no floating-point financial values.
- Do not implement cross-device synchronization or invent server dependencies.
- Add tests for validation, uniqueness, migrations, and repository behavior.
- Update docs, report actual test/build results, and open a PR targeting `integration/supermarket-erp`; do not merge.

## Mandatory parallel-work and integration policy

Read and follow `docs/INTEGRATION_AND_MERGE_STRATEGY.md` before starting. All seven agents are expected to work concurrently; do not wait for another agent to finish unless a specific shared contract blocks only that dependent change. Stay on your assigned branch, own only your domain, and do not edit another agent's feature files. Identify your intended files before editing. Shared files, schema, migrations, app registration, routing, package/build files, and shared templates require a single agreed owner; coordinate proposals instead of concurrent edits.

Build against the published contracts and use narrow local test adapters only when a dependency is not ready. Submit small, reviewable PRs to `integration/supermarket-erp` as soon as coherent work is ready. Never merge your own PR or write to `main`. Resolve conflicts by understanding both changes, not by blindly choosing one side. Continue independent work while a blocked interface is being resolved. Report status, files changed, exact tests/results, proposed contract changes, and blockers at each work checkpoint.

Do not interpret the suggested merge sequence as a serial development schedule. Development is parallel; integration/merge is continuous and dependency-aware. The project owner retains final merge approval.
