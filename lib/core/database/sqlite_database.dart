import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sql_script_runner.dart';

class SqliteDatabase {
  SqliteDatabase({this.databasePath});

  static const schemaAsset = 'database/migrations/0001_initial_schema.sql';
  static const schemaVersion = 8;
  static const databaseFileName = 'supermarket_erp.sqlite';

  final String? databasePath;
  Database? _database;
  Future<Database>? _opening;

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
    final path = databasePath ?? await _defaultPath();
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
            'SQLite foreign-key enforcement could not be enabled.',
          );
        }
      },
      onCreate: (db, version) async {
        final existing = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' LIMIT 1",
        );
        if (existing.isNotEmpty) {
          throw StateError(
            'Refusing to install schema v8 over a non-empty database with user_version 0.',
          );
        }
        await SqlScriptRunner.execute(db, schema);
        await db.execute('PRAGMA user_version = 8');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        throw UnsupportedError(
          'Database schema v$oldVersion is not supported. '
          'A reviewed data-preserving migration is required.',
        );
      },
    );
  }

  void _configureFactory() {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
  }

  Future<String> _defaultPath() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    return p.join(directory.path, databaseFileName);
  }

  Future<void> close() async {
    final current = _database;
    _database = null;
    if (current != null && current.isOpen) await current.close();
  }

  Future<T> transaction<T>(
    Future<T> Function(Transaction transaction) action,
  ) async {
    return (await database).transaction(action);
  }
}
