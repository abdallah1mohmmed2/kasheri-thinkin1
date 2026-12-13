# Agent 01 — SQLite v9 Foundation Implementation

## Scope and branch
Repository: abdallah1mohmmed2/kasheri-thinkin1
Branch: agent/01-foundation-security
PR #5 remains open; do not merge it or write to integration/supermarket-erp or main.

## Delivered in this change
1. SQLite lifecycle: local path resolution, Android/Windows factory selection, WAL, busy timeout, per-open FK verification, schema version gate, startup wait/error state, close/checkpoint and reopen.
2. Additive v9 financial migration: all 82 documented monetary REAL columns are validated and backfilled into money_scaled_values as scale-10000 signed integers. v8 SQL and source columns remain unchanged.
3. Decimal codec: decimal-string parser, half-away-from-zero rounding, exponent support and signed int64 range checking.
4. Scaled money store: authoritative scaled read/write with same-transaction compatibility mirror and explicit delete cleanup.
5. Backup/restore: checkpoint and truncate WAL, close the single managed provider, copy the consistent database file, validate the candidate, reopen the provider, verify SHA-256, create a pre-restore backup, stage replacement and attempt rollback.
6. Session and branch context: membership-gated activation, single active branch session per user, validation and revocation handling.
7. Transaction/audit contract: active-session validation, business operation and SHA-256 chained audit append in one transaction.

## Safety boundaries
- v8 schema files are immutable.
- No old REAL field is dropped or rewritten during migration.
- No quantity/rate/temperature fields are converted to money.
- No cross-device transaction sync, PostgreSQL runtime, or local-device transfer.
- Authentication identity is supplied by the auth layer; local session service does not implement sign-in.
- Feature modules must use the scaled-money store and transaction runner before final REAL-column retirement.

## Validation
Run formatter, analyzer, all Flutter tests, Android debug APK and Windows build on CI. Do not claim v9 accepted until both CI jobs finish successfully.
