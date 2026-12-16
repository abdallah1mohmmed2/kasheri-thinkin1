import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sql_script_runner.dart';
import 'v9_scaled_money_migration.dart';
import 'v10_module_registry_migration.dart';

class SqliteDatabase {
  SqliteDatabase({this.databasePath});

  static const schemaAsset = 'database/migrations/0001_initial_schema.sql';
  static const schemaVersion = 10;
  static const databaseFileName = 'supermarket_erp.sqlite';

  final String? databasePath;
  Database? _database;
  Future<Database>? _opening;
  String? _resolvedPath;

  bool get isOpen => _database?.isOpen ?? false;

  Future<String> get resolvedDatabasePath async {
    final explicit = databasePath;
    if (explicit != null) return explicit;
    final cached = _resolvedPath;
    if (cached != null) return cached;
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    final resolved = p.join(directory.path, databaseFileName);
    _resolvedPath = resolved;
    return resolved;
  }

  Future<Database> get database async {
    final current = _database;
    if (current != null && current.isOpen) return current;
    final pending = _opening;
    if (pending != null) return pending;
    final opening = _open();
    _opening = opening;
    try {
      final result = await opening;
      _database = result;
      return result;
    } finally {
      _opening = null;
    }
  }

  Future<Database> _open() async {
    _configureFactory();
    final path = await resolvedDatabasePath;
    final schema = await rootBundle.loadString(schemaAsset);
    return openDatabase(
      path,
      version: schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        await db.rawQuery('PRAGMA busy_timeout = 5000');
        await db.rawQuery('PRAGMA journal_mode = WAL');
        final result = await db.rawQuery('PRAGMA foreign_keys');
        if (result.isEmpty || result.first.values.first != 1) {
          throw StateError(
              'SQLite foreign-key enforcement could not be enabled.');
        }
      },
      onCreate: (db, version) async {
        final existing = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' "
          "AND name NOT LIKE 'sqlite_%' LIMIT 1",
        );
        if (existing.isNotEmpty) {
          throw StateError(
            'Refusing to install schema v8 over a non-empty database with user_version 0.',
          );
        }
        await SqlScriptRunner.execute(db, schema);
        await V9ScaledMoneyMigration.apply(db);
        await V10ModuleRegistryMigration.apply(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 9 && newVersion >= 9) {
          await V9ScaledMoneyMigration.apply(db);
        }
        if (oldVersion < 10 && newVersion >= 10) {
          await V10ModuleRegistryMigration.apply(db);
          return;
        }
        throw UnsupportedError(
          'Database schema v$oldVersion cannot be upgraded to v$newVersion. '
          'A reviewed data-preserving migration is required.',
        );
      },
      onDowngrade: (db, oldVersion, newVersion) async {
        throw UnsupportedError(
          'Refusing to downgrade SQLite schema v$oldVersion to v$newVersion.',
        );
      },
      onOpen: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        final fk = await db.rawQuery('PRAGMA foreign_keys');
        final version = await db.rawQuery('PRAGMA user_version');
        if (fk.isEmpty || fk.first.values.first != 1) {
          throw StateError(
              'SQLite foreign keys are disabled on the opened connection.');
        }
        final actualVersion = (version.first.values.first as num).toInt();
        if (actualVersion != schemaVersion) {
          throw StateError(
            'Unsupported SQLite schema v$actualVersion; expected v$schemaVersion.',
          );
        }
      },
    );
  }

  void _configureFactory() {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
  }

  Future<void> close() async {
    final pending = _opening;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {
        // Preserve the original open error; there is no live handle to close.
      }
    }
    final current = _database;
    if (current == null) return;
    if (current.isOpen) {
      final checkpoint =
          await current.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      if (checkpoint.isNotEmpty) {
        final status = checkpoint.first;
        final busy = (status['busy'] as num?)?.toInt() ?? 0;
        final logFrames = (status['log'] as num?)?.toInt() ?? -1;
        final checkpointed = (status['checkpointed'] as num?)?.toInt() ?? -1;
        if (busy != 0 ||
            (logFrames >= 0 && checkpointed >= 0 && checkpointed < logFrames)) {
          throw StateError(
              'SQLite WAL checkpoint is busy; database remains open.');
        }
      }
      await current.close();
    }
    _database = null;
  }

  Future<T> transaction<T>(
    Future<T> Function(Transaction transaction) action,
  ) async {
    return (await database).transaction(action);
  }
}
