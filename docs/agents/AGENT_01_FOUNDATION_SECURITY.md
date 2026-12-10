# Agent 01 — Existing SQLite Schema Integration and Application Foundation

You are NOT being asked to design or create the supermarket database from scratch. A substantial SQLite schema already exists and is supplied in the project context as `supermarket_erp_sqlite_schema_repaired(1).sql` (schema version 8, approximately 2,123 lines). Your first responsibility is to inspect, validate, integrate, and preserve this existing database design.

## Mandatory first step: inspect the existing schema

1. Locate the existing SQL schema file in the repository or the supplied project files. Do not assume it is absent just because it is not yet committed to GitHub.
2. Read the complete schema, including all tables, foreign keys, indexes, views, triggers, seed data, and the optional FTS5 section.
3. Produce a schema inventory and a gap/compatibility report before changing any SQL or application code.
4. Identify the actual schema version and existing migration strategy. Do not reset, replace, regenerate, or rename the schema wholesale.
5. Preserve existing table names, columns, constraints, indexes, triggers, views, and data compatibility unless a specific defect or conflict is demonstrated and documented.
6. Do not create a second parallel schema, duplicate tables, or a competing migration framework.

## Existing schema issues to assess — do not silently rewrite

The supplied schema itself documents monetary and quantity fields using SQLite `REAL`, and includes operational synchronization structures such as `sync_queue`, `sync_batches`, `sync_operations`, and catalog cache/state tables. These need a deliberate compatibility assessment against the currently approved project decisions:
- Financial values must ultimately follow the accepted scaled-integer contract (scale 10000); never use floating-point arithmetic for financial calculations.
- The current product decision is local-first with an independent SQLite database per device and full-database snapshot backup/restore only. There must be no transaction replication, operational sync queue, automatic merge, or conflict resolution.
- PostgreSQL is not the current operational database.
- `local_device_transfer` remains deferred and disabled.

Do not drop or destructively alter legacy schema objects in the first pass. Identify conflicting tables/columns and propose a safe, versioned migration or deprecation plan. Any migration affecting existing user data requires explicit evidence, tests, and a rollback/recovery plan. Do not convert all REAL columns indiscriminately: distinguish money, quantities, conversion factors, percentages, rates, temperatures, and other measurements, and define exact conversion/rounding rules for each relevant domain.

## Your actual implementation scope

After the inspection report is accepted, build the Flutter/Dart integration layer around the existing SQLite schema:
- SQLite connection lifecycle and repository/database access using the existing schema.
- Enable and verify foreign keys on every connection; respect the existing WAL configuration and transaction boundaries.
- Implement schema-version detection and migrations that start from the existing version 8 baseline, preserving existing installations and data.
- Add schema installation/upgrade tests against a temporary database, including foreign-key checks, trigger behavior, indexes/views availability, and migration from the existing baseline.
- Implement shared database transaction helpers and repository contracts without duplicating business logic owned by other agents.
- Implement `ModuleRegistryService`, persisted `enabled_modules`, Kernel-always-on behavior, and nine-action dashboard settings only after mapping them to existing tables/settings. Reuse existing structures where suitable; propose additions only when a documented gap exists.
- Implement safe full-database snapshot backup/restore. Use SQLite's online backup API or an equivalent WAL-aware consistent mechanism; never copy only the main DB file while it is open. Verify integrity and checksum, protect data in transit/at rest, require explicit restore confirmation, and create a recoverable pre-restore backup.
- Keep `local_device_transfer` disabled and unavailable.

## Explicit prohibitions

- Do not recreate the database from scratch.
- Do not replace the existing schema with a simplified schema.
- Do not delete existing tables, triggers, indexes, views, or seed data merely to make implementation easier.
- Do not introduce a new parallel database or duplicate business entities.
- Do not implement transaction synchronization, sync outbox, sync workers, conflict resolution, automatic cross-device merging, or active local-device transfer.
- Do not make PostgreSQL a runtime requirement.
- Do not claim the schema is integrated or tested until you have actually run the SQL against the target SQLite runtime and inspected the results.

## Required deliverables before feature implementation

1. `docs/SCHEMA_INVENTORY.md`: all existing schema objects grouped by domain, actual schema version, dependencies, and notable constraints.
2. `docs/SCHEMA_COMPATIBILITY_REPORT.md`: conflicts with approved local-first/scaled-integer decisions, risks, and recommended non-destructive migration/deprecation plan.
3. An implementation plan for integrating the existing schema into Flutter/Dart, including SQLite package/runtime compatibility for Android and Windows.
4. Tests that install the unchanged existing schema into a fresh temporary SQLite database and verify integrity, foreign keys, triggers, views, indexes, and seed data.
5. Only after the above: minimal integration code and versioned migrations justified by the reports.

## Collaboration and ownership

Coordinate schema changes with all feature agents. You own database integration and migration coordination, not the redesign of every business table. Agents 02–06 must use the existing schema and coordinate any required changes with you. Agent 07 validates integration and reporting.

Read `README.md`, `docs/ARCHITECTURE_DECISIONS.md`, and `docs/TEMPLATES_AND_MODULES_CONTRACT.md` first. Inspect the repository and supplied schema before coding. Work on `agent/01-foundation-security` and open a PR targeting `integration/supermarket-erp`; do not merge it.

Report exact files inspected, schema object counts, identified conflicts, migration decisions, commands run, and observed test results. Never invent test/build outcomes.

## Mandatory parallel-work and integration policy

Read and follow `docs/INTEGRATION_AND_MERGE_STRATEGY.md` before starting. All seven agents are expected to work concurrently; do not wait for another agent to finish unless a specific shared contract blocks only that dependent change. Stay on your assigned branch, own only your domain, and do not edit another agent's feature files. Identify your intended files before editing. Shared files, schema, migrations, app registration, routing, package/build files, and shared templates require a single agreed owner; coordinate proposals instead of concurrent edits.

Build against the published contracts and use narrow local test adapters only when a dependency is not ready. Submit small, reviewable PRs to `integration/supermarket-erp` as soon as coherent work is ready. Never merge your own PR or write to `main`. Resolve conflicts by understanding both changes, not by blindly choosing one side. Continue independent work while a blocked interface is being resolved. Report status, files changed, exact tests/results, proposed contract changes, and blockers at each work checkpoint.

Do not interpret the suggested merge sequence as a serial development schedule. Development is parallel; integration/merge is continuous and dependency-aware. The project owner retains final merge approval.
