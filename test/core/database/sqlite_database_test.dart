import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/core/database/database_health_service.dart';
import 'package:supermarket_erp/core/database/sql_script_runner.dart';
import 'package:supermarket_erp/core/database/sqlite_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('SQL splitter preserves trigger bodies and nested CASE expressions', () {
    const script = '''
      CREATE TABLE sample(id INTEGER PRIMARY KEY);
      CREATE TRIGGER sample_guard BEFORE INSERT ON sample
      BEGIN
        SELECT CASE WHEN NEW.id < 0 THEN RAISE(ABORT, 'negative; id') END;
        UPDATE sample SET id = NEW.id WHERE id = -1;
      END;
      INSERT INTO sample(id) VALUES (1);
    ''';
    final statements = SqlScriptRunner.splitStatements(script);
    expect(statements, hasLength(3));
    expect(statements[1], contains('CREATE TRIGGER'));
    expect(statements[1], contains('UPDATE sample'));
  });

  test(
    'fresh local database installs canonical v8 and passes health checks',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'supermarket-db-',
      );
      final provider = SqliteDatabase(
        databasePath: '${directory.path}/test.sqlite',
      );
      try {
        final schema = await rootBundle.loadString(
          SqliteDatabase.schemaAsset,
        );
        expect(schema, contains('PRAGMA user_version = 8'));
        final db = await provider.database;
        final report = await DatabaseHealthService(db).inspect();
        expect(report.schemaVersion, 8);
        expect(report.integrityOk, isTrue);
        expect(report.foreignKeyViolations, 0);
        expect(report.userTableCount, greaterThanOrEqualTo(90));
        expect(
          (await db.rawQuery('PRAGMA foreign_keys')).first.values.first,
          1,
        );
      } finally {
        await provider.close();
        await directory.delete(recursive: true);
      }
    },
  );

  test('transaction helper rolls back writes after an exception', () async {
    final directory = await Directory.systemTemp.createTemp('supermarket-db-');
    final provider = SqliteDatabase(
      databasePath: '${directory.path}/test.sqlite',
    );
    try {
      final db = await provider.database;
      await expectLater(
        provider.transaction((txn) async {
          await txn.update(
            'system_settings',
            {'setting_value': 'should-rollback'},
            where: 'setting_key = ?',
            whereArgs: ['general.business_name'],
          );
          throw StateError('force rollback');
        }),
        throwsA(isA<StateError>()),
      );
      final rows = await db.query(
        'system_settings',
        columns: ['setting_value'],
        where: 'setting_key = ?',
        whereArgs: ['general.business_name'],
        limit: 1,
      );
      expect(rows.single['setting_value'], isNot('should-rollback'));
    } finally {
      await provider.close();
      await directory.delete(recursive: true);
    }
  });
}
