import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/features/purchasing/data/purchase_invoice_draft_items_repository.dart';

void main() {
  late Database db;
  late PurchaseInvoiceDraftItemsRepository repository;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute('PRAGMA foreign_keys = ON');
    await db.execute('''
      CREATE TABLE purchase_invoices (
        id TEXT PRIMARY KEY,
        branch_id TEXT NOT NULL,
        status TEXT NOT NULL,
        subtotal REAL NOT NULL DEFAULT 0,
        discount_amount REAL NOT NULL DEFAULT 0,
        net_total REAL NOT NULL DEFAULT 0,
        paid_total REAL NOT NULL DEFAULT 0,
        cash_account_id TEXT,
        journal_entry_id TEXT,
        deleted_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE purchase_invoice_items (
        id TEXT PRIMARY KEY,
        invoice_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        quantity REAL NOT NULL DEFAULT 0,
        unit_cost REAL NOT NULL DEFAULT 0,
        line_total REAL NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE products (
        id TEXT PRIMARY KEY,
        branch_id TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        base_unit_name TEXT NOT NULL DEFAULT 'حبة',
        deleted_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE product_units_barcodes (
        id TEXT PRIMARY KEY,
        product_id TEXT NOT NULL REFERENCES products(id),
        unit_name TEXT NOT NULL,
        conversion_factor REAL NOT NULL,
        deleted_at TEXT
      )
    ''');
    await db.insert('purchase_invoices', {
      'id': 'draft-a',
      'branch_id': 'branch-a',
      'status': 'DRAFT',
    });
    await db.insert('purchase_invoices', {
      'id': 'draft-b',
      'branch_id': 'branch-b',
      'status': 'DRAFT',
    });
    await db.insert('purchase_invoices', {
      'id': 'posted-a',
      'branch_id': 'branch-a',
      'status': 'POSTED',
    });
    await db.insert('products', {
      'id': 'product-a',
      'branch_id': 'branch-a',
      'is_active': 1,
    });
    await db.insert('products', {
      'id': 'product-global',
      'branch_id': null,
      'is_active': 1,
    });
    await db.insert('products', {
      'id': 'product-b',
      'branch_id': 'branch-b',
      'is_active': 1,
    });
    await db.insert('products', {
      'id': 'product-inactive',
      'branch_id': 'branch-a',
      'is_active': 0,
    });
    await db.insert('product_units_barcodes', {
      'id': 'unit-a',
      'product_id': 'product-a',
      'unit_name': 'كرتون',
      'conversion_factor': 12.0,
    });
    await db.insert('product_units_barcodes', {
      'id': 'unit-global',
      'product_id': 'product-global',
      'unit_name': 'حبة',
      'conversion_factor': 1.0,
    });
    repository = PurchaseInvoiceDraftItemsRepository(db);
  });

  tearDown(() => db.close());

  test('returns no items and a zero total for an empty draft', () async {
    expect(
      await repository.list(
        branchId: 'branch-a',
        invoiceId: 'draft-a',
      ),
      isEmpty,
    );
    expect(
      await repository.totalScaled(
        branchId: 'branch-a',
        invoiceId: 'draft-a',
      ),
      0,
    );
  });

  test('stores draft items and computes integer-scaled totals', () async {
    final item = await repository.add(
      branchId: 'branch-a',
      invoiceId: 'draft-a',
      productId: 'product-a',
      unitId: 'unit-a',
      unitName: 'كرتون',
      quantityScaled: 25000,
      bonusQuantityScaled: 5000,
      conversionFactorScaled: 120000,
      unitCostScaled: 12500,
      discountAmountScaled: 2500,
      batchNo: 'B-2026',
      expiryDate: '2027-06-30',
    );

    expect(item.quantityScaled, 25000);
    expect(item.bonusQuantityScaled, 5000);
    expect(item.conversionFactorScaled, 120000);
    expect(item.lineTotalScaled, 28750);
    expect(
      await repository.totalScaled(
        branchId: 'branch-a',
        invoiceId: 'draft-a',
      ),
      28750,
    );
    expect(
      await repository.list(
        branchId: 'branch-a',
        invoiceId: 'draft-a',
      ),
      hasLength(1),
    );

    final header = (await db.query(
      'purchase_invoices',
      where: 'id = ?',
      whereArgs: ['draft-a'],
    ))
        .single;
    expect(header.keys, contains('status'));
    expect(header['status'], 'DRAFT');
    expect(header['subtotal'], 0);
    expect(header['discount_amount'], 0);
    expect(header['net_total'], 0);
    expect(header['paid_total'], 0);
    expect(header['cash_account_id'], isNull);
    expect(header['journal_entry_id'], isNull);
    expect(await db.query('purchase_invoice_items'), isEmpty);
  });

  test('accepts a shared catalog product with a matching unit', () async {
    final item = await repository.add(
      branchId: 'branch-a',
      invoiceId: 'draft-a',
      productId: 'product-global',
      unitId: 'unit-global',
      unitName: 'حبة',
      quantityScaled: 10000,
      conversionFactorScaled: 10000,
      unitCostScaled: 30000,
    );
    expect(item.productId, 'product-global');
  });

  test('rejects products from another branch and inactive products', () async {
    for (final productId in ['product-b', 'product-inactive', 'missing']) {
      await expectLater(
        repository.add(
          branchId: 'branch-a',
          invoiceId: 'draft-a',
          productId: productId,
          unitName: 'حبة',
          quantityScaled: 10000,
          conversionFactorScaled: 10000,
          unitCostScaled: 100,
        ),
        throwsArgumentError,
      );
    }
    expect(await db.query('purchase_invoice_draft_items'), isEmpty);
  });

  test('rejects non-draft invoices and cross-branch invoice access', () async {
    for (final invoiceId in ['draft-b', 'posted-a', 'missing']) {
      await expectLater(
        repository.add(
          branchId: 'branch-a',
          invoiceId: invoiceId,
          productId: 'product-a',
          unitName: 'حبة',
          quantityScaled: 10000,
          conversionFactorScaled: 10000,
          unitCostScaled: 100,
        ),
        throwsArgumentError,
      );
    }
    expect(await db.query('purchase_invoice_draft_items'), isEmpty);
  });

  test('rejects a unit belonging to a different product', () async {
    await expectLater(
      repository.add(
        branchId: 'branch-a',
        invoiceId: 'draft-a',
        productId: 'product-a',
        unitId: 'unit-global',
        unitName: 'حبة',
        quantityScaled: 10000,
        conversionFactorScaled: 10000,
        unitCostScaled: 100,
      ),
      throwsArgumentError,
    );
  });

  test('rejects invalid quantity, conversion, discount and expiry', () async {
    final invalidCases = [
      {'quantity': 0, 'conversion': 10000, 'cost': 100, 'discount': 0},
      {'quantity': 10000, 'conversion': 0, 'cost': 100, 'discount': 0},
      {'quantity': 10000, 'conversion': 10000, 'cost': 100, 'discount': -1},
      {'quantity': 10000, 'conversion': 10000, 'cost': 100, 'discount': 1000},
    ];
    for (var i = 0; i < invalidCases.length; i++) {
      final values = invalidCases[i];
      await expectLater(
        repository.add(
          branchId: 'branch-a',
          invoiceId: 'draft-a',
          productId: 'product-a',
          unitName: 'حبة',
          quantityScaled: values['quantity']!,
          conversionFactorScaled: values['conversion']!,
          unitCostScaled: values['cost']!,
          discountAmountScaled: values['discount']!,
          expiryDate: null,
        ),
        throwsArgumentError,
      );
    }
    await expectLater(
      repository.add(
        branchId: 'branch-a',
        invoiceId: 'draft-a',
        productId: 'product-a',
        unitName: 'حبة',
        quantityScaled: 10000,
        conversionFactorScaled: 10000,
        unitCostScaled: 100,
        expiryDate: 'not-a-date',
      ),
      throwsArgumentError,
    );
    expect(await db.query('purchase_invoice_draft_items'), isEmpty);
  });

  test('rejects a conversion factor that disagrees with the selected unit',
      () async {
    await expectLater(
      repository.add(
        branchId: 'branch-a',
        invoiceId: 'draft-a',
        productId: 'product-a',
        unitId: 'unit-a',
        unitName: 'كرتون',
        quantityScaled: 10000,
        conversionFactorScaled: 10000,
        unitCostScaled: 100,
      ),
      throwsArgumentError,
    );
    expect(await db.query('purchase_invoice_draft_items'), isEmpty);
  });

  test('updates and removes an item without posting anything', () async {
    final item = await repository.add(
      branchId: 'branch-a',
      invoiceId: 'draft-a',
      productId: 'product-a',
      unitName: 'حبة',
      quantityScaled: 10000,
      conversionFactorScaled: 10000,
      unitCostScaled: 20000,
    );
    final updated = await repository.update(
      branchId: 'branch-a',
      invoiceId: 'draft-a',
      itemId: item.id,
      productId: 'product-a',
      unitName: 'حبة',
      quantityScaled: 20000,
      conversionFactorScaled: 10000,
      unitCostScaled: 20000,
    );
    expect(updated.lineTotalScaled, 40000);
    expect(
      await repository.totalScaled(
        branchId: 'branch-a',
        invoiceId: 'draft-a',
      ),
      40000,
    );
    expect(
      await repository.remove(
        branchId: 'branch-a',
        invoiceId: 'draft-a',
        itemId: item.id,
      ),
      isTrue,
    );
    expect(
      await repository.totalScaled(
        branchId: 'branch-a',
        invoiceId: 'draft-a',
      ),
      0,
    );
  });

  test('rejects draft totals that exceed signed SQLite INTEGER', () async {
    await repository.add(
      branchId: 'branch-a',
      invoiceId: 'draft-a',
      productId: 'product-a',
      unitName: 'حبة',
      quantityScaled: 0x7fffffffffffffff,
      conversionFactorScaled: 10000,
      unitCostScaled: 10000,
    );
    await repository.add(
      branchId: 'branch-a',
      invoiceId: 'draft-a',
      productId: 'product-a',
      unitName: 'حبة',
      quantityScaled: 10000,
      conversionFactorScaled: 10000,
      unitCostScaled: 10000,
    );
    await expectLater(
      repository.totalScaled(
        branchId: 'branch-a',
        invoiceId: 'draft-a',
      ),
      throwsArgumentError,
    );
  });
}
