# SQLite Compatibility and Runtime Status

## Preserved v8 baseline
The supplied SQLite v8 SQL remains unchanged. Its previously verified inventory is 90 tables, 230 foreign-key declarations, 60 indexes, 107 triggers and 11 views. The baseline Python suite reported 9 passing tests against SQLite 3.46.1. These are baseline schema checks, not a substitute for Flutter runtime CI.

## Additive v9 runtime
The Agent 01 branch now contains a Flutter SQLite lifecycle and an additive v9 migration:
- Existing v8 data is opened in place; the v8 seed script is only used for an empty database.
- v9 adds a migration ledger, a scaled-money sidecar and conversion status.
- The 82 monetary REAL columns are backfilled to signed 64-bit integers at scale 10,000. The original REAL columns remain untouched for compatibility.
- Quantities, rates, ratios and temperatures are deliberately excluded from money conversion.
- Scaled writes are exposed through ScaledMoneyStore; the legacy REAL column is only a compatibility mirror.
- Database startup waits for schema initialization and validates the opened schema version and foreign-key enforcement.

## Backup and restore
A production backup service checkpoints WAL, closes the single managed connection, copies the consistent main database file, validates the snapshot and reopens the provider. Each backup includes SHA-256 and a metadata manifest. Restore requires an expected checksum, validates schema/integrity/foreign keys, creates a pre-restore snapshot, stages the replacement and attempts rollback if post-restore validation fails. Backup briefly closes and reopens the shared provider; callers must reacquire handles afterwards.

## Branch/session and audit
Branch activation checks active user, branch and membership. Existing schema triggers remain active. Transaction execution validates the active session and appends a SHA-256 chained audit event in the same SQLite transaction.

## Important compatibility limits
- v8 REAL columns are retained; v9 is the additive transition stage, not destructive column removal.
- Child monetary values without their own currency column store a null currency marker and inherit currency from their parent transaction. Cross-currency totals must resolve this relationship before aggregation.
- The caller must use ScaledMoneyStore for financial writes and call deleteRecord for hard deletes. Existing feature modules must be migrated to this contract before the REAL compatibility columns can be retired.
- Firebase authentication itself is not implemented by the local session service; it consumes the authenticated user identity supplied by the app's auth layer.
- No operational transaction sync, outbox worker, PostgreSQL runtime dependency or local device transfer is introduced.
- Module registry/dashboard actions remain a subsequent foundation task.

## Verification status
The previous branch CI passed Android and Windows before this v9 change. The new v9 commit must pass a fresh Android/Windows CI run before being described as accepted.
