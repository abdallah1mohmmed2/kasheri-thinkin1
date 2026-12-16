# SQLite Compatibility and Runtime Status

## Preserved v8 baseline
The supplied SQLite v8 SQL remains unchanged. The v8 schema inventory and baseline Python checks remain historical baseline evidence, not a substitute for current Flutter runtime CI.

## Additive runtime migrations
- v9 creates the migration ledger and scaled-money sidecar, then backfills the 82 documented monetary REAL fields into signed 64-bit integers at scale 10,000.
- v8 monetary source columns are retained and not rewritten; quantities, rates, ratios and temperatures are excluded.
- v10 adds persisted optional-module state, app-level settings, and the nine-position dashboard action registry.
- Fresh install order is v8 seed → v9 → v10. Upgrade paths support v8 → v9 → v10 and v9 → v10. Downgrades are rejected.
- ScaledMoneyStore provides scaled reads/writes and compatibility mirroring. Feature repositories must use it before the sidecar can be called the application-wide source of truth.

## Backup, sessions and audit
- Backup checkpoints WAL, closes the managed provider, copies and validates the database, records SHA-256 metadata and reopens the provider.
- Restore verifies the supplied checksum, validates the candidate, creates a pre-restore backup, stages replacement and attempts rollback after a failed post-restore check.
- Branch activation requires an active user, branch and membership; device-bound sessions require an exact device-ID match.
- DatabaseTransactionRunner validates session context and appends a SHA-256 chained audit event in the same transaction. AuditService.verifyChain checks the full chain and detects payload tampering.

## Module and dashboard contract
- Kernel capabilities are immutable and always enabled.
- Optional module state is stored in enabled_modules.
- local_device_transfer is forcibly unavailable and cannot be enabled.
- Dashboard actions are limited to nine known, unique identifiers and saved atomically.
- App settings are stored independently in app_settings; existing branch-scoped system_settings remain unchanged.

## Known limits / cross-agent dependencies
The Agent 01 branch does not contain feature repositories owned by Agents 02–07. Those agents must integrate ScaledMoneyStore and the transaction/audit contract within their own files and submit their own PRs. No cross-device transaction sync, outbox, background worker, PostgreSQL runtime or local-device transfer is part of this foundation.
