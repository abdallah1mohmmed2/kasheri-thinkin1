# SQLite Migration Plan — Preserve Existing v8

## Baseline
- Current schema: v8 (`PRAGMA user_version=8`).
- Immutable source: `database/schema/supermarket_erp_sqlite_schema_v8.sql`.
- SHA-256: `9de0375306fa2e0cb0fae31abf2ef50608a340d6cec6a42462a1fd091512ea53`.
- Do not create a replacement schema or re-seed existing databases.

## Version detection
1. Open the existing database using one shared connection factory.
2. Execute and verify `PRAGMA foreign_keys=ON` on every connection.
3. Read `PRAGMA user_version`.
4. Version 0 means an empty database eligible for first install of v8.
5. Version 8 means an existing baseline; preserve all rows and run health checks.
6. Version 9+ is a future schema; refuse downgrade or destructive startup.
7. Record each applied migration with version, timestamp, app version, checksum, and outcome. The existing schema does not currently contain a migration ledger; add one only through a reviewed additive migration.

## Initial migration stages

### Stage A — v8 baseline integration (no schema changes)
- Preserve the supplied v8 SQL exactly and bundle `database/migrations/0001_initial_schema.sql` as a Flutter asset.
- `SqlScriptRunner` executes statements individually and keeps trigger bodies intact; source `BEGIN`/`COMMIT` and PRAGMA directives are handled by the connection lifecycle.
- `SqliteDatabase` uses sqflite on Android and sqflite_common_ffi on Windows/desktop, enables foreign keys, busy timeout and WAL, and installs v8 only into a genuinely empty database.
- A non-empty database with `user_version=0` is rejected; schema versions below 8 are rejected until a reviewed, data-preserving migration exists; future versions are not downgraded.
- `DatabaseHealthService` reports schema version, integrity, foreign-key violations and user-table count.
- Existing v8 databases are opened in place; the create/seed script is never replayed over them.
- The database service and script-runner tests cover fresh installation, trigger-aware parsing, health checks and transaction rollback. Android/Windows CI is the authoritative runtime check.

### Stage B — v9 additive foundation (proposal only)
Potential additions, subject to app contract review:
- a migration ledger if the runtime needs one;
- an explicit `enabled_modules` table if module state cannot be safely represented by existing settings;
- optional companion scaled-integer columns or money tables in domain slices.

Do not add a new `app_settings` table automatically: `system_settings` already exists and contains 35 typed seed values. Store dashboard action IDs there if a validated JSON/list setting is sufficient.

### Stage C — financial scaled integer transition (not executed)
- Scale: 10,000 units per currency unit.
- Apply only to the 82 monetary fields identified in `SCHEMA_INVENTORY.md`.
- Keep 28 quantity fields, 18 rate/ratio fields, and 3 temperature fields on domain-specific representations.
- Use Decimal parsing and round-half-away-from-zero at the single conversion boundary.
- Preserve source REAL columns while backfill and dual-write are validated.
- Use bounded, atomic batches with restart checkpoints; do not silently skip invalid values.
- Reject values outside signed 64-bit range.
- Reconcile by primary key and currency-specific totals before switching reads.
- Do not aggregate YER, SAR, USD, or other currencies into one total.
- Keep the original database and a verified pre-migration backup until acceptance.

### Stage D — sync-table retirement (deferred)
- Do not activate `sync_queue`, `sync_batches`, or `sync_operations`.
- Do not delete legacy objects in the initial migration.
- Inventory row counts and deployed app references before any future removal.
- Catalog cache/submission structures require a separate decision and must not be used for operational transaction replication.

## Migration invariants
- One device owns one independent SQLite database.
- No transaction replication, sync outbox/workers, conflict resolution, or automatic merge.
- PostgreSQL is not required at runtime.
- `local_device_transfer` remains unavailable and disabled.
- Every migration is transactional where SQLite permits, idempotence is explicit, and failure leaves a recoverable database.
- Re-run integrity/FK/critical-trigger tests after every migration and restore.

## Acceptance tests required before a migration is released
- v8 empty install;
- existing v8 open without row loss or seed duplication;
- migration rollback on injected failure;
- foreign key enforcement on every connection;
- data and aggregate reconciliation for scaled money;
- backup/restore with WAL activity;
- post-restore schema version, integrity, FK, trigger and seed checks;
- Android and Windows SQLite runtime compatibility.
