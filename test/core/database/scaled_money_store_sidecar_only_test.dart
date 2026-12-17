import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/core/database/scaled_money_store.dart';

void main() {
  late Directory directory;
  late String databasePath;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('scaled-money-sidecar-');
    databasePath = '${directory.path}/money.db';
    final db = await databaseFactoryFfi.openDatabase(databasePath);
    await db.execute('''
      CREATE TABLE money_scaled_values (
        source_table TEXT NOT NULL,
        source_record_key TEXT NOT NULL,
        source_column TEXT NOT NULL,
        currency_code TEXT,
        value_scaled INTEGER NOT NULL,
        source_value_text TEXT NOT NULL,
        scale INTEGER NOT NULL,
        migration_version INTEGER NOT NULL,
        migrated_at TEXT NOT NULL,
        PRIMARY KEY (source_table, source_record_key, source_column)
      )
    ''');
    await db.execute('''
      CREATE TABLE purchase_invoice_draft_items (
        id TEXT PRIMARY KEY,
        unit_cost_scaled INTEGER NOT NULL,
        discount_amount_scaled INTEGER NOT NULL,
        line_total_scaled INTEGER NOT NULL,
        legacy_real_probe REAL NOT NULL DEFAULT 7.25
      )
    ''');
    await db.insert('purchase_invoice_draft_items', {
      'id': 'line-1',
      'unit_cost_scaled': 12500,
      'discount_amount_scaled': 500,
      'line_total_scaled': 12000,
    });
    await db.close();
  });

  tearDown(() async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  test(
    'round-trips sidecar values after closing and reopening SQLite',
    () async {
      var db = await databaseFactoryFfi.openDatabase(databasePath);
      await db.transaction((txn) async {
        await ScaledMoneyStore.writeScaledOnly(
          txn,
          table: 'purchase_invoice_draft_items',
          primaryKey: const {'id': 'line-1'},
          column: 'unit_cost_scaled',
          valueScaled: 987654,
          currencyCode: 'yer',
        );
        await ScaledMoneyStore.writeScaledOnly(
          txn,
          table: 'purchase_invoice_draft_items',
          primaryKey: const {'id': 'line-1'},
          column: 'discount_amount_scaled',
          valueScaled: 2500,
          currencyCode: 'YER',
        );
      });
      await db.close();

      db = await databaseFactoryFfi.openDatabase(databasePath);
      expect(
        await ScaledMoneyStore.readScaledOnly(
          db,
          table: 'purchase_invoice_draft_items',
          primaryKey: const {'id': 'line-1'},
          column: 'unit_cost_scaled',
        ),
        987654,
      );
      final rows = await db.query('money_scaled_values');
      expect(rows, hasLength(2));
      expect(
        rows.map((row) => row['currency_code']).toSet(),
        {'YER'},
      );
      final sourceRows = await db.query(
        'purchase_invoice_draft_items',
        where: 'id = ?',
        whereArgs: ['line-1'],
      );
      final source = sourceRows.single;
      expect(source['unit_cost_scaled'], 12500);
      expect(source['discount_amount_scaled'], 500);
      expect(source['legacy_real_probe'], 7.25);
      await db.close();
    },
  );

  test('replaces updated value and deletes sidecar value atomically', () async {
    final db = await databaseFactoryFfi.openDatabase(databasePath);
    await db.transaction((txn) async {
      await ScaledMoneyStore.writeScaledOnly(
        txn,
        table: 'purchase_invoice_draft_items',
        primaryKey: const {'id': 'line-1'},
        column: 'line_total_scaled',
        valueScaled: 10000,
        currencyCode: 'USD',
      );
    });
    await db.transaction((txn) async {
      await ScaledMoneyStore.writeScaledOnly(
        txn,
        table: 'purchase_invoice_draft_items',
        primaryKey: const {'id': 'line-1'},
        column: 'line_total_scaled',
        valueScaled: 9000,
        currencyCode: 'USD',
      );
    });
    expect(await db.query('money_scaled_values'), hasLength(1));
    expect(
      (await db.query('money_scaled_values')).single['value_scaled'],
      9000,
    );
    await db.transaction((txn) async {
      await ScaledMoneyStore.deleteScaledOnly(
        txn,
        table: 'purchase_invoice_draft_items',
        primaryKey: const {'id': 'line-1'},
        column: 'line_total_scaled',
      );
    });
    expect(await db.query('money_scaled_values'), isEmpty);
    final sourceRows = await db.query('purchase_invoice_draft_items');
    final source = sourceRows.single;
    expect(source['line_total_scaled'], 12000);
    expect(source['legacy_real_probe'], 7.25);
    await db.close();
  });

  test('rejects unsupported fields and missing source rows', () async {
    final db = await databaseFactoryFfi.openDatabase(databasePath);
    await expectLater(
      db.transaction(
        (txn) => ScaledMoneyStore.writeScaledOnly(
          txn,
          table: 'purchase_invoice_draft_items',
          primaryKey: const {'id': 'line-1'},
          column: 'legacy_real_probe',
          valueScaled: 72500,
          currencyCode: 'YER',
        ),
      ),
      throwsArgumentError,
    );
    await expectLater(
      db.transaction(
        (txn) => ScaledMoneyStore.writeScaledOnly(
          txn,
          table: 'purchase_invoice_draft_items',
          primaryKey: const {'id': 'missing'},
          column: 'unit_cost_scaled',
          valueScaled: 100,
          currencyCode: 'YER',
        ),
      ),
      throwsStateError,
    );
    expect(await db.query('money_scaled_values'), isEmpty);
    await db.close();
  });
}
