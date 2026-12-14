# Flutter application bootstrap

## Scope

This is a new Flutter application for **Android and Windows only**. Flutter Web is not a target.

The app is local-first: each device owns its SQLite database and remains usable offline. Remote backup/restore is a file-backup workflow, not transaction synchronization. There is no cross-device transaction sync, automatic database merge, outbox, or conflict resolver. PostgreSQL is not the runtime database.

## Initial project files

The Flutter package, Arabic dashboard shell, widget smoke test, lint configuration, and CI workflows are included. Generate native runner files using the installed Flutter SDK:

```bash
bash scripts/bootstrap_platforms.sh
flutter pub get
flutter test
```

The script uses Flutter's own templates instead of hand-written, version-sensitive Gradle/CMake files.

## SQLite schema baseline

The supplied schema is preserved unchanged at `database/migrations/0001_initial_schema.sql`. Its header identifies schema version 8. An in-memory SQLite execution check passed. Observed inventory: 90 tables, 60 explicit indexes, 107 triggers, and 11 views. Constraint-generated auto-indexes are not included in the explicit-index count.

The schema uses REAL for both monetary and quantity fields. Do not convert every REAL column blindly. Agent 01 must classify financial values separately from physical quantities and design any precision migration explicitly and reversibly.

## Foundation implementation status

The first SQLite integration slice now includes a shared connection lifecycle (`lib/core/database/sqlite_database.dart`), a trigger-aware SQL script runner, and database integrity/foreign-key health reporting. The canonical v8 migration is bundled as a Flutter asset. Existing v8 databases are preserved; unknown older versions and non-empty version-zero databases fail closed rather than being overwritten.

The repository/transaction abstraction, persisted module/dashboard registries, and WAL-aware backup/restore workflow remain pending. The current CI validates Flutter analysis/tests and Android/Windows builds; each new change must be checked by its own CI run before being called complete.
