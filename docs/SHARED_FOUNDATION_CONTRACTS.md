# Shared SQLite Foundation Contracts

Status: accepted into `integration/supermarket-erp` on 2026-12-14.
Foundation PR: [#5](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/pull/5)
Merge commit: `2f485829e46c041d81e60efb9e7e9991c46586d1`
Reviewed foundation head: `dc4e59edacc455e15afa57623af81c7483c327f3`
Pre-merge CI: run #554 — Android and Windows jobs succeeded.
Post-merge integration CI must still be checked independently.

This document is the binding integration contract for Agents 02–07. It describes the shared foundation; it does not claim that each feature branch has already adopted it.

## 1. Immutable platform and database boundaries

- Supported application platforms are Android and Windows only.
- Each installation owns an independent local SQLite database and must remain fully usable offline.
- The supplied SQLite schema v8 is the compatibility baseline. Do not edit its tables, columns, constraints, triggers, indexes, or relationships as part of feature work.
- Runtime schema is v10: v9 adds the scaled-money sidecar; v10 adds module/settings/dashboard registries.
- Fresh install: supplied v8 schema, then v9, then v10.
- Existing v8 database: v8 → v9 → v10. Existing v9 database: v9 → v10.
- Downgrades are rejected. Any later migration must be additive, versioned, reviewed, and tested against fresh install and existing v8/v9 fixtures.
- Do not introduce Flutter Web, PostgreSQL runtime, transaction replication, sync outbox/workers, automatic cross-device merge, conflict resolution, or local-device transfer. Full-database backup/restore is not synchronization.

## 2. SQLite lifecycle and transaction ownership

Use the shared `SqliteDatabase` provider; do not create independent production database factories or bypass its startup/schema checks.

- Obtain the managed connection through `await provider.database`.
- Use `provider.transaction((txn) async { ... })` for database-only atomic work that does not require a user/branch audit context.
- For a session-scoped business mutation, use `DatabaseTransactionRunner.run` (section 4).
- Keep all statements belonging to one business operation on the supplied `Transaction` executor. Do not open a second connection inside the transaction.
- Foreign-key enforcement, WAL configuration, busy timeout, schema-version validation, and close/checkpoint behavior belong to the foundation.
- A repository must explicitly scope its reads and writes by the active `branch_id` wherever the v8 data model is branch-scoped. The runner validates the session; it does not silently inject branch filters into arbitrary SQL.

## 3. Exact money contract

Money is represented operationally as signed 64-bit scaled integers with scale **10,000** (four decimal places). Do not perform financial arithmetic using Dart `double`, and do not treat the legacy SQLite REAL columns as the calculation source.

### Conversion
- Use `ScaledMoneyCodec.toScaled` for decimal-string/numeric input conversion.
- Rounding is half away from zero.
- Invalid values and signed-int64 overflow are rejected.
- Use `ScaledMoneyCodec.format` only when a decimal text representation is required.
- Never multiply a binary floating-point amount by 10,000 and cast it as a substitute for the codec.

### Persistence
- Read with `ScaledMoneyStore.read(executor, table:, primaryKey:, column:)`.
- Write with `ScaledMoneyStore.write(txn, table:, primaryKey:, column:, valueScaled:, currencyCode:)`; it requires the same SQLite transaction as the source-row mutation.
- The store validates table/column against the v9 allowlist, updates the source row's legacy REAL compatibility mirror, and upserts the scaled sidecar row atomically.
- Pass a stable complete primary-key map. Composite-key order is canonicalized by the store.
- When hard-deleting a source row, call `ScaledMoneyStore.deleteRecord(txn, table:, primaryKey:)` in that same transaction. Do not leave orphaned sidecar values.
- Do not write the sidecar directly or maintain a second money repository/ledger.

### Currency
- Pass the transaction's explicit currency code whenever the source row owns one.
- A child amount that has no `currency_code` inherits currency from its parent transaction. Resolve and pass that parent currency; never aggregate values across currencies without explicit conversion/rate context.
- The sidecar's currency field is metadata, not an exchange-rate engine.

### Transition warning
The v9 sidecar is **not yet the application-wide source of truth** until every feature owner adopts it for all monetary fields it owns and tests read/write/reconciliation paths. Legacy REAL columns must remain. Do not drop or rewrite them.

## 4. Branch sessions, permissions and audit atomicity

Create/activate a branch context through `BranchSessionService.activate` only after the authenticated local user, active branch, and active `user_branch_memberships` row are established.

- Carry the returned immutable `BranchSessionContext` through the business use case.
- Validate a session before using it; validation checks user, branch, active membership, and exact nullable device binding.
- Membership revocation, user deactivation/deletion, branch deactivation/deletion, ended sessions, or device mismatch must reject the operation.
- Do not trust a branch ID supplied only by UI state or request payload. Derive the authorized context from the validated session.
- Session activation/end events are audited.

For user/branch-scoped business writes, call:

```dart
final result = await transactionRunner.run<ResultType>(
  session: sessionContext,
  action: 'DOMAIN_ACTION',
  entityType: 'domain_entity',
  entityId: entityId,
  oldData: oldSnapshot,
  newData: newSnapshot,
  requestId: requestId,
  operation: (txn) async {
    // Perform every business-table and money-sidecar write using txn.
    // Return the use-case result.
  },
);
```

The runner validates the session inside the same SQLite transaction, runs the business callback, appends the SHA-256 chained audit event, and commits all of them together. If the callback or audit append fails, the business mutation and audit append roll back together. Do not append a second audit event outside the runner for the same operation.

The runner does not replace domain validation, permission checks, unique constraints, or explicit branch predicates. Include branch scope in repository SQL and enforce role/permission requirements in the use case before calling the runner.

## 5. Backup and restore

Use `SqliteBackupService`; do not copy only the main database file while the database may be open.

- Backup checkpoints WAL, closes the managed provider, validates the snapshot, calculates SHA-256, and writes a manifest.
- Restore requires a verified expected checksum, validates the candidate database, creates a pre-restore safety backup, stages replacement, performs health checks, and attempts rollback on failure.
- Keep restore behind explicit user confirmation and report its result. Never log database contents or secrets.
- Backup/restore transfers a complete database snapshot; it does not merge device records.

## 6. Module and dashboard registry

- Use `ModuleRegistryService` for optional module state and `DashboardActionRegistry` for the ordered dashboard actions.
- Kernel capabilities are immutable; unknown module/action IDs must be rejected.
- `local_device_transfer` remains unavailable and cannot be enabled.
- App-level settings use `AppSettingsStore`; branch-scoped v8 `system_settings` remain separate.

## 7. Adoption responsibilities

| Agent | Required adoption in its owned feature files |
|---|---|
| 02 Catalog | Use scaled-money reads/writes for product and barcode prices; keep validation and branch scoping in catalog repositories. |
| 03 POS/Sales | Use scaled values for invoice totals, line prices/discounts, payments, returns, change and cash-session amounts; wrap each posted sale/return plus money-sidecar and audit in one runner transaction. |
| 04 Inventory | Use scaled values for batch/unit costs, stock movement cost, stocktake/disposal value and valuation; keep quantity arithmetic separate and exact under its domain contract. |
| 05 Purchasing | Use scaled values for purchase/return line costs, discounts, totals and payments; do not treat supplier draft creation as final posting or stock receipt. |
| 06 Finance/Treasury | Own journal/voucher/treasury posting; use scaled values for journal lines, cash, party balances, vouchers, fees and FX monetary amounts; all source document, money-sidecar, ledger and audit writes must share one transaction. |
| 07 Reports/QA | Read monetary values from the sidecar or approved finance query contract; do not recompute balances/totals from REAL columns or duplicate posting logic; add reconciliation and integration tests. |

Each agent must record in its own PR: adopted tables/columns, use cases routed through the runner, branch predicates, currency inheritance decisions, deletion cleanup, and tests proving rollback. A model-only or UI-only implementation does not satisfy adoption.

## 8. Merge and verification gates

- PR #5 is merged into `integration/supermarket-erp`; this accepts the shared foundation only.
- The pre-merge Android and Windows CI run #554 passed on the reviewed foundation head. The post-merge integration branch still requires its own CI result.
- Feature PRs must be reviewed against this contract before their integration merge.
- No claim of end-to-end fixed-point accounting is valid until Agents 02–07 complete adoption and cross-module reconciliation tests pass.
- Keep `main` untouched unless the repository owner explicitly authorizes a separate release action.
