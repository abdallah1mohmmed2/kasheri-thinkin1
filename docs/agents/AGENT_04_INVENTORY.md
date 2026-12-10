# Agent 04 — Inventory

Own warehouses, stock balances, stocktakes, disposal, internal stock movements, and optional expiry/FEFO behavior.

Read project contracts and inspect existing code first. Coordinate schema/migrations with Agent 01 and stock-cost/journal interfaces with Agent 06.

Requirements:
- Device-local SQLite only; offline-first.
- Atomic stock movements and audit records.
- Weighted-average costing integration; integer-safe arithmetic and documented rounding. Define behavior for returns, negative stock, and zero quantity with Agent 06 before coding.
- Expiry alerts/FEFO are gated by the `expiry_alerts` module.
- Do not implement cross-device transfer/synchronization; `local_device_transfer` remains deferred and disabled. Internal warehouse movements within the same device database are distinct and may be implemented.
- Add tests for stocktake, disposal, internal movement, rollback, costing edge cases, and offline behavior.
- Update docs and open a PR to `integration/supermarket-erp`; do not merge.

## Mandatory parallel-work and integration policy

Read and follow `docs/INTEGRATION_AND_MERGE_STRATEGY.md` before starting. All seven agents are expected to work concurrently; do not wait for another agent to finish unless a specific shared contract blocks only that dependent change. Stay on your assigned branch, own only your domain, and do not edit another agent's feature files. Identify your intended files before editing. Shared files, schema, migrations, app registration, routing, package/build files, and shared templates require a single agreed owner; coordinate proposals instead of concurrent edits.

Build against the published contracts and use narrow local test adapters only when a dependency is not ready. Submit small, reviewable PRs to `integration/supermarket-erp` as soon as coherent work is ready. Never merge your own PR or write to `main`. Resolve conflicts by understanding both changes, not by blindly choosing one side. Continue independent work while a blocked interface is being resolved. Report status, files changed, exact tests/results, proposed contract changes, and blockers at each work checkpoint.

Do not interpret the suggested merge sequence as a serial development schedule. Development is parallel; integration/merge is continuous and dependency-aware. The project owner retains final merge approval.
