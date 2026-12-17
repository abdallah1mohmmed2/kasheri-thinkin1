import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/core/database/branch_session_service.dart';
import 'package:supermarket_erp/core/database/database_transaction_runner.dart';
import 'package:supermarket_erp/core/database/scaled_money_store.dart';
import 'package:supermarket_erp/core/database/sqlite_database.dart';
import 'package:supermarket_erp/features/pos/data/sale_draft_repository.dart';
import 'package:supermarket_erp/features/pos/domain/sale_amounts.dart';
import 'package:supermarket_erp/features/pos/domain/sale_cart.dart';
import 'package:supermarket_erp/features/pos/domain/sale_draft.dart';
import 'package:supermarket_erp/features/pos/domain/sale_payment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'held draft persists header, lines, scaled money and idempotency',
    () async {
      final fixture = await _SaleDraftFixture.create();
      try {
        final draft = fixture.draft();
        final repository = SaleDraftRepository(
          transactionRunner: DatabaseTransactionRunner(fixture.database),
        );

        final saved = await repository.saveHeldDraft(
          session: fixture.session,
          draft: draft,
          invoiceNo: 'POS-HELD-001',
          requestId: 'request-held-001',
        );

        final invoice = (await fixture.database.query(
          'sales_invoices',
          where: 'id = ?',
          whereArgs: [saved.invoiceId],
        ))
            .single;
        expect(invoice['status'], 'HELD');
        expect(invoice['branch_id'], fixture.branchId);
        expect(invoice['paid_total'], 0);
        expect(invoice['remaining_alayh'], 0);

        final lines = await fixture.database.query(
          'sales_invoice_items',
          where: 'invoice_id = ?',
          whereArgs: [saved.invoiceId],
        );
        expect(lines, hasLength(1));
        expect(
          await ScaledMoneyStore.read(
            fixture.database,
            table: 'sales_invoices',
            primaryKey: {'id': saved.invoiceId},
            column: 'net_total',
          ),
          246912,
        );
        expect(
          await ScaledMoneyStore.read(
            fixture.database,
            table: 'sales_invoice_items',
            primaryKey: {'id': lines.single['id']},
            column: 'unit_price',
          ),
          123456,
        );
        expect(
          await fixture.database.query(
            'sales_payments',
            where: 'invoice_id = ?',
            whereArgs: [saved.invoiceId],
          ),
          isEmpty,
        );

        final replay = await repository.saveHeldDraft(
          session: fixture.session,
          draft: draft,
          invoiceNo: 'POS-HELD-001',
          requestId: 'request-held-001',
        );
        expect(replay.invoiceId, saved.invoiceId);
        expect(replay.wasAlreadySaved, isTrue);
        expect(
          await fixture.database.query(
            'sales_invoices',
            where: 'invoice_no = ?',
            whereArgs: ['POS-HELD-001'],
          ),
          hasLength(1),
        );

        final changedDraft = fixture.draft(unitPrice: '13.0000');
        await expectLater(
          repository.saveHeldDraft(
            session: fixture.session,
            draft: changedDraft,
            invoiceNo: 'POS-HELD-001',
            requestId: 'request-held-001',
          ),
          throwsA(isA<StateError>()),
        );
      } finally {
        await fixture.dispose();
      }
    },
  );

  test(
    'failed held-draft line insert rolls back invoice, money and audit',
    () async {
      final fixture = await _SaleDraftFixture.create();
      try {
        final repository = SaleDraftRepository(
          transactionRunner: DatabaseTransactionRunner(fixture.database),
        );
        final beforeAudit = await fixture.database.rawQuery(
          "SELECT COUNT(*) AS n FROM audit_logs WHERE action = 'SALE_DRAFT_SAVED'",
        );

        await expectLater(
          repository.saveHeldDraft(
            session: fixture.session,
            draft: fixture.draft(productId: 'missing-product'),
            invoiceNo: 'POS-HELD-ROLLBACK',
            requestId: 'request-held-rollback',
          ),
          throwsA(isA<DatabaseException>()),
        );

        expect(
          await fixture.database.query(
            'sales_invoices',
            where: 'invoice_no = ?',
            whereArgs: ['POS-HELD-ROLLBACK'],
          ),
          isEmpty,
        );
        expect(
          await fixture.database.query(
            'idempotency_keys',
            where: 'request_path = ?',
            whereArgs: ['/pos/sales/held-drafts'],
          ),
          isEmpty,
        );
        final afterAudit = await fixture.database.rawQuery(
          "SELECT COUNT(*) AS n FROM audit_logs WHERE action = 'SALE_DRAFT_SAVED'",
        );
        expect(afterAudit.single['n'], beforeAudit.single['n']);
      } finally {
        await fixture.dispose();
      }
    },
  );

  test(
    'held draft rejects payments rather than persisting an unposted tender',
    () async {
      final fixture = await _SaleDraftFixture.create();
      try {
        final repository = SaleDraftRepository(
          transactionRunner: DatabaseTransactionRunner(fixture.database),
        );
        final draft = fixture
            .draft()
            .setCustomer('held-draft-customer')
            .addPayment(
              SalePayment(
                method: SalePaymentMethod.cash,
                cashAccountId: 'test-cash-account',
                amount: SaleMoney.parse('1.0000'),
                currencyCode: 'YER',
                exchangeRate: SaleMoney.parse('1.0000'),
              ),
            );
        await expectLater(
          repository.saveHeldDraft(
            session: fixture.session,
            draft: draft,
            invoiceNo: 'POS-HELD-TENDER',
            requestId: 'request-held-tender',
          ),
          throwsA(isA<StateError>()),
        );
      } finally {
        await fixture.dispose();
      }
    },
  );
}

