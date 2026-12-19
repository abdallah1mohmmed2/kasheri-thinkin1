import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/core/accounting/finance_posting_service.dart';
import 'package:supermarket_erp/core/accounting/journal_models.dart';
import 'package:supermarket_erp/core/accounting/money.dart';
import 'package:supermarket_erp/core/accounting/treasury_models.dart';
import 'package:supermarket_erp/core/database/branch_session_service.dart';
import 'package:supermarket_erp/core/database/database_transaction_runner.dart';

void main() {
  late Database database;
  late BranchSessionContext session;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          final statements = <String>[
            'CREATE TABLE users(id TEXT PRIMARY KEY,is_active INTEGER,deleted_at TEXT)',
            'CREATE TABLE branches(id TEXT PRIMARY KEY,is_active INTEGER,deleted_at TEXT)',
            'CREATE TABLE user_branch_memberships(id TEXT PRIMARY KEY,user_id TEXT,branch_id TEXT,is_active INTEGER)',
            'CREATE TABLE active_branch_sessions(id TEXT PRIMARY KEY,user_id TEXT,branch_id TEXT,device_id TEXT,is_active INTEGER,ended_at TEXT,last_seen_at TEXT)',
            'CREATE TABLE audit_logs(seq INTEGER PRIMARY KEY AUTOINCREMENT,user_id TEXT,branch_id TEXT,action TEXT,entity_type TEXT,entity_id TEXT,old_data TEXT,new_data TEXT,request_id TEXT,event_at TEXT,prev_hash TEXT,row_hash TEXT)',
            'CREATE TABLE chart_of_accounts(id TEXT PRIMARY KEY,is_postable INTEGER,deleted_at TEXT)',
            'CREATE TABLE parties(id TEXT PRIMARY KEY,branch_id TEXT,is_active INTEGER,deleted_at TEXT)',
            'CREATE TABLE cash_accounts(id TEXT PRIMARY KEY,branch_id TEXT,account_id TEXT,currency_code TEXT,current_balance REAL,is_active INTEGER,deleted_at TEXT)',
            'CREATE TABLE journal_entries(entry_no INTEGER PRIMARY KEY AUTOINCREMENT,id TEXT UNIQUE,branch_id TEXT,entry_date TEXT,description TEXT,source_type TEXT,source_id TEXT,is_posted INTEGER,created_by TEXT,created_at TEXT)',
            'CREATE TABLE journal_lines(id TEXT PRIMARY KEY,journal_entry_id TEXT,account_id TEXT,party_id TEXT,dr_amount REAL,cr_amount REAL,memo TEXT)',
            'CREATE TABLE vouchers(id TEXT PRIMARY KEY,branch_id TEXT,voucher_no TEXT UNIQUE,client_uuid TEXT UNIQUE,voucher_type TEXT,party_id TEXT,cash_account_id TEXT,amount REAL,currency_code TEXT,exchange_rate REAL,wallet_receipt_no TEXT,voucher_date TEXT,description TEXT,journal_entry_id TEXT,created_by TEXT,created_at TEXT,updated_at TEXT,deleted_at TEXT)',
            'CREATE TABLE lah_alayh_ledger(id TEXT PRIMARY KEY,party_id TEXT,entry_date TEXT,description TEXT,doc_type TEXT,doc_id TEXT,doc_no TEXT,alayh_amount REAL,lah_amount REAL,currency_code TEXT,exchange_rate REAL,foreign_amount REAL,journal_entry_id TEXT,created_at TEXT)',
            'CREATE TABLE cash_transfers(id TEXT PRIMARY KEY,branch_id TEXT,transfer_no TEXT UNIQUE,client_uuid TEXT UNIQUE,from_account_id TEXT,to_account_id TEXT,amount REAL,fee_amount REAL,wallet_receipt_no TEXT,journal_entry_id TEXT,created_by TEXT,transfer_date TEXT,notes TEXT,created_at TEXT)',
            'CREATE TABLE idempotency_keys(key TEXT PRIMARY KEY,user_id TEXT,request_method TEXT,request_path TEXT,request_hash TEXT,response_status INTEGER,response_body TEXT,created_at TEXT,expires_at TEXT)',
            'CREATE TABLE money_scaled_values(source_table TEXT,source_record_key TEXT,source_column TEXT,currency_code TEXT,value_scaled INTEGER,source_value_text TEXT,scale INTEGER,migration_version INTEGER,migrated_at TEXT,PRIMARY KEY(source_table,source_record_key,source_column))',
          ];
          for (final sql in statements) {
            await db.execute(sql);
          }
          await db.insert('users', {'id': 'user-1', 'is_active': 1});
          await db.insert('branches', {'id': 'branch-1', 'is_active': 1});
          await db.insert('user_branch_memberships', {
            'id': 'membership-1',
            'user_id': 'user-1',
            'branch_id': 'branch-1',
            'is_active': 1,
          });
          await db.insert('active_branch_sessions', {
            'id': 'session-1',
            'user_id': 'user-1',
            'branch_id': 'branch-1',
            'device_id': null,
            'is_active': 1,
          });
          await db.insert('chart_of_accounts', {
            'id': 'cash-chart',
            'is_postable': 1,
          });
          await db.insert('chart_of_accounts', {
            'id': 'party-chart',
            'is_postable': 1,
          });
          await db.insert('parties', {
            'id': 'party-1',
            'branch_id': 'branch-1',
            'is_active': 1,
          });
          await db.insert('cash_accounts', {
            'id': 'cash-1',
            'branch_id': 'branch-1',
            'account_id': 'cash-chart',
            'currency_code': 'YER',
            'current_balance': 100,
            'is_active': 1,
          });
          await db.insert('money_scaled_values', {
            'source_table': 'cash_accounts',
            'source_record_key': '{"id":"cash-1"}',
            'source_column': 'current_balance',
            'currency_code': 'YER',
            'value_scaled': 1000000,
            'source_value_text': '100.0000',
            'scale': 10000,
            'migration_version': 9,
            'migrated_at': '2026-12-13T00:00:00Z',
          });
        },
      ),
    );
    session = const BranchSessionContext(
      sessionId: 'session-1',
      userId: 'user-1',
      branchId: 'branch-1',
    );
  });

  tearDown(() async => database.close());

  test(
    'voucher, journal, ledger, cash, idempotency and audit roll back together',
    () async {
      final service = FinancePostingService(
        database: database,
        runner: DatabaseTransactionRunner(database),
        onStage: (stage) {
          if (stage == 'voucher_ledger_saved') {
            throw StateError('injected failure after party ledger write');
          }
        },
      );
      final amount = Money.parse('10.00');
      final draft = VoucherDraft(
        type: VoucherType.receipt,
        partyId: 'party-1',
        amount: amount,
        currencyCode: 'YER',
        cashAccount: const CashAccountSnapshot(
          id: 'cash-1',
          currencyCode: 'YER',
          isActive: true,
        ),
      );
      final lines = [
        JournalLineDraft(
          accountId: 'cash-chart',
          side: JournalSide.debit,
          amount: amount,
        ),
        JournalLineDraft(
          accountId: 'party-chart',
          side: JournalSide.credit,
          amount: amount,
          partyId: 'party-1',
        ),
      ];

      await expectLater(
        service.postVoucher(
          session: session,
          draft: draft,
          journalLines: lines,
          requestId: 'req-rollback-1',
        ),
        throwsA(isA<StateError>()),
      );

      expect(await database.query('vouchers'), isEmpty);
      expect(await database.query('journal_entries'), isEmpty);
      expect(await database.query('journal_lines'), isEmpty);
      expect(await database.query('lah_alayh_ledger'), isEmpty);
      expect(await database.query('idempotency_keys'), isEmpty);
      expect(await database.query('audit_logs'), isEmpty);
      final cash = await database.query('cash_accounts');
      expect(cash.single['current_balance'], 100);
      final scaled = await database.query('money_scaled_values');
      expect(scaled, hasLength(1));
      expect(scaled.single['value_scaled'], 1000000);
    },
  );

  test(
    'voucher rollback is atomic at every persistence boundary',
    () async {
      const failureStages = [
        'journal_line_saved',
        'voucher_saved',
        'voucher_ledger_saved',
        'idempotency_saved',
      ];

      for (final stage in failureStages) {
        await database.delete('vouchers');
        await database.delete('journal_entries');
        await database.delete('journal_lines');
        await database.delete('lah_alayh_ledger');
        await database.delete('idempotency_keys');
        await database.delete('audit_logs');
        await database.delete(
          'money_scaled_values',
          where: 'source_table != ?',
          whereArgs: ['cash_accounts'],
        );

        final service = FinancePostingService(
          database: database,
          runner: DatabaseTransactionRunner(database),
          onStage: (current) {
            if (current == stage) {
              throw StateError('injected failure at $stage');
            }
          },
        );
        final amount = Money.parse('10.00');
        final draft = VoucherDraft(
          type: VoucherType.receipt,
          partyId: 'party-1',
          amount: amount,
          currencyCode: 'YER',
          cashAccount: const CashAccountSnapshot(
            id: 'cash-1',
            currencyCode: 'YER',
            isActive: true,
          ),
        );
        final lines = [
          JournalLineDraft(
            accountId: 'cash-chart',
            side: JournalSide.debit,
            amount: amount,
          ),
          JournalLineDraft(
            accountId: 'party-chart',
            side: JournalSide.credit,
            amount: amount,
            partyId: 'party-1',
          ),
        ];

        await expectLater(
          service.postVoucher(
            session: session,
            draft: draft,
            journalLines: lines,
            requestId: 'rollback-$stage',
          ),
          throwsA(isA<StateError>()),
          reason: 'Failure at $stage must abort the whole posting.',
        );

        expect(await database.query('vouchers'), isEmpty, reason: stage);
        expect(await database.query('journal_entries'), isEmpty, reason: stage);
        expect(await database.query('journal_lines'), isEmpty, reason: stage);
        expect(await database.query('lah_alayh_ledger'), isEmpty,
            reason: stage);
        expect(await database.query('idempotency_keys'), isEmpty,
            reason: stage);
        expect(await database.query('audit_logs'), isEmpty, reason: stage);
        final cash = await database.query('cash_accounts');
        expect(cash.single['current_balance'], 100, reason: stage);
        final scaled = await database.query(
          'money_scaled_values',
          where: 'source_table=? AND source_column=?',
          whereArgs: ['cash_accounts', 'current_balance'],
        );
        expect(scaled.single['value_scaled'], 1000000, reason: stage);
      }
    },
  );

  test(
    'cash transfer posts journal and updates both scaled balances once',
    () async {
      await database.insert('chart_of_accounts', {
        'id': 'destination-chart',
        'is_postable': 1,
      });
      await database.insert('chart_of_accounts', {
        'id': 'fee-chart',
        'is_postable': 1,
      });
      await database.insert('cash_accounts', {
        'id': 'cash-2',
        'branch_id': 'branch-1',
        'account_id': 'destination-chart',
        'currency_code': 'YER',
        'current_balance': 20,
        'is_active': 1,
      });
      await database.insert('money_scaled_values', {
        'source_table': 'cash_accounts',
        'source_record_key': '{"id":"cash-2"}',
        'source_column': 'current_balance',
        'currency_code': 'YER',
        'value_scaled': 200000,
        'source_value_text': '20.0000',
        'scale': 10000,
        'migration_version': 9,
        'migrated_at': '2026-12-13T00:00:00Z',
      });
      final service = FinancePostingService(
        database: database,
        runner: DatabaseTransactionRunner(database),
      );
      final draft = CashTransferDraft(
        fromAccount: const CashAccountSnapshot(
          id: 'cash-1',
          currencyCode: 'YER',
          isActive: true,
        ),
        toAccount: const CashAccountSnapshot(
          id: 'cash-2',
          currencyCode: 'YER',
          isActive: true,
        ),
        amount: Money.parse('25.00'),
        fee: Money.parse('0.50'),
      );
      final first = await service.transferCash(
        session: session,
        draft: draft,
        requestId: 'transfer-once',
        feeAccountId: 'fee-chart',
      );
      final second = await service.transferCash(
        session: session,
        draft: draft,
        requestId: 'transfer-once',
        feeAccountId: 'fee-chart',
      );

      expect(second, first);
      expect(await database.query('cash_transfers'), hasLength(1));
      expect(await database.query('journal_entries'), hasLength(1));
      expect(await database.query('journal_lines'), hasLength(3));
      final sourceMoney = await database.query(
        'money_scaled_values',
        where: 'source_table=? AND source_record_key=? AND source_column=?',
        whereArgs: ['cash_accounts', '{"id":"cash-1"}', 'current_balance'],
      );
      final destinationMoney = await database.query(
        'money_scaled_values',
        where: 'source_table=? AND source_record_key=? AND source_column=?',
        whereArgs: ['cash_accounts', '{"id":"cash-2"}', 'current_balance'],
      );
      expect(sourceMoney.single['value_scaled'], 745000);
      expect(destinationMoney.single['value_scaled'], 450000);
      expect(await database.query('idempotency_keys'), hasLength(1));
      expect(await database.query('audit_logs'), hasLength(1));
    },
  );

  test(
    'voucher idempotency key rejects a changed payload without side effects',
    () async {
      final service = FinancePostingService(
        database: database,
        runner: DatabaseTransactionRunner(database),
      );
      Future<String> post(String amountText) {
        final amount = Money.parse(amountText);
        final draft = VoucherDraft(
          type: VoucherType.receipt,
          partyId: 'party-1',
          amount: amount,
          currencyCode: 'YER',
          cashAccount: const CashAccountSnapshot(
            id: 'cash-1',
            currencyCode: 'YER',
            isActive: true,
          ),
        );
        final lines = [
          JournalLineDraft(
            accountId: 'cash-chart',
            side: JournalSide.debit,
            amount: amount,
          ),
          JournalLineDraft(
            accountId: 'party-chart',
            side: JournalSide.credit,
            amount: amount,
            partyId: 'party-1',
          ),
        ];
        return service.postVoucher(
          session: session,
          draft: draft,
          journalLines: lines,
          requestId: 'voucher-idempotency-payload',
        );
      }

      final originalId = await post('10.00');
      await expectLater(post('11.00'), throwsA(isA<StateError>()));

      final vouchers = await database.query('vouchers');
      expect(vouchers, hasLength(1));
      expect(vouchers.single['id'], originalId);
      expect(vouchers.single['amount'], 10.0);
      expect(await database.query('journal_entries'), hasLength(1));
      expect(await database.query('journal_lines'), hasLength(2));
      expect(await database.query('lah_alayh_ledger'), hasLength(1));
      expect(await database.query('idempotency_keys'), hasLength(1));
      expect(await database.query('audit_logs'), hasLength(1));

      final cash = await database.query('cash_accounts');
      expect(cash.single['current_balance'], 110.0);
      final scaledCash = await database.query(
        'money_scaled_values',
        where: 'source_table=? AND source_record_key=? AND source_column=?',
        whereArgs: ['cash_accounts', '{"id":"cash-1"}', 'current_balance'],
      );
      expect(scaledCash.single['value_scaled'], 1100000);
    },
  );

}
