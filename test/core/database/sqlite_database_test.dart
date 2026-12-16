import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/core/database/audit_service.dart';
import 'package:supermarket_erp/core/database/branch_session_service.dart';
import 'package:supermarket_erp/core/database/database_health_service.dart';
import 'package:supermarket_erp/core/database/database_transaction_runner.dart';
import 'package:supermarket_erp/core/database/scaled_money_codec.dart';
import 'package:supermarket_erp/core/database/scaled_money_store.dart';
import 'package:supermarket_erp/core/database/sql_script_runner.dart';
import 'package:supermarket_erp/core/modules/module_registry_service.dart';
import 'package:supermarket_erp/core/database/sqlite_backup_service.dart';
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

  test('money codec rounds half away from zero without floating arithmetic',
      () {
    expect(ScaledMoneyCodec.toScaled('12.34565'), 123457);
    expect(ScaledMoneyCodec.toScaled('-1.23455'), -12346);
    expect(ScaledMoneyCodec.toScaled('1.2e2'), 1200000);
    expect(ScaledMoneyCodec.format(-12346), '-1.2346');
    expect(
      () => ScaledMoneyCodec.toScaled('922337203685477.5808'),
      throwsA(isA<RangeError>()),
    );
  });

  test('fresh install applies v8 baseline then additive v9 migration',
      () async {
    final directory = await Directory.systemTemp.createTemp('supermarket-db-');
    final provider =
        SqliteDatabase(databasePath: '${directory.path}/test.sqlite');
    try {
      final schema = await rootBundle.loadString(SqliteDatabase.schemaAsset);
      expect(schema, contains('PRAGMA user_version = 8'));
      final db = await provider.database;
      final report = await DatabaseHealthService().inspect(db);
      expect(report.schemaVersion, 10);
      expect(report.isHealthy, isTrue);
      expect(report.userTableCount, greaterThanOrEqualTo(93));
      expect((await db.rawQuery('PRAGMA foreign_keys')).first.values.first, 1);
      expect(
        await db
            .query('schema_migrations', where: 'version = ?', whereArgs: [9]),
        hasLength(1),
      );
      final migrated = await db.rawQuery(
        'SELECT COUNT(*) AS n FROM money_scaled_values',
      );
      expect((migrated.single['n'] as num).toInt(), greaterThan(0));
    } finally {
      await provider.close();
      await directory.delete(recursive: true);
    }
  });

  test('existing v8 values migrate to scaled integers without rewriting v8',
      () async {
    final directory = await Directory.systemTemp.createTemp('supermarket-v8-');
    final path = '${directory.path}/existing.sqlite';
    final schema = await rootBundle.loadString(SqliteDatabase.schemaAsset);
    final oldDb = await openDatabase(
      path,
      version: 8,
      onCreate: (db, version) => SqlScriptRunner.execute(db, schema),
    );
    try {
      await oldDb.insert('cash_accounts', {
        'code': 'MIGRATION_TEST',
        'name_ar': 'اختبار الترحيل',
        'kind': 'MAIN_CASH',
        'currency_code': 'YER',
        'current_balance': 12.34567,
      });
    } finally {
      await oldDb.close();
    }

    final provider = SqliteDatabase(databasePath: path);
    try {
      final db = await provider.database;
      final source = (await db.query(
        'cash_accounts',
        columns: ['id', 'current_balance'],
        where: 'code = ?',
        whereArgs: ['MIGRATION_TEST'],
      ))
          .single;
      final recordKey = jsonEncode({'id': source['id']});
      final converted = await db.query(
        'money_scaled_values',
        where:
            'source_table = ? AND source_record_key = ? AND source_column = ?',
        whereArgs: ['cash_accounts', recordKey, 'current_balance'],
      );
      expect(converted.single['value_scaled'], 123457);
      expect(source['current_balance'], closeTo(12.34567, 0.000001));
    } finally {
      await provider.close();
      await directory.delete(recursive: true);
    }
  });

  test('transaction helper rolls back writes after an exception', () async {
    final directory = await Directory.systemTemp.createTemp('supermarket-db-');
    final provider =
        SqliteDatabase(databasePath: '${directory.path}/test.sqlite');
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

  test('branch session requires membership and revocation ends session',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('supermarket-session-');
    final provider =
        SqliteDatabase(databasePath: '${directory.path}/test.sqlite');
    try {
      final db = await provider.database;
      final branch =
          (await db.query('branches', columns: ['id'], limit: 1)).single;
      final role = (await db.query('roles', columns: ['id'], limit: 1)).single;
      await db.insert('users', {
        'id': 'session-user',
        'firebase_uid': 'firebase-session-user',
        'role_id': role['id'],
        'full_name': 'Session Test',
        'is_active': 1,
      });
      final service = BranchSessionService(db);
      await expectLater(
        service.activate(
          userId: 'session-user',
          branchId: branch['id'] as String,
        ),
        throwsA(isA<StateError>()),
      );
      await db.insert('user_branch_memberships', {
        'id': 'session-membership',
        'user_id': 'session-user',
        'branch_id': branch['id'],
        'is_active': 1,
      });
      final context = await service.activate(
        userId: 'session-user',
        branchId: branch['id'] as String,
      );
      expect(await service.activeForUser('session-user'), isNotNull);
      await service.validate(context);
      await db.update(
        'user_branch_memberships',
        {
          'is_active': 0,
          'revoked_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: ['session-membership'],
      );
      await expectLater(
        service.validate(context),
        throwsA(isA<StateError>()),
      );
      final auditRows = await db.query(
        'audit_logs',
        where: 'entity_type = ?',
        whereArgs: ['active_branch_sessions'],
      );
      expect(auditRows, isNotEmpty);
    } finally {
      await provider.close();
      await directory.delete(recursive: true);
    }
  });

  test('scaled money store writes integer and legacy mirror atomically',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('supermarket-money-');
    final provider =
        SqliteDatabase(databasePath: '${directory.path}/money.sqlite');
    try {
      final db = await provider.database;
      final account = (await db.query(
        'cash_accounts',
        columns: ['id'],
        limit: 1,
      ))
          .single;
      final id = account['id'] as String;
      await provider.transaction((txn) => ScaledMoneyStore.write(
            txn,
            table: 'cash_accounts',
            primaryKey: {'id': id},
            column: 'current_balance',
            valueScaled: 98765,
            currencyCode: 'YER',
          ));
      expect(
        await ScaledMoneyStore.read(
          db,
          table: 'cash_accounts',
          primaryKey: {'id': id},
          column: 'current_balance',
        ),
        98765,
      );
      final legacy = await db.query(
        'cash_accounts',
        columns: ['current_balance'],
        where: 'id = ?',
        whereArgs: [id],
      );
      expect(legacy.single['current_balance'], closeTo(9.8765, 0.000001));
    } finally {
      await provider.close();
      await directory.delete(recursive: true);
    }
  });

  test('transaction runner rolls back business write and audit together',
      () async {
    final directory = await Directory.systemTemp.createTemp('supermarket-txn-');
    final provider =
        SqliteDatabase(databasePath: '${directory.path}/txn.sqlite');
    try {
      final db = await provider.database;
      final branch =
          (await db.query('branches', columns: ['id'], limit: 1)).single;
      final role = (await db.query('roles', columns: ['id'], limit: 1)).single;
      await db.insert('users', {
        'id': 'runner-user',
        'firebase_uid': 'firebase-runner-user',
        'role_id': role['id'],
        'full_name': 'Runner Test',
      });
      await db.insert('user_branch_memberships', {
        'id': 'runner-membership',
        'user_id': 'runner-user',
        'branch_id': branch['id'],
        'is_active': 1,
      });
      final session = await BranchSessionService(db).activate(
        userId: 'runner-user',
        branchId: branch['id'] as String,
      );
      final runner = DatabaseTransactionRunner(db);
      final before = await db.rawQuery(
        "SELECT COUNT(*) AS n FROM audit_logs WHERE action = 'TEST_ROLLBACK'",
      );
      await expectLater(
        runner.run<void>(
          session: session,
          action: 'TEST_ROLLBACK',
          entityType: 'system_settings',
          operation: (txn) async {
            await txn.update(
              'system_settings',
              {'setting_value': 'must-rollback'},
              where: 'setting_key = ?',
              whereArgs: ['general.business_name'],
            );
            throw StateError('injected transaction failure');
          },
        ),
        throwsA(isA<StateError>()),
      );
      final after = await db.rawQuery(
        "SELECT COUNT(*) AS n FROM audit_logs WHERE action = 'TEST_ROLLBACK'",
      );
      expect(after.single['n'], before.single['n']);
      final setting = await db.query(
        'system_settings',
        columns: ['setting_value'],
        where: 'setting_key = ?',
        whereArgs: ['general.business_name'],
      );
      expect(setting.single['setting_value'], isNot('must-rollback'));
    } finally {
      await provider.close();
      await directory.delete(recursive: true);
    }
  });

  test('backup restore validates checksum and restores a consistent snapshot',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('supermarket-backup-');
    final provider =
        SqliteDatabase(databasePath: '${directory.path}/live.sqlite');
    try {
      var db = await provider.database;
      await db.update(
        'system_settings',
        {'setting_value': 'before-backup'},
        where: 'setting_key = ?',
        whereArgs: ['general.business_name'],
      );
      final service = SqliteBackupService(provider);
      final backup = await service.createBackup(
        destinationPath: '${directory.path}/backup.sqlite',
        appVersion: 'test',
      );
      db = await provider.database;
      expect(provider.isOpen, isTrue);
      await db.update(
        'system_settings',
        {'setting_value': 'after-backup'},
        where: 'setting_key = ?',
        whereArgs: ['general.business_name'],
      );
      await expectLater(
        service.restoreBackup(
          sourcePath: backup.filePath,
          expectedSha256: 'invalid',
          appVersion: 'test',
        ),
        throwsA(isA<StateError>()),
      );
      final restored = await service.restoreBackup(
        sourcePath: backup.filePath,
        expectedSha256: backup.sha256,
        appVersion: 'test',
      );
      expect(restored.schemaVersion, 10);
      final current = await (await provider.database).query(
        'system_settings',
        columns: ['setting_value'],
        where: 'setting_key = ?',
        whereArgs: ['general.business_name'],
      );
      expect(current.single['setting_value'], 'before-backup');
    } finally {
      await provider.close();
      await directory.delete(recursive: true);
    }
  });

  test('device-bound sessions reject a context without the matching device',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('supermarket-device-session-');
    final provider =
        SqliteDatabase(databasePath: '${directory.path}/session.sqlite');
    try {
      final db = await provider.database;
      final branch =
          (await db.query('branches', columns: ['id'], limit: 1)).single;
      final role = (await db.query('roles', columns: ['id'], limit: 1)).single;
      await db.insert('users', {
        'id': 'device-user',
        'firebase_uid': 'firebase-device-user',
        'role_id': role['id'],
        'full_name': 'Device Test',
      });
      await db.insert('user_branch_memberships', {
        'id': 'device-membership',
        'user_id': 'device-user',
        'branch_id': branch['id'],
        'is_active': 1,
      });
      await db.insert('devices', {
        'id': 'device-a',
        'user_id': 'device-user',
        'platform': 'WINDOWS',
      });
      final service = BranchSessionService(db);
      final context = await service.activate(
        userId: 'device-user',
        branchId: branch['id'] as String,
        deviceId: 'device-a',
      );
      await service.validate(context);
      await expectLater(
        service.validate(
          BranchSessionContext(
            sessionId: context.sessionId,
            userId: context.userId,
            branchId: context.branchId,
          ),
        ),
        throwsA(isA<StateError>()),
      );
    } finally {
      await provider.close();
      await directory.delete(recursive: true);
    }
  });

  test('audit service verifies the full hash chain', () async {
    final directory =
        await Directory.systemTemp.createTemp('supermarket-audit-chain-');
    final provider =
        SqliteDatabase(databasePath: '${directory.path}/audit.sqlite');
    try {
      final db = await provider.database;
      await db.transaction((txn) async {
        await AuditService().append(
          txn,
          action: 'AUDIT_CHAIN_TEST',
          entityType: 'system_settings',
          entityId: 'test-setting',
          oldData: {'value': 'old'},
          newData: {'value': 'new'},
        );
      });
      expect(await AuditService().verifyChain(db), isTrue);
      // Simulate file-level tampering by bypassing the database guard.
      // The production trigger must remain enabled in normal operation.
      await db.execute('DROP TRIGGER trg_audit_no_update');
      await db.update(
        'audit_logs',
        {
          'new_data': jsonEncode({'value': 'tampered'})
        },
        where: 'action = ?',
        whereArgs: ['AUDIT_CHAIN_TEST'],
      );
      expect(await AuditService().verifyChain(db), isFalse);
    } finally {
      await provider.close();
      await directory.delete(recursive: true);
    }
  });

  test('v10 module registry persists actions and protects deferred modules',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('supermarket-modules-');
    final provider =
        SqliteDatabase(databasePath: '${directory.path}/modules.sqlite');
    try {
      final db = await provider.database;
      final modules = ModuleRegistryService(db);
      expect(await modules.isEnabled('database'), isTrue);
      await expectLater(
        modules.setEnabled('database', enabled: false),
        throwsA(isA<StateError>()),
      );
      expect(await modules.isEnabled('pos_cashier'), isFalse);
      final actions = DashboardActionRegistry(db, modules);
      expect(await actions.actions(), isNot(contains('pos_cashier')));
      await modules.setEnabled('pos_cashier', enabled: true);
      expect(await actions.actions(), contains('pos_cashier'));
      await expectLater(
        modules.setEnabled('local_device_transfer', enabled: true),
        throwsA(isA<StateError>()),
      );
      expect(await modules.isEnabled('local_device_transfer'), isFalse);
      await actions.saveActions(['catalog', 'inventory', 'finance']);
      expect(await actions.actions(), ['catalog', 'inventory', 'finance']);
      await expectLater(
        actions.saveActions(['catalog', 'catalog']),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        actions.saveActions(['local_device_transfer']),
        throwsA(isA<ArgumentError>()),
      );
      await modules.setEnabled('pos_cashier', enabled: false);
      await expectLater(
        actions.saveActions(['pos_cashier']),
        throwsA(isA<StateError>()),
      );
      await modules.setEnabled('pos_cashier', enabled: true);
      await actions.saveActions(['pos_cashier', 'catalog']);
      expect(await actions.actions(), ['pos_cashier', 'catalog']);
      final settings = AppSettingsStore(db);
      await settings.write('dashboard.compact', 'true');
      expect(await settings.read('dashboard.compact'), 'true');
    } finally {
      await provider.close();
      await directory.delete(recursive: true);
    }
  });
}
