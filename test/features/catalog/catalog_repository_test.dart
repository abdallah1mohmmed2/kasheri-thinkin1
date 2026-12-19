import 'dart:io';

import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:supermarket_erp/core/database/branch_session_service.dart';
import 'package:supermarket_erp/core/database/database_transaction_runner.dart';
import 'package:supermarket_erp/features/catalog/application/catalog_service.dart';
import 'package:supermarket_erp/features/catalog/data/catalog_repository.dart';
import 'package:supermarket_erp/features/catalog/domain/catalog_models.dart';
import 'package:supermarket_erp/features/catalog/domain/catalog_validation.dart';
import 'package:supermarket_erp/features/catalog/presentation/catalog_screen.dart';

void main() {
  late Database database;
  late CatalogService service;
  late BranchSessionContext session;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        onCreate: (db, version) async {
          await _createCatalogFixture(db);
        },
        version: 1,
      ),
    );
    await database.insert('branches', {'id': 'branch-1', 'is_active': 1});
    await database.insert('users', {'id': 'user-1', 'is_active': 1});
    await database.insert('user_branch_memberships', {
      'user_id': 'user-1',
      'branch_id': 'branch-1',
      'is_active': 1,
    });
    await database.insert('active_branch_sessions', {
      'id': 'session-1',
      'user_id': 'user-1',
      'branch_id': 'branch-1',
      'is_active': 1,
      'ended_at': null,
      'device_id': null,
      'last_seen_at': '2026-12-16T00:00:00Z',
    });
    session = const BranchSessionContext(
      sessionId: 'session-1',
      userId: 'user-1',
      branchId: 'branch-1',
    );
    service = CatalogService(
      repository: CatalogRepository(
        database: database,
        transactionRunner: DatabaseTransactionRunner(database),
        session: session,
      ),
    );
  });

  tearDown(() async {
    await database.close();
  });

  test('catalog writes persist exact scaled prices and audit atomically',
      () async {
    final product = CatalogProduct(
      branchId: 'branch-1',
      code: 'MONEY-1',
      name: 'صنف مالي',
      pricingCurrencyCode: 'YER',
      avgCostScaled: 123456,
    );
    await service.createProduct(product, baseBarcode: '6291234567894');
    await service.saveUnit(CatalogUnit(
      productId: product.id,
      unitName: 'علبة',
      conversionFactor: 6,
      barcode: '6291234567895',
      retailPriceScaled: 199950,
      wholesalePriceScaled: 180000,
      purchasePriceScaled: 150000,
    ));
    final details = (await service.getProduct(product.id))!;
    expect(details.product.avgCostScaled, 123456);
    final unit = details.units.singleWhere((value) => value.unitName == 'علبة');
    expect(unit.retailPriceScaled, 199950);
    expect(unit.wholesalePriceScaled, 180000);
    expect(unit.purchasePriceScaled, 150000);
    final listedUnit = (await service.listUnits(product.id))
        .singleWhere((value) => value.id == unit.id);
    expect(listedUnit.retailPriceScaled, 199950);
    expect(listedUnit.wholesalePriceScaled, 180000);
    expect(listedUnit.purchasePriceScaled, 150000);
    final legacy = await database.query('product_units_barcodes',
        columns: ['retail_price'], where: 'id = ?', whereArgs: [unit.id]);
    expect((legacy.single['retail_price'] as num).toString(), '19.995');
    final sidecar = await database.query('money_scaled_values',
        where: 'source_table = ? AND source_column = ?',
        whereArgs: ['product_units_barcodes', 'retail_price']);
    final savedPrice =
        sidecar.singleWhere((row) => row['value_scaled'] == 199950);
    expect(savedPrice['currency_code'], 'YER');
    expect(await database.query('audit_logs'), isNotEmpty);
    await expectLater(
      service.updateProduct(CatalogProduct(
        id: product.id,
        branchId: product.branchId,
        code: product.code,
        name: product.name,
        baseUnitName: product.baseUnitName,
        pricingCurrencyCode: 'USD',
        avgCostScaled: product.avgCostScaled,
      )),
      throwsA(isA<CatalogConflictException>()),
    );
  });

  test('catalog business write rolls back when audit append fails', () async {
    await database.execute('''
      CREATE TRIGGER reject_catalog_audit
      BEFORE INSERT ON audit_logs
      WHEN NEW.action = 'CATALOG_PRODUCT_CREATED'
      BEGIN
        SELECT RAISE(ABORT, 'simulated audit failure');
      END
    ''');
    final product = _product(code: 'ROLLBACK-1', name: 'يجب ألا يحفظ');
    await expectLater(service.createProduct(product), throwsA(anything));
    expect(
        await database
            .query('products', where: 'id = ?', whereArgs: [product.id]),
        isEmpty);
    expect(
        await database.query('money_scaled_values',
            where: 'source_table = ? AND source_column = ?',
            whereArgs: ['products', 'avg_cost']),
        isEmpty);
  });

  test('revoked branch session rejects catalog writes', () async {
    await database.update(
        'active_branch_sessions', {'is_active': 0, 'ended_at': 'now'},
        where: 'id = ?', whereArgs: ['session-1']);
    final product = _product(code: 'REVOKED-1', name: 'مرفوض');
    await expectLater(
        service.createProduct(product), throwsA(isA<StateError>()));
    expect(
        await database
            .query('products', where: 'id = ?', whereArgs: [product.id]),
        isEmpty);
  });

  test('creates and retrieves a product with its base unit', () async {
    final product = _product(code: 'P-001', name: 'أرز');
    await service.createProduct(product);

    final details = await service.getProduct(product.id);

    expect(details, isNotNull);
    expect(details!.product.name, 'أرز');
    expect(details.units, hasLength(1));
    expect(details.units.single.isBaseUnit, isTrue);
    expect(details.units.single.conversionFactor, 1);
  });

  test('searches by product name, code and unit barcode', () async {
    final product = _product(code: 'RICE-01', name: 'أرز بسمتي');
    await service.createProduct(product, baseBarcode: '6291234567890');

    expect(await service.searchProducts('بسمتي'), hasLength(1));
    expect(await service.searchProducts('RICE-01'), hasLength(1));
    expect(await service.findByBarcode('6291234567890'), isNotNull);
  });

  test('database rejects duplicate product codes', () async {
    await service.createProduct(_product(code: 'DUP-1', name: 'صنف أول'));

    await expectLater(
      service.createProduct(_product(code: 'DUP-1', name: 'صنف ثان')),
      throwsA(isA<CatalogConflictException>()),
    );
  });

  test('database rejects duplicate active barcodes', () async {
    await service.createProduct(
      _product(code: 'BAR-1', name: 'صنف أول'),
      baseBarcode: '6291234567890',
    );

    await expectLater(
      service.createProduct(
        _product(code: 'BAR-2', name: 'صنف ثان'),
        baseBarcode: '6291234567890',
      ),
      throwsA(isA<CatalogConflictException>()),
    );
  });

  test('prevents category hierarchy cycles', () async {
    final root = CatalogCategory(id: 'root', name: 'مواد غذائية');
    final child = CatalogCategory(id: 'child', name: 'حبوب', parentId: root.id);
    await service.saveCategory(root);
    await service.saveCategory(child);

    await expectLater(
      service.saveCategory(
        CatalogCategory(id: root.id, name: root.name, parentId: child.id),
      ),
      throwsA(isA<CatalogConflictException>()),
    );
  });

  test('validates unit conversion and saves alternate units', () async {
    final product = _product(code: 'UNIT-1', name: 'مياه');
    await service.createProduct(product);
    final unit = CatalogUnit(
      productId: product.id,
      unitName: 'كرتون',
      conversionFactor: 12,
      barcode: '6291234567891',
      isDefaultSale: true,
    );
    await service.saveUnit(unit);

    final units = await service.listUnits(product.id);
    expect(units, hasLength(2));
    expect(units.any((item) => item.unitName == 'كرتون'), isTrue);

    await expectLater(
      service.saveUnit(
        CatalogUnit(
          productId: product.id,
          unitName: 'عبوة',
          conversionFactor: 0,
        ),
      ),
      throwsA(isA<CatalogValidationException>()),
    );
  });

  test('catalog reads are restricted to the repository branch', () async {
    await service.createProduct(_product(code: 'LOCAL-1', name: 'محلي'));
    await database.insert('products', {
      'id': 'other-product',
      'branch_id': 'branch-2',
      'code': 'OTHER-1',
      'name': 'فرع آخر',
      'base_unit_name': 'حبة',
    });

    final results = await service.searchProducts('');

    expect(results.map((item) => item.code), ['LOCAL-1']);
    expect(await service.getProduct('other-product'), isNull);
  });

  testWidgets(
    'catalog screen renders RTL catalog actions',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: CatalogScreen(
              service: service,
              reader: _FakeCatalogReader(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('إدارة الأصناف'), findsOneWidget);
      expect(find.text('صنف جديد'), findsOneWidget);
      expect(find.text('لا توجد أصناف بعد'), findsOneWidget);
      await tester.tap(find.text('صنف جديد'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('إضافة صنف'), findsOneWidget);
    },
  );

  testWidgets(
    'catalog status chips isolate inactive products',
    (tester) async {
      final active = _product(code: 'ACTIVE-UI', name: 'صنف نشط');
      final inactive = _product(code: 'INACTIVE-UI', name: 'صنف متوقف');

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: CatalogScreen(
              service: service,
              reader: _FakeCatalogReader(
                products: [
                  active,
                  CatalogProduct(
                    id: inactive.id,
                    branchId: inactive.branchId,
                    code: inactive.code,
                    name: inactive.name,
                    baseUnitName: inactive.baseUnitName,
                    isActive: false,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('صنف نشط'), findsOneWidget);
      expect(find.text('صنف متوقف'), findsOneWidget);
      await tester.tap(find.text('المتوقفة'));
      await tester.pump();

      expect(find.text('صنف متوقف'), findsOneWidget);
      expect(find.text('صنف نشط'), findsNothing);
      await tester.tap(find.text('النشطة'));
      await tester.pump();

      expect(find.text('صنف نشط'), findsOneWidget);
      expect(find.text('صنف متوقف'), findsNothing);
    },
  );

  test('loads active currencies and rejects negative scaled prices', () async {
    expect(await service.listActiveCurrencyCodes(), ['SAR', 'USD', 'YER']);
    final product = _product(code: 'NEGATIVE-MONEY', name: 'صنف');
    await service.createProduct(product);
    await expectLater(
      service.saveUnit(CatalogUnit(
        productId: product.id,
        unitName: 'كرتون',
        conversionFactor: 6,
        retailPriceScaled: -1,
      )),
      throwsA(isA<CatalogValidationException>()),
    );
  });

  test('validates barcode length and scale PLU', () async {
    await expectLater(
      service.createProduct(
        CatalogProduct(
          branchId: 'branch-1',
          code: 'BAD-PLU',
          name: 'صنف موزون',
          isScaleItem: true,
          scalePluCode: '123',
        ),
      ),
      throwsA(isA<CatalogValidationException>()),
    );
    await expectLater(
      service.createProduct(
        _product(code: 'BAD-BAR', name: 'باركود غير صحيح'),
        baseBarcode: 'ABC123',
      ),
      throwsA(isA<CatalogValidationException>()),
    );
  });

  test('updates product and allows reactivation', () async {
    final product = _product(code: 'EDIT-1', name: 'اسم قديم');
    await service.createProduct(product);
    await service.updateProduct(
      CatalogProduct(
        id: product.id,
        branchId: product.branchId,
        code: product.code,
        name: 'اسم جديد',
        baseUnitName: product.baseUnitName,
      ),
    );
    await service.setProductActive(product.id, false);
    expect(await service.searchProducts('', activeOnly: false), hasLength(1));
    await service.setProductActive(product.id, true);
    expect((await service.getProduct(product.id))!.product.name, 'اسم جديد');
  });

  test(
    'reassigns the base unit atomically and prevents archiving it',
    () async {
      final product = _product(code: 'BASE-1', name: 'صنف الوحدات');
      await service.createProduct(product);
      final carton = CatalogUnit(
        productId: product.id,
        unitName: 'كرتون',
        conversionFactor: 1,
        isBaseUnit: true,
      );
      await service.saveUnit(carton);

      final units = await service.listUnits(product.id);
      expect(units.singleWhere((unit) => unit.isBaseUnit).unitName, 'كرتون');
      expect(
        (await service.getProduct(product.id))!.product.baseUnitName,
        'كرتون',
      );
      await expectLater(
        service.archiveUnit(units.singleWhere((unit) => unit.isBaseUnit).id),
        throwsA(isA<CatalogConflictException>()),
      );
    },
  );

  test('rejects duplicate category names under the same parent', () async {
    await service.saveCategory(CatalogCategory(id: 'cat-a', name: 'مشروبات'));
    await expectLater(
      service.saveCategory(CatalogCategory(id: 'cat-b', name: 'مشروبات')),
      throwsA(isA<CatalogConflictException>()),
    );
  });

  test('edits categories and protects categories linked to products', () async {
    await service.saveCategory(
      CatalogCategory(id: 'cat-edit', name: 'مشروبات'),
    );
    await service.saveCategory(
      CatalogCategory(id: 'cat-edit', name: 'مشروبات باردة'),
    );
    final categories = await service.listCategories();
    expect(categories.single.name, 'مشروبات باردة');

    final product = CatalogProduct(
      branchId: 'branch-1',
      code: 'CATEGORY-1',
      name: 'مياه',
      categoryId: 'cat-edit',
    );
    await service.createProduct(product);
    await expectLater(
      service.archiveCategory('cat-edit'),
      throwsA(isA<CatalogConflictException>()),
    );
  });

  test('edits an alternate unit and its barcode', () async {
    final product = _product(code: 'UNIT-EDIT', name: 'منظف');
    await service.createProduct(product);
    await service.saveUnit(
      CatalogUnit(
        productId: product.id,
        unitName: 'كرتون',
        conversionFactor: 6,
        barcode: '6291234567892',
      ),
    );
    final carton = (await service.listUnits(product.id))
        .singleWhere((unit) => unit.unitName == 'كرتون');
    await service.saveUnit(
      CatalogUnit(
        id: carton.id,
        productId: product.id,
        unitName: 'صندوق',
        conversionFactor: 12,
        barcode: '6291234567893',
      ),
    );

    final updated = await service.listUnits(product.id);
    expect(
      updated.singleWhere((unit) => unit.id == carton.id).unitName,
      'صندوق',
    );
    expect(await service.findByBarcode('6291234567893'), isNotNull);
  });

  test('product and unit data remain in SQLite after reopening', () async {
    final directory = await Directory.systemTemp.createTemp('catalog-test-');
    final path = '${directory.path}/catalog.db';
    final product = _product(code: 'PERSIST-1', name: 'مخزون محلي');
    var persistentDb = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        onCreate: (db, version) async => _createCatalogFixture(db),
        version: 1,
      ),
    );
    var persistentService = CatalogService(
      repository: CatalogRepository(
        database: persistentDb,
        branchId: 'branch-1',
      ),
    );
    await persistentService.createProduct(product);
    await persistentDb.close();

    persistentDb = await databaseFactoryFfi.openDatabase(path);
    persistentService = CatalogService(
      repository: CatalogRepository(
        database: persistentDb,
        branchId: 'branch-1',
      ),
    );
    expect(await persistentService.getProduct(product.id), isNotNull);

    await persistentDb.close();
    await directory.delete(recursive: true);
  });
}

class _FakeCatalogReader implements CatalogReader {
  _FakeCatalogReader({this.products = const []});

  final List<CatalogProduct> products;

  @override
  Future<List<CatalogProduct>> searchProducts(
    String query, {
    String? categoryId,
    bool activeOnly = true,
    int limit = 50,
    int offset = 0,
  }) async {
    return products
        .where((product) {
          final matchesQuery = query.isEmpty ||
              product.name.contains(query) ||
              product.code.contains(query);
          final matchesCategory =
              categoryId == null || product.categoryId == categoryId;
          return matchesQuery &&
              matchesCategory &&
              (!activeOnly || product.isActive);
        })
        .skip(offset)
        .take(limit)
        .toList(growable: false);
  }

  @override
  Future<List<CatalogCategory>> listCategories() async => const [];

  @override
  Future<CatalogProductDetails?> getProduct(String id) async => null;

  @override
  Future<CatalogProductDetails?> findByBarcode(
    String rawBarcode,
  ) async =>
      null;

  @override
  Future<List<CatalogUnit>> listUnits(String productId) async => const [];
}

CatalogProduct _product({required String code, required String name}) {
  return CatalogProduct(
    branchId: 'branch-1',
    code: code,
    name: name,
    baseUnitName: 'حبة',
  );
}

/// Minimal in-memory test fixture mirroring only the v8 catalog columns used
/// by the repository. Production installs use Agent 01's canonical v8 schema.
Future<void> _createCatalogFixture(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE currencies (
      code TEXT PRIMARY KEY,
      name_ar TEXT NOT NULL,
      is_active INTEGER NOT NULL DEFAULT 1
    )
  ''');
  await db.insert('currencies', {'code': 'YER', 'name_ar': 'ريال يمني'});
  await db.insert('currencies', {'code': 'SAR', 'name_ar': 'ريال سعودي'});
  await db.insert('currencies', {'code': 'USD', 'name_ar': 'دولار أمريكي'});
  await db.execute(
      'CREATE TABLE branches (id TEXT PRIMARY KEY, is_active INTEGER NOT NULL, deleted_at TEXT)');
  await db.execute(
      'CREATE TABLE users (id TEXT PRIMARY KEY, is_active INTEGER NOT NULL, deleted_at TEXT)');
  await db.execute(
      'CREATE TABLE user_branch_memberships (user_id TEXT NOT NULL, branch_id TEXT NOT NULL, is_active INTEGER NOT NULL)');
  await db.execute('''
    CREATE TABLE active_branch_sessions (
      id TEXT PRIMARY KEY, user_id TEXT NOT NULL, branch_id TEXT NOT NULL,
      device_id TEXT, is_active INTEGER NOT NULL, ended_at TEXT, last_seen_at TEXT
    )
  ''');
  await db.execute('''
    CREATE TABLE audit_logs (
      seq INTEGER PRIMARY KEY AUTOINCREMENT,
      id TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
      user_id TEXT, branch_id TEXT, action TEXT NOT NULL, entity_type TEXT NOT NULL,
      entity_id TEXT, old_data TEXT, new_data TEXT, request_id TEXT,
      event_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, prev_hash TEXT NOT NULL,
      row_hash TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
    )
  ''');
  await db.execute('''
    CREATE TABLE money_scaled_values (
      source_table TEXT NOT NULL, source_record_key TEXT NOT NULL,
      source_column TEXT NOT NULL, currency_code TEXT, value_scaled INTEGER NOT NULL,
      source_value_text TEXT NOT NULL, scale INTEGER NOT NULL DEFAULT 10000,
      migration_version INTEGER NOT NULL DEFAULT 9, migrated_at TEXT NOT NULL,
      PRIMARY KEY (source_table, source_record_key, source_column)
    )
  ''');

  await db.execute('''
    CREATE TABLE product_categories (
      id TEXT PRIMARY KEY,
      parent_id TEXT REFERENCES product_categories(id),
      name TEXT NOT NULL,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT,
      updated_at TEXT,
      deleted_at TEXT
    )
  ''');
  await db.execute('''
    CREATE TABLE products (
      id TEXT PRIMARY KEY,
      branch_id TEXT,
      code TEXT NOT NULL UNIQUE,
      name TEXT NOT NULL,
      category_id TEXT REFERENCES product_categories(id),
      is_scale_item INTEGER NOT NULL DEFAULT 0,
      scale_plu_code TEXT,
      base_unit_name TEXT NOT NULL DEFAULT 'حبة',
      track_expiry INTEGER NOT NULL DEFAULT 0,
      stock_base_qty REAL NOT NULL DEFAULT 0,
      avg_cost REAL NOT NULL DEFAULT 0,
      min_stock_qty REAL NOT NULL DEFAULT 0,
      max_stock_qty REAL,
      catalog_uuid TEXT,
      catalog_version INTEGER,
      pricing_currency_code TEXT,
      target_margin_percent REAL,
      is_active INTEGER NOT NULL DEFAULT 1,
      created_at TEXT,
      updated_at TEXT,
      deleted_at TEXT
    )
  ''');
  await db.execute('''
    CREATE TABLE product_units_barcodes (
      id TEXT PRIMARY KEY,
      product_id TEXT NOT NULL REFERENCES products(id) ON DELETE CASCADE,
      unit_name TEXT NOT NULL,
      conversion_factor REAL NOT NULL CHECK (conversion_factor > 0),
      barcode TEXT,
      retail_price REAL NOT NULL DEFAULT 0,
      wholesale_price REAL NOT NULL DEFAULT 0,
      purchase_price REAL NOT NULL DEFAULT 0,
      is_base_unit INTEGER NOT NULL DEFAULT 0,
      is_default_sale INTEGER NOT NULL DEFAULT 0,
      created_at TEXT,
      updated_at TEXT,
      deleted_at TEXT,
      UNIQUE (product_id, unit_name)
    )
  ''');
  await db.execute('''
    CREATE UNIQUE INDEX uq_unit_barcode ON product_units_barcodes(barcode)
    WHERE barcode IS NOT NULL AND deleted_at IS NULL
  ''');
  await db.execute('''
    CREATE UNIQUE INDEX uq_one_base_unit ON product_units_barcodes(product_id)
    WHERE is_base_unit = 1 AND deleted_at IS NULL
  ''');
}
