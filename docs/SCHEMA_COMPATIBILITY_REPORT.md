# SQLite Schema Compatibility Report — Existing v8 Baseline

## Executive result

The supplied SQLite v8 schema is a coherent, installable baseline and must be preserved. It was executed successfully in SQLite 3.46.1 with 90 tables, 230 foreign-key declarations, 60 catalog indexes, 107 triggers, and 11 views. Integrity check passed and no FK violations were found.

This is a **schema-level baseline result only**. The GitHub repository originally contained documentation but no Flutter/Dart application source, database runtime, migration runner, or committed SQL file. The unchanged SQL source has now been preserved in `database/schema/supermarket_erp_sqlite_schema_v8.sql`; application integration remains future work.

## Compatibility matrix

| Area | Existing v8 state | Compatibility assessment | Required action |
|---|---|---|---|
| SQLite schema | `PRAGMA user_version=8` | Accepted baseline | Preserve v8 as the source for new installs and migrations |
| Foreign keys | 230 declarations across 82 tables | Valid in the fresh-install check | Enable FK on every connection and check after migration/restore |
| WAL | SQL sets `journal_mode=WAL` | Suitable for local-first use | Configure per database lifecycle; use WAL-aware backup API |
| Seed data | 1 branch, 7 roles, 44 permissions, 26 accounts, 3 currencies, 6 cash accounts, 35 settings, etc. | Important baseline data | Never replace with empty tables or re-seed blindly on existing installations |
| FTS5 | Optional statement is commented out | Runtime capability varies by SQLite build | Probe capability; fall back to LIKE; do not make install depend on FTS5 |
| Module registry | `feature_flags` exists; no `enabled_modules` table | Partial fit, not equivalent semantics | Define explicit persisted module state without conflating rollout flags and user-enabled modules |
| Application settings | `system_settings` has 35 seeded typed settings | Reusable | Store dashboard actions and compatible settings here with validated keys/serialization, or propose a narrow new table only if needed |
| Device transaction sync | `sync_queue`, `sync_batches`, `sync_operations` exist | Conflicts with approved product scope if activated | Preserve legacy objects; new code must not enqueue, process, upload, or merge operational transactions |
| Catalog exchange | Catalog cache/submission/state tables exist | Potentially useful but separate from operational transaction sync | Keep inactive unless an explicit catalog workflow is approved; do not interpret as general synchronization |
| PostgreSQL | No runtime code exists in repository | Must remain optional/future | Do not add as startup or operation dependency |
| Device transfer | Deferred by architecture contract | Must remain unavailable | No implementation, navigation exposure, or feature enablement |

## Findings requiring explicit decisions

### 1. Legacy synchronization structures

The v8 schema includes `sync_queue`, `sync_batches`, and `sync_operations`, plus catalog exchange/cache state. These structures must not be dropped during the first compatibility pass because older installations may contain rows and unknown application versions may still reference them.

Recommended handling:
1. Keep the v8 schema objects intact.
2. Do not wire any new service, worker, timer, or startup routine to operational sync tables.
3. Treat old operational sync rows as inert legacy data; report their presence during diagnostics.
4. Before any later drop/rename, inventory deployed app versions and actual table contents, produce a separate versioned migration, back up, and test rollback/recovery.
5. Keep catalog import/refresh workflows distinct from operational transaction replication.

The legacy `sync.batch_interval_seconds` setting is not authority to start a sync worker. Mark it deprecated in application configuration and leave the stored value intact for compatibility.

### 2. REAL column classification

The 131 REAL columns were classified by meaning:
- 82 monetary values;
- 28 quantities/counts;
- 18 rates, percentages, ratios, and conversion factors;
- 3 physical temperature measurements.

Money conversion applies only to the monetary group. Quantities can require fractional units (weight, volume, pack conversion), ratios/rates have independent precision requirements, and temperatures must retain their measurement precision. Do not change them to money-scaled integers.

The exact field-by-field inventory is in `SCHEMA_INVENTORY.md`.

### 3. Module registry and settings

The schema has:
- `feature_flags(flag_key,is_enabled,platform,min_app_version,...)` for product/rollout switches;
- `system_settings(branch_id,setting_key,setting_value,value_type,group_code,...)` for persisted application configuration.

Neither is a direct `enabled_modules` table. Avoid treating a global feature rollout flag as the user's module entitlement. Proposed approach:
- Kernel modules are always available in code and cannot be disabled.
- Persist optional module enablement separately, using a small `enabled_modules` table in a future additive migration if the project needs per-install/per-branch module settings.
- Keep `local_device_transfer` absent from selectable modules or hard-denied by registry policy even if stale data contains a key.
- Store the nine dashboard action IDs as a validated serialized setting in `system_settings` unless a dedicated relational model is justified.
- Unknown, duplicate, or unavailable action IDs must be rejected or safely replaced by defaults; never silently activate them.

