import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/core/database/scaled_money_store.dart';
import 'package:supermarket_erp/core/database/sql_script_runner.dart';
import 'package:supermarket_erp/core/database/v10_module_registry_migration.dart';
import 'package:supermarket_erp/core/database/v9_scaled_money_migration.dart';
import 'package:supermarket_erp/features/reports/data/sqlite_report_queries.dart';
import 'package:supermarket_erp/features/reports/domain/report_models.dart';

const _schemaPath = 'database/migrations/0001_initial_schema.sql';

Future<Database> _openFullRuntimeSchema() async {
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await db.execute('PRAGMA foreign_keys = ON');
  final schema = await File(_schemaPath).readAsString();
  await SqlScriptRunner.execute(db, schema);
  await db.execute('PRAGMA user_version = 8');
  await V9ScaledMoneyMigration.apply(db);
  await V10ModuleRegistryMigration.apply(db);
  await db.execute('PRAGMA user_version = 10');

  final version = await db.rawQuery('PRAGMA user_version');
  expect((version.single.values.single as num).toInt(), 10);
  final tableCount = await db.rawQuery(
    "SELECT COUNT(*) AS count FROM sqlite_master "
    "WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
  );
  expect((tableCount.single['count'] as num).toInt(), greaterThan(90));

  final triggerCount = await db.rawQuery(
    "SELECT COUNT(*) AS count FROM sqlite_master WHERE type = 'trigger'",
  );
  expect(
    (triggerCount.single['count'] as num).toInt(),
    greaterThanOrEqualTo(107),
  );

  final viewCount = await db.rawQuery(
    "SELECT COUNT(*) AS count FROM sqlite_master WHERE type = 'view'",
  );
  expect((viewCount.single['count'] as num).toInt(), 11);
  return db;
}

