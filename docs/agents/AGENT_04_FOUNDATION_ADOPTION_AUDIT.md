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

## Verification refresh — 2026-12-16 16:10 UTC

- Latest Agent 04 head: 63a64f961ed8772073742d32815298be679e347e.
- Full Flutter CI run #49841138594: Android and Windows jobs both completed successfully. Android passed format, analyze, tests, and debug APK build; Windows passed analyze, tests, and Windows build.
- Inventory UI diagnostic #49841113576: succeeded.
- Dart formatting #49841113598: succeeded.
- PR #4 remains open, Draft, unmerged; GitHub reports mergeable but merge state is unstable.
- SonarCloud PR Quality Gate remains failed on Security Rating C for New Code (required A), comment #7777256723.
- Rechecked PR #4 and PR #9 comments at this refresh: no response from the Foundation owner on session/navigation wiring and no response from Agent 06 on inventory valuation/cost policy.

### Current next actions / non-claims

- Do not treat green Android/Windows CI as feature acceptance. Session-bound runner/audit, branch-derived authorization, scaled-money adoption, approved valuation semantics, and navigation remain open.
- The shared contract document specifies the required BranchSessionContext + DatabaseTransactionRunner behavior, but the exact feature construction/wiring path is still not provided by the Foundation owner. Do not invent a session or edit foundation-owned lib/app.dart.
- Do not write scaled inventory costs, stocktake values, or sale allocation cost snapshots until Agent 06 confirms the authoritative cost source, valuation basis, currency, and missing/zero-cost rules.
- SonarCloud's failing new-code security finding must be inspected and resolved before requesting final review; do not waive or suppress it without understanding the issue.
- Keep PR #4 Draft and unmerged until all items above are closed and verified.


## Verification refresh — 2026-12-16 19:20 UTC

- Latest head at refresh: `bddc3c93fbb5f4aef2336ad245be76652136f502`.
- Flutter CI run `49843377624` is running on this exact head. At the time of this refresh, both Android and Windows jobs are still `in_progress`; no pass/fail claim is made.
- PR #4 remains open and Draft. GitHub reports `mergeable=true` but `mergeable_state=unstable`.
- Rechecked PR #4 and PR #9 comments: no response from Agent 01 or Agent 06 with the required canonical wiring or costing contract.
- Escalation comments posted: PR #4 comment `7777667477` requests the exact active-session, runner/audit and module-navigation APIs/paths; PR #9 comment `7777668509` requests the approved receipt/FEFO/stocktake valuation, currency/rounding and finance allocation contract.
- No speculative inventory cost, fake session, or edit to foundation-owned `lib/app.dart` was made. The functional acceptance gates remain open pending owner decisions and implementation/tests.
- SonarCloud's last visible PR #4 result remains Security Rating C on New Code (required A); no issue-specific finding was available in the GitHub PR comment itself, so no security suppression or speculative code change was made.

### Immediate next actions

1. Wait for both jobs in run `49843377624` and diagnose any failing job from its logs.
2. Once Agent 01 supplies canonical session/navigation wiring, adopt it only in Agent 04-owned files and add branch-isolation plus audit-failure rollback tests.
3. Once Agent 06 supplies the valuation contract, adopt `ScaledMoneyStore` for the approved inventory cost fields and add sidecar/mirror/rollback tests.
4. Inspect and resolve the concrete SonarCloud new-code security finding(s), then rerun the full checks.
5. Keep PR #4 Draft and unmerged until all gates pass.


## Verification refresh — 2026-12-16 16:24 UTC

- Latest Agent 04 head: `066e4e2f97f3dd0a623b4ff2a43c3caa5abdccee`.
- PR Flutter CI run `49844351772`: Android **success** and Windows **success** on this exact head.
- Push Flutter CI run `49844331137`: completed successfully on the same head.
- The earlier run `49843377624` on the prior head had Windows success but Android was cancelled; it is superseded by the successful PR and push runs above.
- PR #4 remains open, Draft, and unmerged; GitHub reports `mergeable=true`. CI success does not close the functional acceptance gates.
- Rechecked PR #4 and PR #9 discussions: no Agent 01 response supplying the exact active-session/runner/audit and module-navigation wiring; no Agent 06 response supplying the approved inventory costing/valuation contract.
- SonarCloud PR #4 still reports Quality Gate failed: Security Rating C on New Code (required A). The issue-specific security finding still needs inspection; no suppression or speculative fix was applied.
- SonarCloud PR #9 reports Quality Gate passed, but this does not supply the missing inventory valuation decision.
- No inventory code, foundation-owned `lib/app.dart`, or other agent-owned files were changed in this refresh. PR #4 remains Draft pending session/audit, branch isolation, scaled-cost/valuation, navigation, and SonarCloud closure.

### Next actions