### 4. Financial representation: scale 10000

The accepted application contract requires monetary values as signed 64-bit integers scaled by 10,000. The v8 schema currently stores the 82 monetary columns as REAL. This is a compatibility gap, not permission to rebuild the database immediately.

Proposed conversion:
`scaled = round_half_away_from_zero(decimal(value) * 10000)`.

The application must parse the stored decimal representation using a decimal-safe conversion, define the rounding rule centrally, and check 64-bit range before writing. Never multiply binary floating-point values in business calculations.

For historical values, the conversion audit must retain:
- source table and primary key;
- source column and original REAL value;
- converted scaled integer;
- currency where applicable;
- rounding delta and conversion status.

Do not combine amounts across currencies. Exchange rates are ratios, not monetary values.

## Safe migration sequence

1. **Freeze baseline:** commit the exact v8 schema and its SHA-256. No changes to v8.
2. **Runtime bootstrap:** implement SQLite open/close lifecycle, FK enforcement, WAL policy, busy timeout, and user_version detection. Reject unknown future versions rather than downgrading.
3. **v8 installation/upgrade tests:** install unchanged v8 in an empty temporary DB and open an existing v8 DB without reseeding or losing data.
4. **Additive v9 preparation:** add migration metadata and new scaled integer columns or companion money tables in small domain batches. Do not alter old REAL columns in place. A specific column map and conversion test must be reviewed before coding.
5. **Backfill in bounded transactions:** convert historical values using decimal-safe arithmetic, preserve nulls, verify ranges, and write an audit summary. Abort atomically on invalid/out-of-range values.
6. **Dual-write period:** write scaled integer and legacy REAL compatibility values within the same transaction. Read from scaled integers only after reconciliation passes.
7. **Verification gate:** compare every converted row and monetary aggregate per currency, branch, and document; verify invoice totals, payment totals, party balances, journal balance, and stock costs.
8. **Cutover:** switch all application calculations and reporting to scaled integers. Keep legacy REAL columns read-only until a separate retention/cleanup decision.
9. **Future cleanup:** only after old app versions are retired and backup/restore rollback is proven may a later version rebuild tables to remove legacy columns. This is optional, not part of the initial integration.

No v9 migration is executed in this PR. This report intentionally leaves the existing v8 schema unchanged.

## Backup and restore compatibility

A database snapshot must include committed WAL content. Use SQLite online backup API (or a proven WAL-aware equivalent), not a raw copy of only the main database file while open. Before restore:
- require explicit user confirmation;
- create and verify a pre-restore snapshot;
- verify downloaded backup checksum and metadata;
- open candidate backup read-only where possible and run `PRAGMA integrity_check` and `foreign_key_check`;
- validate schema version and supported migration path;
- restore atomically, reopen with FK enabled, and run post-restore checks;
- preserve backup creation time, source device/app version, schema version, size, and checksum.
No restore or backup application service exists in the current repository baseline.

## Risk register

| Risk | Severity | Mitigation |
|---|---|---|
| Branch starts behind integration branch | Medium | Agent branch was fast-forwarded to the integration head before implementation |
| Existing REAL financial data loses precision on conversion | High | Additive staged migration, Decimal conversion, reconciliation, backup and rollback |
| Legacy sync worker accidentally activated | High | No sync service/worker; leave old tables inert; tests and static checks |
| WAL files omitted from backup | High | SQLite online backup API and restore/integrity tests |
| FK enforcement disabled on a new connection | High | Central connection factory enables it and verifies `PRAGMA foreign_keys=1` |
| Seed rows duplicated on upgrade | Medium | Seed only on first install or idempotently by stable keys; never wipe/reseed |
| FTS5 unavailable on a target runtime | Low | Capability probe and LIKE fallback |
| Module flags mistaken for module entitlements | Medium | Separate rollout flags from persisted user/module enablement |

## Current implementation boundary

Completed for this baseline:
- inspected the architecture, work assignment, module contract, integration strategy, and Agent 01 instructions;
- located and preserved the supplied SQL file;
- executed the unchanged schema and measured object/integrity counts;
- classified all 131 REAL columns;
- prepared schema-level tests and migration recommendations.

Not yet implemented:
- Flutter/Dart connection lifecycle and repositories;
- application migration runner and v9;
- ModuleRegistryService and dashboard registry;
- production backup/restore service;
- Android/Windows builds and app-level tests.

These are not claimed as complete because no application source or build manifest was present in the repository at inspection time.