void main() {
  late Database db;
  late SqliteReportQueries reports;
  late String branchA;
  late String branchB;

  final range = ReportDateRange(
    from: DateTime(2026, 12, 1),
    through: DateTime(2026, 12, 31),
  );

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await _openFullRuntimeSchema();
    branchA = (await db.query(
      'branches',
      columns: ['id'],
      where: 'code = ?',
      whereArgs: ['BR01'],
      limit: 1,
    ))
        .single['id'] as String;

    await db.insert('branches', {
      'id': 'branch-report-b',
      'code': 'BR-REPORT-B',
      'name': 'فرع التقارير الثاني',
    });
    branchB = 'branch-report-b';

    await db.insert('parties', {
      'id': 'party-report-a',
      'branch_id': branchA,
      'name': 'مورد وعميل الفرع الأول',
      'party_type': 'BOTH',
    });
    await db.insert('parties', {
      'id': 'party-report-b',
      'branch_id': branchB,
      'name': 'طرف الفرع الثاني',
      'party_type': 'BOTH',
    });

    await db.insert('warehouses', {
      'id': 'warehouse-report-a',
      'branch_id': branchA,
      'code': 'WH-REPORT-A',
      'name': 'مخزن التقارير الأول',
    });
    await db.insert('warehouses', {
      'id': 'warehouse-report-b',
      'branch_id': branchB,
      'code': 'WH-REPORT-B',
      'name': 'مخزن التقارير الثاني',
    });

    await db.insert('products', {
      'id': 'product-report-a',
      'branch_id': branchA,
      'code': 'REPORT-A',
      'name': 'منتج التقارير الأول',
    });
    await db.insert('products', {
      'id': 'product-report-b',
      'branch_id': branchB,
      'code': 'REPORT-B',
      'name': 'منتج التقارير الثاني',
    });

    reports = SqliteReportQueries(
      db,
      readScaledMoney: ({
        required String table,
        required Map<String, Object?> primaryKey,
        required String column,
      }) =>
          ScaledMoneyStore.read(
        db,
        table: table,
        primaryKey: primaryKey,
        column: column,
      ),
    );
  });

  tearDown(() async => db.close());

  test(
    'runs report projections against the complete v8 schema plus v9/v10',
    () async {
      await db.insert('sales_invoices', {
        'id': 'sale-report-a',
        'branch_id': branchA,
        'invoice_no': 'REPORT-S-1',
        'invoice_date': '2026-12-10T09:00:00Z',
        'status': 'POSTED',
        'currency_code': 'YER',
        'party_id': 'party-report-a',
      });
      await db.insert('sales_invoice_items', {
        'id': 'sale-line-report-a',
        'invoice_id': 'sale-report-a',
        'product_id': 'product-report-a',
        'unit_name': 'حبة',
        'qty': 1,
        'conversion_factor': 1,
        'base_qty': 1,
        'unit_price': 10,
        'line_total': 10,
      });
      await db.insert('sales_invoices', {
        'id': 'sale-report-b',
        'branch_id': branchB,
        'invoice_no': 'REPORT-S-2',
        'invoice_date': '2026-12-11',
        'status': 'POSTED',
        'currency_code': 'YER',
        'party_id': 'party-report-b',
      });

      final sales = await reports.sales(
        branchId: branchA,
        range: range,
      );
      expect(sales, hasLength(1));
      expect(sales.single['invoice_no'], 'REPORT-S-1');
      expect(sales.single['line_count'], 1);
      expect(sales.single['party_name'], 'مورد وعميل الفرع الأول');

      await db.insert('sales_returns', {
        'id': 'return-report-a',
        'branch_id': branchA,
        'return_no': 'REPORT-R-1',
        'return_date': '2026-12-12',
        'original_invoice_id': 'sale-report-a',
        'party_id': 'party-report-a',
        'total_amount': 2,
      });
      await db.insert('sales_return_items', {
        'id': 'return-line-report-a',
        'return_id': 'return-report-a',
        'product_id': 'product-report-a',
        'unit_name': 'حبة',
        'qty': 1,
        'base_qty': 1,
        'unit_price': 2,
        'line_total': 2,
      });
      final returns = await reports.salesReturns(
        branchId: branchA,
        range: range,
      );
      expect(returns, hasLength(1));
      expect(returns.single['return_no'], 'REPORT-R-1');
      expect(returns.single['line_count'], 1);

      await db.insert('stock_batches', {
        'id': 'batch-report-a',
        'product_id': 'product-report-a',
        'warehouse_id': 'warehouse-report-a',
        'batch_no': 'REPORT-BATCH-A',
        'expiry_date': '2027-01-01',
        'qty_base': 3,
        'received_at': '2026-12-01',
      });
      await db.insert('stock_batches', {
        'id': 'batch-report-b',
        'product_id': 'product-report-b',
        'warehouse_id': 'warehouse-report-b',
        'batch_no': 'REPORT-BATCH-B',
        'expiry_date': '2027-01-02',
        'qty_base': 8,
        'received_at': '2026-12-02',
      });
      final batches = await reports.inventoryBatches(branchId: branchA);
      expect(batches, hasLength(1));
      expect(batches.single['batch_id'], 'batch-report-a');
      expect(batches.single['qty_base'], 3);

      await db.insert('purchase_invoices', {
        'id': 'purchase-report-a',
        'branch_id': branchA,
        'invoice_no': 'REPORT-P-1',
        'invoice_date': '2026-12-13',
        'status': 'DRAFT',
        'currency_code': 'YER',
        'party_id': 'party-report-a',
        'warehouse_id': 'warehouse-report-a',
      });
      await db.insert('purchase_invoice_items', {
        'id': 'purchase-line-report-a',
        'invoice_id': 'purchase-report-a',
        'product_id': 'product-report-a',
        'unit_name': 'حبة',
        'qty': 1,
        'conversion_factor': 1,
        'base_qty_total': 1,
        'unit_cost': 5,
        'effective_base_cost': 5,
        'line_total': 5,
      });
      final purchases = await reports.purchases(
        branchId: branchA,
        range: range,
      );
      expect(purchases, hasLength(1));
      expect(purchases.single['invoice_no'], 'REPORT-P-1');
      expect(purchases.single['supplier_name'], 'مورد وعميل الفرع الأول');
      expect(purchases.single['line_count'], 1);

      await db.insert('lah_alayh_ledger', {
        'id': 'ledger-report-a',
        'party_id': 'party-report-a',
        'entry_date': '2026-12-14',
        'description': 'حركة اختبار التقارير',
        'doc_type': 'SALE',
        'doc_id': 'sale-report-a',
        'doc_no': 'REPORT-S-1',
        'alayh_amount': 12.5,
        'lah_amount': 0,
        'currency_code': 'YER',
      });
      await db.transaction((txn) async {
        await ScaledMoneyStore.write(
          txn,
          table: 'lah_alayh_ledger',
          primaryKey: const {'id': 'ledger-report-a'},
          column: 'alayh_amount',
          valueScaled: 125000,
          currencyCode: 'YER',
        );
        await ScaledMoneyStore.write(
          txn,
          table: 'lah_alayh_ledger',
          primaryKey: const {'id': 'ledger-report-a'},
          column: 'lah_amount',
          valueScaled: 0,
          currencyCode: 'YER',
        );
      });

      final ledger = await reports.partyLedger(
        branchId: branchA,
        range: range,
      );
      expect(ledger, hasLength(1));
      expect(ledger.single['party_id'], 'party-report-a');
      expect(ledger.single['alayh_amount_scaled'], 125000);
      expect(ledger.single['lah_amount_scaled'], 0);
    },
  );

  test(
    'fails closed when a full-schema ledger row lacks sidecar money',
    () async {
      await db.insert('lah_alayh_ledger', {
        'id': 'ledger-unscaled-report',
        'party_id': 'party-report-a',
        'entry_date': '2026-12-15',
        'description': 'سجل غير مرحّل إلى مخزن المبالغ',
        'doc_type': 'SALE',
        'doc_id': 'missing-sidecar',
        'doc_no': 'UNSCALED',
        'alayh_amount': 1,
        'lah_amount': 0,
        'currency_code': 'YER',
      });

      await expectLater(
        reports.partyLedger(branchId: branchA, range: range),
        throwsA(isA<StateError>()),
      );
    },
  );
}
