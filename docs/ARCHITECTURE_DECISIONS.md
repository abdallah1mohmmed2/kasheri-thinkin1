# Architecture Decisions — Supermarket ERP

Status: accepted baseline. These decisions govern all agents until the project owner changes them.

## Platforms and stack
- Target Android and Windows only.
- Flutter and Dart.
- Flutter Web is explicitly out of scope.

## Local-first data model
- The application must work fully offline.
- Each device owns an independent local SQLite database.
- There is no operational record synchronization between devices in the current scope.
- Do not implement transaction replication, automatic database merging, conflict resolution, or a sync outbox.
- A central PostgreSQL database is a future/contingency option, not the current operational database.

## Backup and restore
- Internet connectivity is used for full-database backup upload and restore only.
- A backup is a consistent SQLite snapshot, not synchronization.
- Use SQLite's online backup API or an equivalent WAL-aware safe mechanism. Never copy only the main database file while it may be open and assume the result is consistent.
- Verify integrity and checksum before accepting a backup.
- Protect backup data in transit and at rest; do not log secrets or database contents.
- Restore requires explicit user confirmation and must create a recoverable pre-restore backup first.
- Report backup/restore outcomes clearly and preserve timestamps/version metadata.

## Deferred scope
- `local_device_transfer` is future work: do not implement, activate, or expose it as available.
- Do not introduce cross-device data merge under another name.

## Engineering constraints
- Inspect the current repository, branch, source, tests, and existing decisions before changing code.
- Preserve existing working behavior; avoid wholesale rewrites without evidence and approval.
- Keep money and quantities exact; never use floating-point values for financial calculations.
- Use explicit migrations, transactions, constraints, and tests.
- Do not claim a test/build passed unless it was actually run and its result observed.
