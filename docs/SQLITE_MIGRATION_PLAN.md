# SQLite Migration Plan — v8 Preservation and v9 Financial Transition

## Immutable baseline
- The supplied SQLite schema v8 remains unchanged in both canonical SQL files.
- The app installs the v8 baseline and then applies additive migration v9.
- v8 installations are opened in place; the seed script is never replayed.
- Versions below 8 are rejected until a separate data-preserving migration is approved. Versions above 9 are never downgraded.

## v9 migration
- PRAGMA user_version advances from 8 to 9.
- All 82 monetary REAL columns identified in SCHEMA_INVENTORY.md are converted using scale 10,000 and signed 64-bit integers.
- The original v8 REAL columns are retained unchanged for compatibility. v9 adds money_scaled_values, a keyed sidecar containing table, stable primary-key JSON, source column, currency when directly present, scaled integer, original value text, scale, migration version and timestamp.
- schema_migrations records the migration name and checksum; money_migration_status records the converted-value count.
- Conversion uses decimal-string parsing and round-half-away-from-zero. No binary floating-point multiplication is used. Null source values remain absent/null. Out-of-range values or a missing/non-REAL source column abort the migration.
- Backfill is deterministic and processed in batches of 250 rows. The migration runs within the SQLite upgrade/create transaction, so an error rolls back the migration.
- ScaledMoneyStore.read/write exposes scaled values. Writes update the sidecar and legacy REAL mirror in one transaction; the mirror is compatibility-only. Delete workflows must call ScaledMoneyStore.deleteRecord in the same transaction.
- Currency is copied from a row's currency_code when available. A null currency means the source transaction/parent determines currency; callers must not aggregate it across currencies without resolving that relationship.
- Legacy REAL columns are not dropped in v9. A future cleanup requires a separate migration after every module reads/writes the scaled store and reconciliation is accepted.

## Runtime lifecycle
- Android uses sqflite; Windows uses sqflite_common_ffi.
- A single SqliteDatabase provider owns the resolved local path and open handle.
- Every open enables and verifies foreign keys, busy timeout and WAL. Open validates schema version 9.
- App startup waits for database initialization and shows a recoverable error screen if opening fails.
- Close checkpoints WAL before closing. Reopening uses the same provider and path.
- Unsupported upgrades and all downgrades fail closed.

## Backup and restore
- Backup checkpoints and truncates WAL, closes the single managed SQLite connection, copies the database file only after the WAL is fully checkpointed, validates the copied snapshot, then reopens the provider. This avoids relying on VACUUM INTO, which is unavailable in some Android system SQLite versions.
- Each backup receives a JSON manifest with SHA-256, size, schema version, UTC creation time and app version.
- Restore requires the caller to supply the expected SHA-256, validates checksum/schema/integrity/foreign keys before replacing the live database, and creates a verified pre-restore backup first.
- Replacement is staged in the database directory. A failed post-restore health check restores the previous database.
- This is whole-file backup/restore only; it is not transaction synchronization or device-to-device replication.

## Session, branch, transaction and audit contract
- BranchSessionService activates a session only for an active user, branch and membership. The v8 triggers remain an additional database-level guard.
- Only one active branch session per user is retained; activating another branch ends the previous session.
- Membership revocation is enforced by the existing trigger and is checked again before each transaction.
- DatabaseTransactionRunner validates the session, runs the caller's operation and appends its audit record in one SQLite transaction. Any failure rolls back both the business operation and audit append.
- AuditService appends SHA-256 chained records using the previous row hash required by the immutable v8 audit triggers.
- Authentication remains the responsibility of the authentication adapter. These local services accept the authenticated local user ID; they do not impersonate Firebase authentication.

## Acceptance gates
- Fresh v8 install followed by v9.
- Existing v8 open/upgrade without reseeding or loss of original REAL values.
- All 82 declared monetary columns verified to exist and have REAL affinity before backfill.
- Decimal conversion boundary, negative values, scientific notation and signed 64-bit overflow.
- Batch migration rollback on injected failure.
- Session membership validation, branch switching, revocation and audit-chain continuity.
- Backup/restore while WAL is active, checksum rejection, pre-restore snapshot and recovery after failure.
- Android and Windows format, analyze, tests and builds.
