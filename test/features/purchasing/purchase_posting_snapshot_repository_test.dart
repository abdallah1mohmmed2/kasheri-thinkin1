import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/core/database/branch_session_service.dart';
import 'package:supermarket_erp/features/purchasing/data/purchase_posting_snapshot_repository.dart';

void main() {
  late Database db;
  late BranchSessionContext session;
  const service = PurchasePostingSnapshotRepository();

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute(
      'CREATE TABLE users (id TEXT PRIMARY KEY, is_active INTEGER, deleted_at TEXT)',
    );
    await db.execute(
      'CREATE TABLE branches (id TEXT PRIMARY KEY, is_active INTEGER, deleted_at TEXT)',
    );
    await db.execute(
      'CREATE TABLE user_branch_memberships (id TEXT PRIMARY KEY, user_id TEXT, branch_id TEXT, is_active INTEGER)',
    );
    await db.execute(
      'CREATE TABLE active_branch_sessions (id TEXT PRIMARY KEY, user_id TEXT, branch_id TEXT, device_id TEXT, is_active INTEGER, ended_at TEXT)',
    );
    await db.execute(
      'CREATE TABLE parties (id TEXT PRIMARY KEY, branch_id TEXT, party_type TEXT, is_active INTEGER, deleted_at TEXT)',
    );
    await db.execute(
      'CREATE TABLE currencies (code TEXT PRIMARY KEY, is_active INTEGER)',
    );
    await db.execute(
      'CREATE TABLE warehouses (id TEXT PRIMARY KEY, branch_id TEXT, deleted_at TEXT)',
    );
    await db.execute(
      'CREATE TABLE products (id TEXT PRIMARY KEY, branch_id TEXT, base_unit_name TEXT, is_active INTEGER, deleted_at TEXT)',
    );
    await db.execute(
      'CREATE TABLE product_units_barcodes (id TEXT PRIMARY KEY, product_id TEXT, unit_name TEXT, conversion_factor REAL, deleted_at TEXT)',
    );
    await db.execute('''
      CREATE TABLE purchase_invoices (
        id TEXT PRIMARY KEY, branch_id TEXT, invoice_no TEXT, party_id TEXT,
        warehouse_id TEXT, invoice_date TEXT, currency_code TEXT, status TEXT,
        deleted_at TEXT, updated_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE purchase_invoice_draft_items (
        id TEXT PRIMARY KEY, invoice_id TEXT, product_id TEXT, unit_id TEXT,
        unit_name TEXT, quantity_scaled INTEGER, bonus_quantity_scaled INTEGER,
        conversion_factor_scaled INTEGER, unit_cost_scaled INTEGER,
        discount_amount_scaled INTEGER, line_total_scaled INTEGER,
        batch_no TEXT, expiry_date TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE money_scaled_values (
        source_table TEXT, source_record_key TEXT, source_column TEXT,
        currency_code TEXT, value_scaled INTEGER, source_value_text TEXT,
        scale INTEGER, migration_version INTEGER, migrated_at TEXT,
        PRIMARY KEY(source_table, source_record_key, source_column)
      )
    ''');

    await db.insert('users', {'id': 'user-a', 'is_active': 1});
    await db.insert('branches', {'id': 'branch-a', 'is_active': 1});
    await db.insert('user_branch_memberships', {
      'id': 'membership-a', 'user_id': 'user-a',
      'branch_id': 'branch-a', 'is_active': 1,
    });
    await db.insert('active_branch_sessions', {
      'id': 'session-a', 'user_id': 'user-a', 'branch_id': 'branch-a',
      'is_active': 1,
    });
    session = const BranchSessionContext(
      sessionId: 'session-a', userId: 'user-a', branchId: 'branch-a',
    );
    await db.insert('parties', {
      'id': 'supplier-a', 'branch_id': 'branch-a',
      'party_type': 'SUPPLIER', 'is_active': 1,
    });
    await db.insert('currencies', {'code': 'YER', 'is_active': 1});
    await db.insert('warehouses', {
      'id': 'warehouse-a', 'branch_id': 'branch-a',
    });
    await db.insert('products', {
      'id': 'product-a', 'branch_id': 'branch-a',
      'base_unit_name': 'حبة', 'is_active': 1,
    });
    await db.insert('purchase_invoices', {
      'id': 'invoice-a', 'branch_id': 'branch-a', 'invoice_no': 'P-001',
      'party_id': 'supplier-a', 'warehouse_id': 'warehouse-a',
      'invoice_date': '2026-12-19', 'currency_code': 'YER',
      'status': 'DRAFT',
    });
    await db.insert('purchase_invoice_draft_items', {
      'id': 'line-a', 'invoice_id': 'invoice-a', 'product_id': 'product-a',
      'unit_name': 'حبة', 'quantity_scaled': 20000,
      'bonus_quantity_scaled': 0, 'conversion_factor_scaled': 10000,
      'unit_cost_scaled': 0, 'discount_amount_scaled': 0,
      'line_total_scaled': 0,
    });
    for (final entry in <String, int>{
      'unit_cost_scaled': 150000,
      'discount_amount_scaled': 50000,
      'line_total_scaled': 250000,
    }.entries) {
      await db.insert('money_scaled_values', {
        'source_table': 'purchase_invoice_draft_items',
        'source_record_key': jsonEncode({'id': 'line-a'}),
        'source_column': entry.key,
        'currency_code': 'YER',
        'value_scaled': entry.value,
        'source_value_text': entry.value.toString(),
        'scale': 10000,
        'migration_version': 9,
        'migrated_at': '2026-12-19T00:00:00Z',
      });
    }
  });

  tearDown(() => db.close());

  test('loads immutable snapshot and recomputes exact scaled totals', () async {
    late PostablePurchaseSnapshot snapshot;
    await db.transaction((txn) async {
      snapshot = await service.loadPostablePurchaseSnapshot(
        txn, session, 'invoice-a',
      );
    });
    expect(snapshot.lines, hasLength(1));
    expect(snapshot.lines.single.baseQuantityScaled, 20000);
    expect(snapshot.subtotalScaled, 300000);
    expect(snapshot.discountTotalScaled, 50000);
    expect(snapshot.netTotalScaled, 250000);
    expect(snapshot.snapshotHash, hasLength(64));
    expect(() => snapshot.lines.add(snapshot.lines.single), throwsUnsupportedError);
  });

  test('rejects a tampered line total before producing a snapshot', () async {
    await db.update('money_scaled_values', {'value_scaled': 249999},
      where: 'source_column = ?', whereArgs: ['line_total_scaled']);
    await expectLater(
      db.transaction((txn) => service.loadPostablePurchaseSnapshot(
        txn, session, 'invoice-a',
      )),
      throwsStateError,
    );
  });

  test('locks DRAFT exactly once and rejects duplicate posting', () async {
    late String hash;
    await db.transaction((txn) async {
      final snapshot = await service.loadPostablePurchaseSnapshot(
        txn, session, 'invoice-a',
      );
      hash = snapshot.snapshotHash;
      await service.markPurchasePostedInTransaction(
        txn, session, 'invoice-a', hash, 'posting-001',
      );
    });
    final header = (await db.query('purchase_invoices')).single;
    expect(header['status'], 'POSTED');
    expect(await db.query('purchase_invoice_posting_guards'), hasLength(1));

    await expectLater(
      db.transaction((txn) => service.markPurchasePostedInTransaction(
        txn, session, 'invoice-a', hash, 'posting-001',
      )),
      throwsStateError,
    );
    expect((await db.query('purchase_invoices')).single['status'], 'POSTED');
    expect(await db.query('purchase_invoice_posting_guards'), hasLength(1));
  });

  test('outer transaction rollback restores DRAFT and removes posting guard', () async {
    late String hash;
    await db.transaction((txn) async {
      final snapshot = await service.loadPostablePurchaseSnapshot(
        txn, session, 'invoice-a',
      );
      hash = snapshot.snapshotHash;
    });
    await expectLater(
      db.transaction((txn) async {
        await service.markPurchasePostedInTransaction(
          txn, session, 'invoice-a', hash, 'posting-rollback',
        );
        throw StateError('injected downstream finance failure');
      }),
      throwsStateError,
    );
    expect((await db.query('purchase_invoices')).single['status'], 'DRAFT');
    expect(await db.query('purchase_invoice_posting_guards'), isEmpty);
  });

  test('rejects a cross-branch invoice with a valid session', () async {
    await db.insert('purchase_invoices', {
      'id': 'invoice-b', 'branch_id': 'branch-b', 'invoice_no': 'P-B',
      'party_id': 'supplier-a', 'warehouse_id': 'warehouse-a',
      'invoice_date': '2026-12-19', 'currency_code': 'YER',
      'status': 'DRAFT',
    });
    await expectLater(
      db.transaction((txn) => service.loadPostablePurchaseSnapshot(
        txn, session, 'invoice-b',
      )),
      throwsStateError,
    );
  });

  test('rejects revoked session and cross-branch invoice', () async {
    await db.update('active_branch_sessions', {'is_active': 0},
      where: 'id = ?', whereArgs: ['session-a']);
    await expectLater(
      db.transaction((txn) => service.loadPostablePurchaseSnapshot(
        txn, session, 'invoice-a',
      )),
      throwsStateError,
    );
  });
}
