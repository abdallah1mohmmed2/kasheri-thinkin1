import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/features/reports/data/sqlite_report_queries.dart';
import 'package:supermarket_erp/features/reports/domain/report_models.dart';

const _schemaPath = 'database/migrations/0001_initial_schema.sql';
const _reportTables = [
  'parties',
  'sales_invoices',
  'sales_invoice_items',
  'sales_returns',
  'sales_return_items',
  'warehouses',
  'products',
  'stock_batches',
  'purchase_invoices',
  'purchase_invoice_items',
  'lah_alayh_ledger',
];

Future<void> _installSchemaV8ReportTables(Database db) async {
  final schema = await File(_schemaPath).readAsString();
  for (final table in _reportTables) {
    final marker = 'CREATE TABLE $table (';
    final start = schema.indexOf(marker);
    if (start < 0) {
      throw StateError('Schema v8 is missing $marker');
    }
    final end = schema.indexOf('\n);', start);
    if (end < 0) {
      throw StateError('Schema v8 has an unterminated $table definition.');
    }
    await db.execute(schema.substring(start, end + 3));
  }
}

void main() {
  late Database db;
  late SqliteReportQueries reports;
  final range = ReportDateRange(
    from: DateTime(2026, 12, 1),
    through: DateTime(2026, 12, 31),
  );

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute('PRAGMA foreign_keys = OFF');
    await _installSchemaV8ReportTables(db);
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
    await db.insert('parties', {
      'id': 'party-a',
      'branch_id': 'branch-a',
      'name': 'عميل الفرع الأول',
      'party_type': 'CUSTOMER',
    });
    await db.insert('parties', {
      'id': 'party-b',
      'branch_id': 'branch-b',
      'name': 'عميل الفرع الثاني',
      'party_type': 'CUSTOMER',
    });
    await db.insert('warehouses', {
      'id': 'warehouse-a',
      'branch_id': 'branch-a',
      'code': 'WH-A',
      'name': 'مخزن الفرع الأول',
    });
    await db.insert('warehouses', {
      'id': 'warehouse-b',
      'branch_id': 'branch-b',
      'code': 'WH-B',
      'name': 'مخزن الفرع الثاني',
    });
    await db.insert('products', {
      'id': 'product-a',
      'branch_id': 'branch-a',
      'code': 'P-A',
      'name': 'منتج الفرع الأول',
    });
    await db.insert('products', {
      'id': 'product-b',
      'branch_id': 'branch-b',
      'code': 'P-B',
      'name': 'منتج الفرع الثاني',
    });
    reports = SqliteReportQueries(
      db,
      readScaledMoney: ({
        required String table,
        required Map<String, Object?> primaryKey,
        required String column,
      }) async {
        final rows = await db.query(
          'money_scaled_values',
          columns: ['value_scaled'],
          where: 'source_table = ? AND source_record_key = ? '
              'AND source_column = ?',
          whereArgs: [table, jsonEncode(primaryKey), column],
          limit: 1,
        );
        if (rows.isEmpty) {
          return null;
        }
        return (rows.single['value_scaled'] as num).toInt();
      },
    );
  });

  tearDown(() async => db.close());

  test('runs against canonical Schema v8 report table definitions', () async {
    await db.insert('sales_invoices', {
      'id': 'sale-a',
      'branch_id': 'branch-a',
      'invoice_no': 'S-1',
      'invoice_date': '2026-12-01T09:00:00Z',
      'status': 'POSTED',
      'currency_code': 'YER',
      'party_id': 'party-a',
    });
    await db.insert('sales_invoices', {
      'id': 'sale-b',
      'branch_id': 'branch-b',
      'invoice_no': 'S-2',
      'invoice_date': '2026-12-02',
      'status': 'POSTED',
      'currency_code': 'YER',
      'party_id': 'party-b',
    });
    await db.insert('sales_invoice_items', {
      'id': 'sale-line',
      'invoice_id': 'sale-a',
      'product_id': 'product-a',
      'unit_name': 'حبة',
      'qty': 1,
      'conversion_factor': 1,
      'base_qty': 1,
      'unit_price': 10,
      'line_total': 10,
    });
    await db.insert('sales_invoices', {
      'id': 'sale-cross-party',
      'branch_id': 'branch-a',
      'invoice_no': 'S-CROSS',
      'invoice_date': '2026-12-02',
      'status': 'POSTED',
      'currency_code': 'YER',
      'party_id': 'party-b',
    });
    final sales = await reports.sales(
      branchId: 'branch-a',
      range: range,
      status: 'POSTED',
    );
    expect(sales, hasLength(2));
    final sameBranchSale = sales.firstWhere(
      (row) => row['invoice_no'] == 'S-1',
    );
    expect(sameBranchSale['line_count'], 1);
    expect(sameBranchSale['party_name'], 'عميل الفرع الأول');
    expect(
      sales.any((row) => row['invoice_no'] == 'S-CROSS'),
      isTrue,
    );
    expect(
      sales.firstWhere((row) => row['invoice_no'] == 'S-CROSS')['party_name'],
      isNull,
    );

    await db.insert('sales_returns', {
      'id': 'return-a',
      'branch_id': 'branch-a',
      'return_no': 'R-1',
      'return_date': '2026-12-03',
      'original_invoice_id': 'sale-a',
      'party_id': 'party-a',
      'total_amount': 5,
    });
    await db.insert('sales_return_items', {
      'id': 'return-line',
      'return_id': 'return-a',
      'product_id': 'product-a',
      'unit_name': 'حبة',
      'qty': 1,
      'base_qty': 1,
      'unit_price': 5,
      'line_total': 5,
    });
    await db.insert('sales_returns', {
      'id': 'return-b',
      'branch_id': 'branch-b',
      'return_no': 'R-2',
      'return_date': '2026-12-04',
      'party_id': 'party-b',
      'total_amount': 3,
    });
    final returns = await reports.salesReturns(
      branchId: 'branch-a',
      range: range,
    );
    expect(returns, hasLength(1));
    expect(returns.single['return_no'], 'R-1');
    expect(returns.single['line_count'], 1);

    await db.insert('stock_batches', {
      'id': 'batch-a',
      'product_id': 'product-a',
      'warehouse_id': 'warehouse-a',
      'batch_no': 'B-1',
      'expiry_date': '2027-01-01',
      'qty_base': 4,
      'received_at': '2026-12-01',
    });
    await db.insert('stock_batches', {
      'id': 'batch-b',
      'product_id': 'product-b',
      'warehouse_id': 'warehouse-b',
      'batch_no': 'B-2',
      'expiry_date': '2027-01-02',
      'qty_base': 9,
      'received_at': '2026-12-02',
    });
    final batches = await reports.inventoryBatches(branchId: 'branch-a');
    expect(batches, hasLength(1));
    expect(batches.single['batch_no'], 'B-1');
    expect(batches.single['qty_base'], 4);

    await db.insert('purchase_invoices', {
      'id': 'purchase-a',
      'branch_id': 'branch-a',
      'invoice_no': 'P-1',
      'invoice_date': '2026-12-04',
      'status': 'POSTED',
      'currency_code': 'YER',
      'party_id': 'party-a',
      'warehouse_id': 'warehouse-a',
    });
    await db.insert('purchase_invoices', {
      'id': 'purchase-b',
      'branch_id': 'branch-b',
      'invoice_no': 'P-2',
      'invoice_date': '2026-12-05',
      'status': 'POSTED',
      'currency_code': 'YER',
      'party_id': 'party-b',
      'warehouse_id': 'warehouse-b',
    });
    await db.insert('purchase_invoice_items', {
      'id': 'purchase-line',
      'invoice_id': 'purchase-a',
      'product_id': 'product-a',
      'unit_name': 'حبة',
      'qty': 1,
      'conversion_factor': 1,
      'base_qty_total': 1,
      'unit_cost': 5,
      'effective_base_cost': 5,
      'line_total': 5,
    });
    await db.insert('purchase_invoices', {
      'id': 'purchase-cross-party',
      'branch_id': 'branch-a',
      'invoice_no': 'P-CROSS',
      'invoice_date': '2026-12-06',
      'status': 'POSTED',
      'currency_code': 'YER',
      'party_id': 'party-b',
      'warehouse_id': 'warehouse-a',
    });
    final purchases = await reports.purchases(
      branchId: 'branch-a',
      range: range,
    );
    expect(purchases, hasLength(1));
    expect(purchases.single['supplier_name'], 'عميل الفرع الأول');
    expect(purchases.single['line_count'], 1);
    expect(
      purchases.any((row) => row['invoice_no'] == 'P-CROSS'),
      isFalse,
    );

    await db.insert('lah_alayh_ledger', {
      'id': 'ledger-a',
      'party_id': 'party-a',
      'entry_date': '2026-12-05',
      'description': 'قيد',
      'doc_type': 'SALE',
      'doc_id': 'sale-a',
      'doc_no': 'S-1',
      'alayh_amount': 10,
      'lah_amount': 0,
      'currency_code': 'YER',
    });
    await db.insert('lah_alayh_ledger', {
      'id': 'ledger-b',
      'party_id': 'party-b',
      'entry_date': '2026-12-06',
      'description': 'قيد فرع آخر',
      'doc_type': 'SALE',
      'doc_id': 'sale-b',
      'doc_no': 'S-2',
      'alayh_amount': 20,
      'lah_amount': 0,
      'currency_code': 'YER',
    });
    for (final value in [
      ('ledger-a', 'alayh_amount', 100000),
      ('ledger-a', 'lah_amount', 0),
      ('ledger-b', 'alayh_amount', 200000),
      ('ledger-b', 'lah_amount', 0),
    ]) {
      await db.insert('money_scaled_values', {
        'source_table': 'lah_alayh_ledger',
        'source_record_key': '{"id":"${value.$1}"}',
        'source_column': value.$2,
        'currency_code': 'YER',
        'value_scaled': value.$3,
        'source_value_text': (value.$3 / 10000).toStringAsFixed(4),
        'scale': 10000,
        'migration_version': 9,
        'migrated_at': '2026-12-17T00:00:00Z',
      });
    }
    final ledger = await reports.partyLedger(
      branchId: 'branch-a',
      range: range,
      currencyCode: 'YER',
    );
    expect(ledger, hasLength(1));
    expect(ledger.single['doc_no'], 'S-1');
    expect(ledger.single['currency_code'], 'YER');
    expect(ledger.single['alayh_amount_scaled'], 100000);
    expect(ledger.single['lah_amount_scaled'], 0);
  });

  test('rejects party-ledger rows without scaled sidecar amounts', () async {
    await db.insert('lah_alayh_ledger', {
      'id': 'ledger-unscaled',
      'party_id': 'party-a',
      'entry_date': '2026-12-07',
      'description': 'قيد غير مرحّل',
      'doc_type': 'SALE',
      'doc_id': 'sale-unscaled',
      'doc_no': 'S-UNSCALED',
      'alayh_amount': 12.5,
      'lah_amount': 0,
      'currency_code': 'YER',
    });

    await expectLater(
      reports.partyLedger(branchId: 'branch-a', range: range),
      throwsA(isA<StateError>()),
    );
  });

  test('returns an empty list for a branch with no report rows', () async {
    final rows = await reports.sales(
      branchId: 'branch-empty',
      range: range,
    );
    expect(rows, isEmpty);
  });

  test('filters sales by inclusive dates and optional status', () async {
    for (final entry in [
      ('before', '2026-11-30', 'POSTED'),
      ('from', '2026-12-01', 'HELD'),
      ('through', '2026-12-31T23:59:59Z', 'POSTED'),
      ('after', '2027-01-01', 'POSTED'),
    ]) {
      await db.insert('sales_invoices', {
        'id': 'date-${entry.$1}',
        'branch_id': 'branch-a',
        'invoice_no': entry.$1,
        'invoice_date': entry.$2,
        'status': entry.$3,
        'currency_code': 'YER',
      });
    }

    final posted = await reports.sales(
      branchId: 'branch-a',
      range: range,
      status: 'POSTED',
    );
    expect(posted.map((row) => row['invoice_no']), ['through']);
    final allStatuses = await reports.sales(
      branchId: 'branch-a',
      range: range,
    );
    expect(
      allStatuses.map((row) => row['invoice_no']).toSet(),
      {'from', 'through'},
    );
  });

  test(
    'inventory filters preserve quantity and follow FEFO ordering',
    () async {
      for (final batch in [
        ('later', '2027-03-01', 2),
        ('earlier', '2027-01-01', 3),
        ('no-expiry', null, 4),
        ('zero', '2026-12-20', 0),
      ]) {
        await db.insert('stock_batches', {
          'id': batch.$1,
          'product_id': 'product-a',
          'warehouse_id': 'warehouse-a',
          'batch_no': batch.$1,
          'expiry_date': batch.$2,
          'qty_base': batch.$3,
          'received_at': '2026-12-01',
        });
      }
      final batches = await reports.inventoryBatches(
        branchId: 'branch-a',
        warehouseId: 'warehouse-a',
        productId: 'product-a',
      );
      expect(
        batches.map((row) => row['batch_no']),
        ['earlier', 'later', 'no-expiry'],
      );
      final includingZero = await reports.inventoryBatches(
        branchId: 'branch-a',
        positiveStockOnly: false,
      );
      expect(includingZero, hasLength(4));
    },
  );;

  test('rejects empty branch scope for every query', () async {
    expect(
      () => reports.sales(branchId: ' ', range: range),
      throwsArgumentError,
    );
    expect(
      () => reports.salesReturns(branchId: '', range: range),
      throwsArgumentError,
    );
    expect(
      () => reports.inventoryBatches(branchId: '  '),
      throwsArgumentError,
    );
    expect(
      () => reports.purchases(branchId: '', range: range),
      throwsArgumentError,
    );
    expect(
      () => reports.partyLedger(branchId: '', range: range),
      throwsArgumentError,
    );
  });

  test(
    'applies inclusive date and status filters to purchases and returns',
    () async {
      for (final entry in [
        ('before', '2026-11-30', 'POSTED'),
        ('from', '2026-12-01T00:00:00Z', 'DRAFT'),
        ('through', '2026-12-31T23:59:59Z', 'POSTED'),
        ('after', '2027-01-01', 'POSTED'),
      ]) {
        await db.insert('purchase_invoices', {
          'id': 'purchase-edge-${entry.$1}',
          'branch_id': 'branch-a',
          'invoice_no': 'PE-${entry.$1}',
          'invoice_date': entry.$2,
          'status': entry.$3,
          'currency_code': 'YER',
          'party_id': 'party-a',
        });
      }

      final postedPurchases = await reports.purchases(
        branchId: 'branch-a',
        range: range,
        status: 'POSTED',
      );
      expect(
        postedPurchases.map((row) => row['invoice_no']),
        ['PE-through'],
      );
      final allPurchases = await reports.purchases(
        branchId: 'branch-a',
        range: range,
      );
      expect(
        allPurchases.map((row) => row['invoice_no']).toSet(),
        {'PE-from', 'PE-through'},
      );

      for (final entry in [
        ('before', '2026-11-30'),
        ('from', '2026-12-01T00:00:00Z'),
        ('through', '2026-12-31T23:59:59Z'),
        ('after', '2027-01-01'),
      ]) {
        await db.insert('sales_returns', {
          'id': 'return-edge-${entry.$1}',
          'branch_id': 'branch-a',
          'return_no': 'RE-${entry.$1}',
          'return_date': entry.$2,
          'party_id': 'party-a',
          'total_amount': 1,
        });
      }
      final returns = await reports.salesReturns(
        branchId: 'branch-a',
        range: range,
      );
      expect(
        returns.map((row) => row['return_no']).toSet(),
        {'RE-from', 'RE-through'},
      );
    },
  );;

  test(
    'excludes soft-deleted sales but preserves nullable party metadata',
    () async {
      await db.insert('sales_invoices', {
        'id': 'sale-visible',
        'branch_id': 'branch-a',
        'invoice_no': 'VISIBLE',
        'invoice_date': '2026-12-10',
        'status': 'POSTED',
        'currency_code': 'YER',
        'party_id': 'party-a',
      });
      await db.insert('sales_invoices', {
        'id': 'sale-deleted',
        'branch_id': 'branch-a',
        'invoice_no': 'DELETED',
        'invoice_date': '2026-12-10',
        'status': 'POSTED',
        'currency_code': 'YER',
        'deleted_at': '2026-12-11',
      });
      await db.insert('sales_invoices', {
        'id': 'sale-null-party',
        'branch_id': 'branch-a',
        'invoice_no': 'NO-PARTY',
        'invoice_date': '2026-12-10',
        'status': 'POSTED',
        'currency_code': 'YER',
        'party_id': 'missing-party',
      });

      final rows = await reports.sales(branchId: 'branch-a', range: range);
      expect(
        rows.map((row) => row['invoice_no']).toSet(),
        {
          'VISIBLE',
          'NO-PARTY',
        },
      );
    },
  );

  test('reads party balances through finance contract per currency', () async {
    for (final entry in [
      ('ledger-y', 'YER', 10, 0),
      ('ledger-u', 'USD', 0, 4),
    ]) {
      await db.insert('lah_alayh_ledger', {
        'id': entry.$1,
        'party_id': 'party-a',
        'entry_date': '2026-12-05',
        'description': 'قيد',
        'doc_type': 'SALE',
        'doc_id': 'sale-a',
        'doc_no': entry.$1,
        'alayh_amount': entry.$3,
        'lah_amount': entry.$4,
        'currency_code': entry.$2,
      });
    }
    await db.insert('lah_alayh_ledger', {
      'id': 'ledger-other-branch',
      'party_id': 'party-b',
      'entry_date': '2026-12-05',
      'description': 'قيد فرع آخر',
      'doc_type': 'SALE',
      'doc_id': 'sale-b',
      'doc_no': 'OTHER',
      'alayh_amount': 999,
      'lah_amount': 0,
      'currency_code': 'YER',
    });

    final calls = <String>[];
    final rows = await reports.partyBalances(
      branchId: 'branch-a',
      readSignedBalance: ({
        required String partyId,
        required String currencyCode,
        required String branchId,
      }) async {
        calls.add('$partyId:$currencyCode:$branchId');
        return currencyCode == 'YER' ? -100000 : 40000;
      },
    );

    expect(calls, ['party-a:USD:branch-a', 'party-a:YER:branch-a']);
    expect(rows, hasLength(2));
    expect(
      rows.map((row) => row['currency_code']).toSet(),
      {'YER', 'USD'},
    );
    expect(
      rows.map((row) => row['balance_scaled']).toSet(),
      {-100000, 40000},
    );
    expect(rows.every((row) => row['party_id'] == 'party-a'), isTrue);
    expect(
      rows.every((row) => row['party_name'] == 'عميل الفرع الأول'),
      isTrue,
    );
  });

  test('rejects empty branch scope for party balances', () async {
    expect(
      () => reports.partyBalances(
        branchId: '',
        readSignedBalance: ({
          required String partyId,
          required String currencyCode,
          required String branchId,
        }) async => 0,
      ),
      throwsArgumentError,
    );
  });
}
