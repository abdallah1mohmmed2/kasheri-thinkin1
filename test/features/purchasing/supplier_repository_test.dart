import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/features/purchasing/data/supplier_repository.dart';

void main() {
  late Database db;
  late SupplierRepository repository;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute('''
      CREATE TABLE parties (
        id TEXT PRIMARY KEY,
        branch_id TEXT,
        code TEXT UNIQUE,
        name TEXT NOT NULL,
        party_type TEXT NOT NULL
          CHECK (party_type IN ('CUSTOMER','SUPPLIER','BOTH')),
        phone TEXT,
        address TEXT,
        credit_limit REAL NOT NULL DEFAULT 0,
        credit_limit_currency_code TEXT NOT NULL DEFAULT 'YER',
        default_price_mode TEXT NOT NULL DEFAULT 'RETAIL',
        payment_due_days INTEGER NOT NULL DEFAULT 30
          CHECK (payment_due_days >= 0),
        loyalty_points_balance INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        deleted_at TEXT
      )
    ''');
    repository = SupplierRepository(db);
  });

  tearDown(() => db.close());

  test('creates and retrieves supplier in its branch', () async {
    final supplier = await repository.create(
      branchId: 'branch-a',
      name: 'مؤسسة التوريد',
      code: 'SUP-001',
      phone: '777000111',
    );

    final stored = await repository.getById(
      branchId: 'branch-a',
      id: supplier.id,
    );
    expect(stored?.name, 'مؤسسة التوريد');
    expect(stored?.code, 'SUP-001');
    expect(stored?.isActive, isTrue);
  });

  test('does not expose a supplier through another branch', () async {
    final supplier = await repository.create(
      branchId: 'branch-a',
      name: 'مورد الفرع الأول',
    );

    expect(
      await repository.getById(branchId: 'branch-b', id: supplier.id),
      isNull,
    );
    expect(await repository.list(branchId: 'branch-b'), isEmpty);
  });

  test('searches by name, code or phone and filters inactive suppliers',
      () async {
    await repository.create(
      branchId: 'branch-a',
      name: 'مورد مواد غذائية',
      code: 'FOOD-1',
      phone: '700123',
    );
    final inactive = await repository.create(
      branchId: 'branch-a',
      name: 'مورد قديم',
    );
    await repository.update(Supplier(
      id: inactive.id,
      branchId: inactive.branchId,
      name: inactive.name,
      paymentDueDays: inactive.paymentDueDays,
      isActive: false,
    ));

    expect(
      (await repository.list(branchId: 'branch-a', search: 'FOOD-1')).length,
      1,
    );
    expect(
      (await repository.list(branchId: 'branch-a', search: '700123')).length,
      1,
    );
    expect(
      (await repository.list(branchId: 'branch-a', activeOnly: true)).length,
      1,
    );
  });

  test('soft deactivation hides supplier from normal queries', () async {
    final supplier = await repository.create(
      branchId: 'branch-a',
      name: 'مورد للحذف المنطقي',
    );

    expect(
      await repository.deactivate(branchId: 'branch-a', id: supplier.id),
      isTrue,
    );
    expect(
      await repository.getById(branchId: 'branch-a', id: supplier.id),
      isNull,
    );
  });

  test('rejects empty names and negative payment terms', () async {
    await expectLater(
      repository.create(branchId: 'branch-a', name: '  '),
      throwsArgumentError,
    );
    await expectLater(
      repository.create(
        branchId: 'branch-a',
        name: 'مورد',
        paymentDueDays: -1,
      ),
      throwsArgumentError,
    );
  });
}
