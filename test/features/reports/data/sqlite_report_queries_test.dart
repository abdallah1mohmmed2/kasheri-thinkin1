import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/features/reports/data/sqlite_report_queries.dart';
import 'package:supermarket_erp/features/reports/domain/report_models.dart';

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
    const ddl = [
      'CREATE TABLE parties (id TEXT, branch_id TEXT, name TEXT)',
      '''
      CREATE TABLE sales_invoices (
        id TEXT, branch_id TEXT, invoice_no TEXT, invoice_date TEXT,
        status TEXT, currency_code TEXT, party_id TEXT, deleted_at TEXT
      )
      ''',
      'CREATE TABLE sales_invoice_items (id TEXT, invoice_id TEXT)',
      '''
      CREATE TABLE sales_returns (
        id TEXT, branch_id TEXT, return_no TEXT, return_date TEXT,
        original_invoice_id TEXT, party_id TEXT
      )
      ''',
      'CREATE TABLE sales_return_items (id TEXT, return_id TEXT)',
      '''
      CREATE TABLE warehouses (
        id TEXT, branch_id TEXT, name TEXT, deleted_at TEXT
      )
      ''',
      'CREATE TABLE products (id TEXT, name TEXT)',
      '''
      CREATE TABLE stock_batches (
        id TEXT, product_id TEXT, warehouse_id TEXT, batch_no TEXT,
        expiry_date TEXT, qty_base REAL, received_at TEXT
      )
      ''',
      '''
      CREATE TABLE purchase_invoices (
        id TEXT, branch_id TEXT, invoice_no TEXT, invoice_date TEXT,
        status TEXT, currency_code TEXT, party_id TEXT, warehouse_id TEXT,
        deleted_at TEXT
      )
      ''',
      'CREATE TABLE purchase_invoice_items (id TEXT, invoice_id TEXT)',
      '''
      CREATE TABLE lah_alayh_ledger (
        id TEXT, party_id TEXT, entry_date TEXT, description TEXT,
        doc_type TEXT, doc_id TEXT, doc_no TEXT, alayh_amount REAL,
        lah_amount REAL, currency_code TEXT
      )
      ''',
    ];
    for (final sql in ddl) {
      await db.execute(sql);
    }
    await db.insert('parties', {
      'id': 'party-a',
      'branch_id': 'branch-a',
      'name': 'عميل الفرع الأول',
    });
    await db.insert('parties', {
      'id': 'party-b',
      'branch_id': 'branch-b',
      'name': 'عميل الفرع الثاني',
    });
    await db.insert('warehouses', {
      'id': 'warehouse-a',
      'branch_id': 'branch-a',
      'name': 'المخزن',
    });
    await db.insert('products', {'id': 'product-a', 'name': 'منتج'});
    reports = SqliteReportQueries(db);
  });

  tearDown(() async => db.close());

  test(
    'queries sales, returns, inventory, purchases and party ledger',
    () async {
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
      });
      final sales = await reports.sales(
        branchId: 'branch-a',
        range: range,
        status: 'POSTED',
      );
      expect(sales, hasLength(1));
      expect(sales.single['invoice_no'], 'S-1');
      expect(sales.single['line_count'], 1);
  
      await db.insert('sales_returns', {
        'id': 'return-a',
        'branch_id': 'branch-a',
        'return_no': 'R-1',
        'return_date': '2026-12-03',
        'original_invoice_id': 'sale-a',
        'party_id': 'party-a',
      });
      final returns = await reports.salesReturns(
        branchId: 'branch-a',
        range: range,
      );
      expect(returns.single['return_no'], 'R-1');
  
      await db.insert('stock_batches', {
        'id': 'batch-a',
        'product_id': 'product-a',
        'warehouse_id': 'warehouse-a',
        'batch_no': 'B-1',
        'expiry_date': '2027-01-01',
        'qty_base': 4,
        'received_at': '2026-12-01',
      });
      final batches = await reports.inventoryBatches(branchId: 'branch-a');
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
      await db.insert('purchase_invoice_items', {
        'id': 'purchase-line',
        'invoice_id': 'purchase-a',
      });
      final purchases = await reports.purchases(
        branchId: 'branch-a',
        range: range,
      );
      expect(purchases.single['supplier_name'], 'عميل الفرع الأول');
      expect(purchases.single['line_count'], 1);
  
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
      final ledger = await reports.partyLedger(
        branchId: 'branch-a',
        range: range,
        partyId: 'party-a',
        currencyCode: 'YER',
      );
      expect(ledger.single['doc_no'], 'S-1');
  });

  test('rejects empty branch scope', () {
    expect(
      () => reports.sales(branchId: ' ', range: range),
      throwsArgumentError,
    );
  });
}
