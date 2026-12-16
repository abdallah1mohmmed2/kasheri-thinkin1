# Agent 01 — SQLite v10 Foundation Implementation

## Scope and branch
Repository: `abdallah1mohmmed2/kasheri-thinkin1`
Branch: `agent/01-foundation-security`
PR #5 targets `integration/supermarket-erp` and remains open. Do not merge it or write to the integration or main branches.

## Delivered foundation
1. SQLite lifecycle: local path resolution, Android/Windows factory selection, WAL, busy timeout, foreign-key verification, schema gate, startup health wait, close/checkpoint and reopen.
2. Additive v9 money migration: 82 documented monetary REAL fields are validated and backfilled into a scale-10,000 signed-int64 sidecar. Original v8 SQL and source columns remain unchanged.
3. Decimal codec: decimal-string parsing, half-away-from-zero rounding, exponent support and signed-int64 overflow rejection.
4. ScaledMoneyStore: scaled reads/writes, same-transaction legacy compatibility mirror and explicit sidecar cleanup.
5. Backup/restore: WAL checkpoint, provider close/reopen, checksum manifest, candidate integrity/FK/schema validation, pre-restore snapshot, staged replacement and rollback attempt.
6. Branch sessions: membership-gated activation, active-session validation, revocation handling and strict nullable device binding.
7. Transaction/audit contract: business write and chained SHA-256 audit append share a transaction; chain verifier detects modified payloads and broken links.
8. Additive v10 migration: persisted `enabled_modules`, `app_settings`, and nine-position `dashboard_actions`; the v8 baseline and v9 money migration are preserved.
9. ModuleRegistryService: kernel capabilities are always enabled, optional modules are persisted, unknown IDs are rejected, and `local_device_transfer` cannot be enabled.
10. DashboardActionRegistry: validates known/unique actions, enforces enabled optional modules, and writes the ordered action set atomically. AppSettingsStore persists app-level settings.

## Migration compatibility
- Fresh databases install the supplied v8 baseline, then v9 and v10.
- Existing v8 databases run v9 then v10; existing v9 databases run only v10.
- Downgrades remain rejected.
- The supplied v8 SQL files are unchanged; no v8 column or table is dropped or rewritten.
- No cross-device transaction synchronization, outbox worker, PostgreSQL runtime, or local-device transfer is introduced.

## Remaining integration boundary
The current Agent 01 branch contains the foundation scaffold and does not contain the feature repositories/screens owned by Agents 02–07. Consequently it cannot safely migrate POS, purchasing, inventory, finance and reporting repositories to ScaledMoneyStore on this branch without editing other agents' files or inventing missing implementations. Those owners must consume the published ScaledMoneyStore and transaction/audit contracts in their own branches. The sidecar is not yet the system-wide operational source of truth; v9 is not a claim of completed fixed-point accounting.

## Validation status
The prior CI run #489 passed Android and Windows on commit `d14ef7b22c93c18277676fc127444278897a0d7d`. The v10 changes in this document are newer and require a fresh CI run before acceptance. No local Dart/Flutter execution is claimed.
