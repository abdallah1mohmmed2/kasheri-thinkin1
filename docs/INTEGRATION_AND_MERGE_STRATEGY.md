# Parallel Development and Integration Strategy

Repository: `abdallah1mohmmed2/kasheri-thinkin1`
Integration branch: `integration/supermarket-erp`
Platforms: Android and Windows only; Flutter/Dart; local-first SQLite, one independent database per device.

## 1. Non-negotiable operating model

All seven agents work concurrently during the same development window. This is parallel development, not a sequence in which Agent 01 must finish before Agents 02–07 may start.

Each agent:
- Works only on its assigned feature branch and owned domain.
- May implement independently against the published contracts and existing schema.
- Must not edit another agent's owned feature files or commit directly to another agent's branch.
- Opens a pull request to `integration/supermarket-erp`; no agent merges its own PR.
- Reports blockers immediately with the exact contract/file/API needed. Do not wait silently for another agent.
- Integrates updates from the integration branch regularly using a normal merge/rebase workflow on its own branch; never force-push or rewrite shared history without explicit coordination.
- Must keep its branch buildable/testable as far as its scope permits and document any temporary dependency.

The existence of seven branches and seven instruction files does NOT mean seven autonomous agents have been launched. An authorized agent runner/operator must start one worker per branch concurrently.

## 2. Branch map and exclusive ownership

| Agent | Branch | Exclusive business ownership |
|---|---|---|
| 01 Foundation | `agent/01-foundation-security` | SQLite lifecycle, schema inventory/migrations coordination, shared kernel, module registry, settings, backup/restore |
| 02 Catalog | `agent/02-catalog` | Products, categories, units, barcodes, base catalog prices |
| 03 POS/Sales | `agent/03-pos-sales` | POS workflows, sales invoices, sale payments, sales returns |
| 04 Inventory | `agent/04-inventory` | Warehouses, stock, stocktakes, disposal, internal warehouse movements, expiry/FEFO |
| 05 Purchasing | `agent/05-purchasing` | Suppliers, purchase invoices, supplier returns, acquisition/landed cost |
| 06 Finance | `agent/06-finance-treasury` | Journals, balances, party ledger, cashboxes, vouchers, currencies, accounting rules |
| 07 Reports/QA | `agent/07-reports-integration-qa` | Reports, official PDFs, thermal printing, end-to-end QA and integration coordination |

Ownership is by domain, not permission to edit any file that seems convenient. Before implementation, each agent must inspect the actual repository tree and list its intended files in its work plan. If two agents need the same file, they must not edit it concurrently: agree on a single file owner, expose an interface/contract, or submit a narrowly scoped proposal for the owner to apply.

## 3. Parallel execution without blocking dependencies

- Publish shared contracts first: existing SQLite schema baseline, repository/service interfaces, monetary representation (scaled integer, scale 10000), transaction boundaries, module registration, navigation/template APIs, and naming conventions.
- Agents 02–06 can begin domain models, validation, tests, and UI independently while shared integration points are implemented behind agreed interfaces.
- Use small interfaces/adapters/fakes in the feature branch when an implementation owned by another agent is not ready. Clearly mark the adapter as test/local scaffolding and replace it through the agreed contract; do not create competing production implementations.
- Agent 01 owns the database foundation and migration coordination, but is not a serial gate for unrelated domain work. Feature agents may prepare migration proposals in their own PRs; Agent 01 reviews compatibility and coordinates the final migration sequence.
- Agent 03 coordinates sales posting interfaces with Agent 06; Agent 04 coordinates stock/cost interfaces with Agent 06; Agent 05 coordinates purchase/cost interfaces with Agents 04 and 06. Coordination means agreeing contracts, not sharing ownership or editing each other's files.
- Agent 07 prepares integration tests and report contracts continuously, not only after all feature work finishes.

## 4. Shared-file and schema collision rules

The following are controlled/shared surfaces: SQLite schema and migration registry; database bootstrap/connection setup; dependency injection/service registration; app routing/navigation registry; shared design tokens/templates; shared domain interfaces; build configuration and package manifests; CI workflows.

Rules:
1. Every shared-surface file has one named owner for the duration of a change.
2. Other agents submit a change proposal or PR and do not edit the same file concurrently.
3. Schema changes must be additive/versioned where possible, preserve the existing supplied schema, and include migration/rollback tests. Do not recreate the database or introduce a duplicate schema.
4. Do not convert every SQLite REAL column indiscriminately. Apply the approved scaled-integer policy to monetary values with documented domain-specific migration and rounding.
5. No transaction replication, sync outbox/workers, automatic cross-device merge, conflict resolution, or activation of `local_device_transfer`. Full database backup/restore is not synchronization.
6. If ownership or compatibility is unclear, stop only the conflicting change, continue independent work, and raise a concise decision request.

## 5. Continuous integration and merge train

PRs are submitted as soon as a coherent, reviewable vertical slice is ready; agents do not wait for all seven to finish.

For every PR:
- Target is `integration/supermarket-erp`, never `main`.
- Include scope, owned files, changed files, schema/migration impact, contracts used, tests run with exact results, known limitations, and any cross-agent dependency.
- Pass formatting, static analysis, unit tests, and relevant platform checks available in the repository.
- Receive review from Agent 07 for integration/QA and Agent 01 for shared database/schema surfaces. Domain owners review changes that alter their published interfaces.
- Resolve conflicts with semantic review. Never blindly choose "ours" or "theirs"; preserve both intended behaviors or return the decision to the affected domain owners.
- After merge, publish the new integration-branch head and ask affected branches to integrate it and rerun relevant tests.

The merge order is dependency-aware, not a work-start order. Parallel work continues while PRs are reviewed and merged. A reasonable initial integration sequence is Foundation contracts/schema baseline, Catalog, Inventory, Purchasing, POS/Sales, Finance, then Reports/QA; adjust based on actual dependencies and PR readiness. This sequence must never be interpreted as a requirement to wait before starting work.

## 6. Integration Manager / Agent 07 responsibilities

Agent 07 acts as the integration coordinator in addition to its reporting/QA scope:
- Maintain a PR/branch status board and dependency map.
- Detect overlapping file changes early and arrange single ownership.
- Review integration compatibility and run cross-module workflows.
- Coordinate conflict resolution with the affected agents; do not invent business decisions.
- Keep a list of accepted contracts, unresolved decisions, failing tests, and integration risks.
- Produce a release-readiness report with evidence.

Agent 07 does not take over other agents' implementation work and does not merge PRs. The repository owner retains final merge/release approval.

## 7. Required cadence and status format

Each agent posts a short update at the agreed checkpoint (at least once per work session):
- Status: not started / in progress / blocked / PR ready / changes requested / accepted.
- Completed deliverables.
- Files changed.
- Tests actually run and exact result.
- Contract or schema changes proposed.
- Blockers and the specific decision/help required.
- Next independently executable task.

A blocker on one shared interface must not stop unrelated work.

## 8. Definition of done

A feature is not complete merely because code was committed. It is complete when:
- Its PR is reviewed and merged into the integration branch by an authorized maintainer.
- Its tests pass and no unresolved integration conflict remains.
- Database changes preserve existing data and pass migration/integrity tests.
- Android and Windows scope is respected; Flutter Web is out of scope.
- Documentation and actual test evidence are included.
- Agent 07 records the integrated result and remaining release risks.

## 9. Explicit limits

This document defines work orchestration and integration policy. It does not itself start autonomous agents, execute builds/tests, or merge any PR. Starting seven simultaneous workers requires an available agent execution/orchestration facility and explicit worker assignment to the seven existing branches.