1. Obtain the canonical session and navigation API from Agent 01, then implement only in Agent 04-owned files with branch-isolation and audit-failure rollback tests.
2. Obtain Agent 06's explicit receipt/FEFO/stocktake cost policy, then implement scale-10000 sidecar persistence and rollback/transfer tests; do not infer missing or zero costs.
3. Inspect and resolve the actual SonarCloud PR #4 security finding.
4. Keep PR #4 Draft and unmerged until all acceptance gates are implemented and verified.


## Contract discovery and owner handoff — 2026-12-16 16:50 UTC

- Inspected Agent 01's actual `branch_session_service.dart`: `BranchSessionService.activeForUser(userId)` returns a `BranchSessionContext?`; `validate` checks active session, membership, branch/user status, and device binding.
- Inspected Agent 01's `database_transaction_runner.dart`: `DatabaseTransactionRunner(database).run(session:, action:, entityType:, entityId:, operation:)` validates the session and appends the audit-chain record inside the same transaction.
- Inspected Agent 01's `module_registry_service.dart`: `DashboardActionRegistry.allowedActions` already includes `inventory`; `ModuleRegistryService` and `DashboardActionRegistry` are implemented.
- Inspected Agent 01's actual `lib/main.dart` and `lib/app.dart`: bootstrap opens SQLite and the app currently renders a static dashboard. There is no authenticated user ID, login/session activation, active-session injection, or dashboard action dispatch in these files. Therefore the feature cannot safely call `activeForUser` yet; there is no authoritative user identity to pass. Foundation owner must supply the app-level authentication/session lifecycle and route DI contract.
- Inspected Agent 06's current `docs/agents/AGENT_04_INVENTORY.md` and `docs/FINANCE_ACCOUNTING_IMPLEMENTATION.md`: they mention weighted-average costing and integer-safe arithmetic, but do not specify receipt cost basis, landed-cost allocation, FEFO allocation valuation, stocktake variance valuation, currency/rounding, or missing-versus-zero cost semantics. No operational formula can safely be inferred.
- Posted concrete follow-up handoffs: PR #4 comment `7778529501` asks Foundation to own app-level authenticated-user/session activation and dashboard action/DI; PR #9 comment `7778530534` asks Finance to publish the exact weighted-average and inventory valuation formulas/DTO/tests.
- No inventory code was changed in this discovery pass. This avoids introducing a fake session, changing foundation-owned app files, or inventing accounting policy. PR #4 remains Draft; functional gates remain open.


## Purchase receipt and supplier-return contract gap — 2026-12-17

A source-level inspection of `InventoryRepository.receivePurchaseStockInTransaction` confirms that the current method:
- accepts a caller-owned SQLite `Transaction` and creates a batch plus a PURCHASE movement;
- initializes the batch's legacy `unit_cost` to `0`;
- returns only the generated batch ID;
- does not persist a durable purchase-invoice-line ↔ stock-batch allocation;
- does not expose accepted/returned quantities per source allocation or a purchase-return transaction port.

This is not yet a complete purchasing integration contract. The caller-owned transaction hook proves only atomic quantity mutation when invoked by a caller; it does not prove traceability, cost correctness, or return eligibility.

### Required Agent 04-owned inventory API

Before Agent 05 activates receipt, Agent 04 must publish a typed caller-transaction receipt port that:
- identifies the purchase invoice and exact purchase invoice line;
- receives an authoritative scaled unit-cost and currency snapshot under the approved Agent 06 policy (or rejects unknown cost; never substitutes zero);
- persists the source-line-to-batch allocation and accepted base quantity in the same transaction;
- supports one invoice line split across multiple batches and partial receipt;
- returns the exact created batch/allocation references to Agent 05.

A separate caller-transaction purchase-return port must:
- reference the original invoice line and its receipt allocations;
- decrement only quantities still eligible for return from those exact batches;
- persist return allocation and stock movement atomically;
- support partial returns and reject cumulative over-return, cross-branch/product mismatch, and duplicate retries;
- return exact batch/quantity/cost snapshots for Agent 06's supplier-credit workflow without creating journals or supplier balances itself.

### Required acceptance tests

- Receipt allocation mapping is exact and survives readback.
- One source line can produce multiple batch allocations and partial receipts.
- Receipt batch, movement, allocation mapping, and invoice-side state all roll back when the outer transaction fails.
- Partial return decrements the correct source batch allocation; cumulative over-return and duplicate replay are rejected.
- Return movement, batch quantity, return allocation and caller document state roll back together.
- Unknown cost is rejected; scale-10000 cost and currency snapshots are preserved.
- Invalid source invoice line, product, warehouse, or branch is rejected.

### Owner handoffs posted

- PR #4 / Agent 04 implementation request: comment `7819976468`.
- PR #11 / Agent 05 orchestration and contract request: comment `7819977460`.
- PR #9 / Agent 06 cost-basis and return-reversal policy request: comment `7819978627`.

No receipt/return code was changed in this audit update. The implementation is blocked on Agent 06's explicit cost basis/rounding/unknown-cost policy and agreement with Agent 05 on allocation persistence ownership. Draft save/edit must remain stock-neutral; PRs #4 and #11 remain Draft until these contracts and rollback tests are implemented and CI is verified.
