# Agent 04 — Shared Foundation Adoption Audit

Audit target: `agent/04-inventory` at `55610e050bc226a7b6b8cd93eb1eaaab67cd2383`
PR: #4 → `integration/supermarket-erp`
Audit date: 2026-12-15

## Decision

**CI and Git ancestry are green; feature acceptance is not yet complete. Keep PR #4 in Draft.**

The branch is synchronized with the integration head (0 commits behind), GitHub reports `mergeable=true`, and Flutter CI has passed on Android and Windows. These facts prove mergeability and build/test health, not adoption of the shared database, money, session, and audit contracts.

## Verified implementation facts

- Inventory reuses the schema-v8 tables `warehouses`, `stock_batches`, `stock_movements`, `stocktakes`, and `stocktake_items`.
- The repository receives an injected `Database` and does not create a second production connection.
- Purchase receipt and sale deduction expose caller-owned `Transaction` hooks and have commit/rollback tests.
- FEFO, negative-stock protection, stocktake, transfer, reconciliation, and canonical-schema integration tests exist.
- The migration v9 allowlist includes `stock_batches.unit_cost`, `stock_movements.unit_cost`, and `stocktake_items.difference_value`.

## Blocking adoption gaps

### 1. Session validation and atomic audit are not wired

`InventoryRepository` currently starts transactions directly with `database.transaction` and performs direct `database.insert/update` operations. It does not receive a `BranchSessionContext` or use `DatabaseTransactionRunner.run`.

Consequences:
- Inventory business mutations are not validated against an active user/branch membership and device-bound session.
- No chained audit event is appended atomically with inventory mutations.
- Existing rollback tests prove SQLite business rollback, but do not prove audit append failure rolls back the inventory mutation.

Required closure:
- Route each user/branch-scoped command through `DatabaseTransactionRunner` using a validated session context.
- Keep all repository SQL on the runner-provided transaction.
- Add tests for invalid/revoked session rejection and forced audit append failure with complete business rollback.
- Keep explicitly non-user/system operations separately identified and reviewed; do not invent a fake user/session for tests.

### 2. Inventory monetary values are not adopted

The repository does not import or call `ScaledMoneyStore` / `ScaledMoneyCodec`. New batches write `unit_cost: 0`; stock movements do not persist a scaled unit cost; stocktake approval does not populate `difference_value`; transfer copies the legacy REAL `unit_cost` value directly.

Consequences:
- The v9 sidecar is not updated/read by inventory operations.
- Transfer cost continuity currently depends on the legacy REAL column.
- A zero placeholder is not a valid valuation and must not be presented as an actual cost.

Required closure:
- Agree with Agent 06 on the exact inventory cost/valuation ownership and rounding/zero-cost semantics.
- Extend receipt and movement ports to accept an explicit scaled cost or a reviewed cost snapshot from the caller.
- Write/read `stock_batches.unit_cost`, `stock_movements.unit_cost`, and `stocktake_items.difference_value` through `ScaledMoneyStore` in the same transaction as their source rows.
- On transfer, carry the scaled cost snapshot to the destination batch and movement; never use REAL for calculations.
- Add sidecar/legacy-mirror consistency, deletion cleanup, transfer preservation, stocktake valuation, and rollback tests.
- Do not introduce weighted-average costing or disposal valuation until Agent 06 approves the policy.

### 3. Branch/session scope is incomplete at the repository boundary

Some APIs accept a raw `branchId` from the caller; others update/query by entity ID without deriving branch scope from an authorized session. Existing schema triggers help prevent cross-branch relationships, but they do not replace session authorization or explicit repository predicates.

Required closure:
- Derive branch scope from the validated session, not an untrusted UI parameter.
- Include branch predicates on branch-owned reads and writes, including warehouse updates/deactivation, stocktake transitions, and inventory history.
- Add tests proving a session for branch A cannot read or mutate branch B inventory, even when the caller knows a row ID.

## Non-blocking but required before final acceptance

- Coordinate navigation/module registration with the foundation/navigation owner; the inventory screen is not registered in app navigation.
- Remove temporary `[AGENT04-TRACE]` print diagnostics before release and avoid logging operational details.
- Keep disposal/write-off valuation explicitly out of scope until the approved scaled-cost and traceability contract exists.

## CI evidence

- PR Flutter CI run `49816669772`: Android and Windows succeeded, including format, analyze, tests, APK build, and Windows build.
- Push Flutter CI run `49816675298`: Android and Windows succeeded.
- Formatting workflow run `49816675351`: succeeded.
- Git comparison against `integration/supermarket-erp`: 91 commits ahead, 0 behind.
- GitHub PR mergeability: `true`.

## Acceptance checklist

- [ ] Session-bound inventory commands use `DatabaseTransactionRunner`.
- [ ] Audit append is atomic with business and scaled-money writes.
- [ ] Inventory cost columns use `ScaledMoneyStore` and no REAL calculations.
- [ ] Transfer preserves scaled cost snapshots.
- [ ] Stocktake valuation has an approved cost source and rollback coverage.
- [ ] Branch authorization and explicit branch predicates are tested.
- [ ] Navigation registration is coordinated and tested.
- [ ] Temporary trace prints are removed.
- [x] Android and Windows CI pass on synchronized branch.
- [x] Branch is synchronized with integration and GitHub reports mergeable.


## Follow-up actions — 2026-12-16

- Removed temporary query trace prints from `inventory_repository.dart` (commit `de669db8fe32afbec975b57dd70f70aff9a8af6f`).
- Requested the authoritative inventory valuation decision and API from Agent 06 in PR #9 (comment `7777168807`). No costing policy is assumed until Agent 06 confirms it.
- Requested the session/transaction/audit integration contract from Foundation owner in PR #4 (comment `7777169908`).
- Requested the app navigation registration contract from Foundation owner in PR #4 (comment `7777174146`). Agent 04 did not edit foundation-owned `lib/app.dart` to avoid overwriting another agent's work.
- Latest push CI run `49823638564` and PR CI run `49823657191` both completed successfully on the current documented/hygiene head, including Android format/analyze/tests/APK and Windows analyze/tests/build.

### Current acceptance status

The code gates remain open until the owners answer and the inventory implementation consumes the approved contracts. CI is green, but this is not evidence that the session/audit, costing, branch isolation, or app navigation requirements are complete. PR #4 remains Draft and unmerged.
