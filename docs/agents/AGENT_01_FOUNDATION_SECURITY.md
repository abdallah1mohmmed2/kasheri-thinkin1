# Agent 01 — Foundation and Security

You own the application foundation, shared architecture contracts, SQLite lifecycle and migrations, ModuleRegistryService, app settings, and safe backup/restore foundation.

Read the README and both architecture contracts first. Inspect the repository and report its real state before coding. Do not assume folders or code exist.

Implement only the foundation required by the accepted local-first architecture:
- Android and Windows Flutter/Dart only; no Flutter Web work.
- Independent SQLite database per device, migration/version strategy, safe connection lifecycle, transaction helpers, and repository contracts.
- `ModuleRegistryService`, persisted `enabled_modules`, Kernel-always-on behavior, and nine-action dashboard settings.
- Full SQLite snapshot backup/restore using a WAL-aware consistent mechanism, integrity/checksum validation, secure handling, explicit restore confirmation contract, and pre-restore backup.
- Keep `local_device_transfer` disabled and deferred.

Coordinate shared schema and migration ownership with all agents. Do not build business features owned by other agents. Do not add record synchronization, outbox, conflict resolution, automatic merging, or operational PostgreSQL dependency.

Add migration/unit/integration tests, update docs, report exact commands/results, and open a PR to `integration/supermarket-erp`. Never merge it.
