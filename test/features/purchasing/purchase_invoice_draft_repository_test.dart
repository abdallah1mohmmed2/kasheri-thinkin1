import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/core/database/branch_session_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/features/purchasing/data/purchase_invoice_draft_repository.dart';

void main() {
  late Database db;
  late PurchaseInvoiceDraftRepository repository;
  late BranchSessionContext session;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute(
      'CREATE TABLE parties (id TEXT PRIMARY KEY, branch_id TEXT NOT NULL, '
      'party_type TEXT NOT NULL, is_active INTEGER NOT NULL DEFAULT 1, '
      'deleted_at TEXT)',
    );
    await db.execute(
      'CREATE TABLE currencies (code TEXT PRIMARY KEY, '
      'is_active INTEGER NOT NULL DEFAULT 1)',
    );
    await db.execute(
      'CREATE TABLE warehouses (id TEXT PRIMARY KEY, branch_id TEXT NOT NULL, '
      'deleted_at TEXT)',
    );
    await db.execute('''
      CREATE TABLE purchase_invoices (
        id TEXT PRIMARY KEY,
        branch_id TEXT NOT NULL,
        invoice_no TEXT NOT NULL UNIQUE,
        supplier_invoice_no TEXT,
        client_uuid TEXT UNIQUE,
        party_id TEXT NOT NULL,
        warehouse_id TEXT,
        invoice_date TEXT NOT NULL,
        currency_code TEXT NOT NULL DEFAULT 'YER',
        exchange_rate REAL NOT NULL DEFAULT 1,
        foreign_amount REAL,
        subtotal REAL NOT NULL DEFAULT 0,
        discount_amount REAL NOT NULL DEFAULT 0,
        net_total REAL NOT NULL DEFAULT 0,
        paid_total REAL NOT NULL DEFAULT 0,
        remaining_lah REAL NOT NULL DEFAULT 0,
        cash_account_id TEXT,
        journal_entry_id TEXT,
        status TEXT NOT NULL DEFAULT 'POSTED',
        created_by TEXT,
        notes TEXT,
        created_at TEXT,
        updated_at TEXT,
        deleted_at TEXT
      )
    ''');
    for (final row in [
      {
        'id': 'supplier-a',
        'branch_id': 'branch-a',
        'party_type': 'SUPPLIER',
        'is_active': 1,
      },
      {
        'id': 'both-a',
        'branch_id': 'branch-a',
        'party_type': 'BOTH',
        'is_active': 1,
      },
      {
        'id': 'inactive-a',
        'branch_id': 'branch-a',
        'party_type': 'SUPPLIER',
        'is_active': 0,
      },
      {
        'id': 'customer-a',
        'branch_id': 'branch-a',
        'party_type': 'CUSTOMER',
        'is_active': 1,
      },
      {
        'id': 'supplier-b',
        'branch_id': 'branch-b',
        'party_type': 'SUPPLIER',
        'is_active': 1,
      },
    ]) {
      await db.insert('parties', row);
    }
    await db.insert('currencies', {'code': 'YER', 'is_active': 1});
    await db.insert('currencies', {'code': 'USD', 'is_active': 0});
    await db.insert('warehouses', {
      'id': 'warehouse-a',
      'branch_id': 'branch-a',
    });
    await db.insert('warehouses', {
      'id': 'warehouse-b',
      'branch_id': 'branch-b',
    });

    await db.execute(
        'CREATE TABLE users (id TEXT PRIMARY KEY, is_active INTEGER, deleted_at TEXT)');
    await db.execute(
        'CREATE TABLE branches (id TEXT PRIMARY KEY, is_active INTEGER, deleted_at TEXT)');
    await db.execute(
        'CREATE TABLE user_branch_memberships (id TEXT PRIMARY KEY, user_id TEXT, branch_id TEXT, is_active INTEGER)');
    await db.execute(
        'CREATE TABLE active_branch_sessions (id TEXT PRIMARY KEY, user_id TEXT, branch_id TEXT, device_id TEXT, started_at TEXT, last_seen_at TEXT, is_active INTEGER, ended_at TEXT)');
    await db.execute(
        'CREATE TABLE audit_logs (seq INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT, branch_id TEXT, action TEXT, entity_type TEXT, entity_id TEXT, old_data TEXT, new_data TEXT, request_id TEXT, event_at TEXT, prev_hash TEXT, row_hash TEXT)');
    await db.insert('users', {'id': 'user-a', 'is_active': 1});
    await db.insert('branches', {'id': 'branch-a', 'is_active': 1});
    await db.insert('user_branch_memberships', {
      'id': 'membership-a',
      'user_id': 'user-a',
      'branch_id': 'branch-a',
      'is_active': 1
    });
    await db.insert('active_branch_sessions', {
      'id': 'session-a',
      'user_id': 'user-a',
      'branch_id': 'branch-a',
      'is_active': 1,
      'started_at': 'now',
      'last_seen_at': 'now'
    });
    session = const BranchSessionContext(
        sessionId: 'session-a', userId: 'user-a', branchId: 'branch-a');
    repository = PurchaseInvoiceDraftRepository(db, session: session);
  });

  tearDown(() => db.close());

  test('creates a draft without financial posting', () async {
    final draft = await repository.create(
      branchId: 'branch-a',
      invoiceNo: 'PUR-D-001',
      supplierId: 'supplier-a',
      invoiceDate: '2026-12-13',
      supplierInvoiceNo: 'SUP-INV-77',
      warehouseId: 'warehouse-a',
      notes: 'مسودة للمراجعة',
    );
    expect(draft.status, 'DRAFT');
    expect(draft.supplierId, 'supplier-a');
    final row = (await db.query('purchase_invoices')).single;
    expect(row['cash_account_id'], isNull);
    expect(row['journal_entry_id'], isNull);
    expect(row['paid_total'], 0);
    expect(row['net_total'], 0);
    expect(row['status'], 'DRAFT');
  });

  test('updates and soft-deletes only a draft header', () async {
    final created = await repository.create(
      branchId: 'branch-a',
      invoiceNo: 'PUR-D-EDIT',
      supplierId: 'supplier-a',
      invoiceDate: '2026-12-13',
    );
    final updated = await repository.update(
      branchId: 'branch-a',
      id: created.id,
      invoiceNo: 'PUR-D-EDIT-2',
      supplierId: 'both-a',
      invoiceDate: '2026-12-14',
      notes: 'تم تعديل المسودة',
    );
    expect(updated.invoiceNo, 'PUR-D-EDIT-2');
    expect(updated.supplierId, 'both-a');
    expect(updated.invoiceDate, '2026-12-14');
    expect(
      await repository.remove(
        branchId: 'branch-a',
        id: created.id,
      ),
      isTrue,
    );
    expect(
      await repository.getById(
        branchId: 'branch-a',
        id: created.id,
      ),
      isNull,
    );
    expect(
      await repository.remove(
        branchId: 'branch-a',
        id: created.id,
      ),
      isFalse,
    );
  });

  test('accepts supplier-capable BOTH parties', () async {
    final draft = await repository.create(
      branchId: 'branch-a',
      invoiceNo: 'PUR-D-002',
      supplierId: 'both-a',
      invoiceDate: '2026-12-13',
    );
    expect(draft.status, 'DRAFT');
  });

  test('rejects missing, inactive, customer and cross-branch suppliers',
      () async {
    for (final supplier in [
      'missing',
      'inactive-a',
      'customer-a',
      'supplier-b',
    ]) {
      await expectLater(
        repository.create(
          branchId: 'branch-a',
          invoiceNo: 'INVALID-$supplier',
          supplierId: supplier,
          invoiceDate: '2026-12-13',
        ),
        throwsArgumentError,
      );
    }
    expect(await db.query('purchase_invoices'), isEmpty);
  });

  test('rejects cross-branch warehouse', () async {
    await expectLater(
      repository.create(
        branchId: 'branch-a',
        invoiceNo: 'PUR-D-003',
        supplierId: 'supplier-a',
        invoiceDate: '2026-12-13',
        warehouseId: 'warehouse-b',
      ),
      throwsArgumentError,
    );
    expect(await db.query('purchase_invoices'), isEmpty);
  });

  test('rejects inactive currency and invalid date', () async {
    await expectLater(
      repository.create(
        branchId: 'branch-a',
        invoiceNo: 'PUR-D-004',
        supplierId: 'supplier-a',
        invoiceDate: '2026-12-13',
        currencyCode: 'USD',
      ),
      throwsArgumentError,
    );
    await expectLater(
      repository.create(
        branchId: 'branch-a',
        invoiceNo: 'PUR-D-005',
        supplierId: 'supplier-a',
        invoiceDate: 'not-a-date',
      ),
      throwsArgumentError,
    );
    expect(await db.query('purchase_invoices'), isEmpty);
  });

  test('lists and searches drafts within their branch', () async {
    await repository.create(
      branchId: 'branch-a',
      invoiceNo: 'PUR-D-006',
      supplierId: 'supplier-a',
      invoiceDate: '2026-12-13',
      supplierInvoiceNo: 'REF-ABC',
    );
    expect(await repository.list(branchId: 'branch-a'), hasLength(1));
    expect(
      await repository.list(branchId: 'branch-a', search: 'REF-ABC'),
      hasLength(1),
    );
    await expectLater(repository.list(branchId: 'branch-b'), throwsStateError);
  });

  test('duplicate invoice number does not create another draft', () async {
    Future<void> createDraft() => repository.create(
          branchId: 'branch-a',
          invoiceNo: 'PUR-D-DUP',
          supplierId: 'supplier-a',
          invoiceDate: '2026-12-13',
        );
    await createDraft();
    await expectLater(createDraft(), throwsA(isA<DatabaseException>()));
    expect(await db.query('purchase_invoices'), hasLength(1));
  });

  test('rejects a revoked session before creating a draft', () async {
    await db.update('active_branch_sessions', {'is_active': 0});
    await expectLater(
      repository.create(
        branchId: 'branch-a',
        invoiceNo: 'REVOKED',
        supplierId: 'supplier-a',
        invoiceDate: '2026-12-13',
      ),
      throwsStateError,
    );
    expect(await db.query('purchase_invoices'), isEmpty);
  });

  test('accepts only canonical calendar dates for draft headers', () async {
    for (final invalidDate in [
      '2026-12-13T10:00:00Z',
      '2026-02-30',
      '13-12-2026',
    ]) {
      await expectLater(
        repository.create(
          branchId: 'branch-a',
          invoiceNo: 'INVALID-DATE-$invalidDate',
          supplierId: 'supplier-a',
          invoiceDate: invalidDate,
        ),
        throwsArgumentError,
      );
    }
    expect(await db.query('purchase_invoices'), isEmpty);
  });
}