class _SaleDraftFixture {
  _SaleDraftFixture({
    required this.directory,
    required this.provider,
    required this.database,
    required this.session,
    required this.branchId,
    required this.productId,
  });

  final Directory directory;
  final SqliteDatabase provider;
  final Database database;
  final BranchSessionContext session;
  final String branchId;
  final String productId;

  static Future<_SaleDraftFixture> create() async {
    final directory = await Directory.systemTemp.createTemp('pos-held-draft-');
    final provider =
        SqliteDatabase(databasePath: '${directory.path}/pos.sqlite');
    final database = await provider.database;
    final branch = (await database.query(
      'branches',
      columns: ['id'],
      limit: 1,
    ))
        .single;
    final role = (await database.query(
      'roles',
      columns: ['id'],
      limit: 1,
    ))
        .single;
    const userId = 'pos-held-draft-user';
    await database.insert('users', {
      'id': userId,
      'firebase_uid': 'firebase-pos-held-draft-user',
      'role_id': role['id'],
      'full_name': 'POS Held Draft Test',
      'is_active': 1,
    },
  );
    await database.insert('user_branch_memberships', {
      'id': 'pos-held-draft-membership',
      'user_id': userId,
      'branch_id': branch['id'],
      'is_active': 1,
    },
  );
    final session = await BranchSessionService(database).activate(
      userId: userId,
      branchId: branch['id'] as String,
    );
    final productId = 'pos-held-draft-product';
    await database.insert('products', {
      'id': productId,
      'branch_id': branch['id'],
      'code': 'POS-HELD-DRAFT-PRODUCT',
      'name': 'Held draft product',
      'base_unit_name': 'piece',
      'is_active': 1,
    },
  );
    return _SaleDraftFixture(
      directory: directory,
      provider: provider,
      database: database,
      session: session,
      branchId: branch['id'] as String,
      productId: productId,
    );
  }

  SaleDraft draft({
    String? productId,
    String unitPrice = '12.3456',
  }) =>
      SaleDraft(currencyCode: 'YER').addLine(
        SaleCartLine(
          productId: productId ?? this.productId,
          unitId: null,
          unitName: 'piece',
          quantityScaled: 20000,
          conversionFactorScaled: 10000,
          unitPrice: SaleMoney.parse(unitPrice),
          unitCostSnapshot: SaleMoney.parse('4.0000'),
        ),
      );

  Future<void> dispose() async {
    await provider.close();
    await directory.delete(recursive: true);
  }
}

