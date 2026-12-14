import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/branch_session_service.dart';
import '../database/database_transaction_runner.dart';
import '../database/scaled_money_store.dart';
import 'journal_models.dart';
import 'journal_validator.dart';
import 'money.dart';
import 'party_balance.dart';
import 'treasury_models.dart';
import 'treasury_validator.dart';

/// Atomic persistence for journals, vouchers, cash transfers and party ledger.
class FinancePostingService {
  FinancePostingService({
    required this.database,
    required this.runner,
    void Function(String stage)? onStage,
  }) : _onStage = onStage;

  final Database database;
  final DatabaseTransactionRunner runner;
  final void Function(String stage)? _onStage;
  static const _uuid = Uuid();
  static const _journalValidator = JournalDraftValidator();
  static const _treasuryValidator = TreasuryValidator();

  Future<String> postJournal({
    required BranchSessionContext session,
    required JournalDraft draft,
    required String currencyCode,
    required String requestId,
  }) {
    _journalValidator.validate(draft);
    final id = _uuid.v4();
    return _idempotent(
      session: session,
      requestId: requestId,
      method: 'POST',
      path: '/finance/journals',
      hash: _hash({
        'type': 'journal',
        'branch': session.branchId,
        'currency': currencyCode,
        'date': draft.entryDate.toIso8601String(),
        'description': draft.description,
        'lines': draft.lines.map(_lineMap).toList(),
      }),
      action: 'JOURNAL_POSTED',
      entityType: 'journal_entries',
      entityId: id,
      operation: (txn) async {
        await _journal(txn, session, id, draft, currencyCode, 'MANUAL', id);
        _onStage?.call('journal_posted');
        return id;
      },
    );
  }

  Future<String> postVoucher({
    required BranchSessionContext session,
    required VoucherDraft draft,
    required List<JournalLineDraft> journalLines,
    required String requestId,
    String? description,
  }) {
    _treasuryValidator.validateVoucher(draft);
    if (draft.type == VoucherType.adjustment || draft.cashAccount == null) {
      throw ArgumentError('Receipt/payment vouchers require a cash account.');
    }
    final partySide = draft.type == VoucherType.receipt
        ? JournalSide.credit
        : JournalSide.debit;
    if (!journalLines.any(
      (line) =>
          line.partyId == draft.partyId &&
          line.side == partySide &&
          line.amount == draft.amount,
    )) {
      throw ArgumentError(
        'The voucher journal must post the exact voucher amount to its party.',
      );
    }
    final journalDraft = JournalDraft(
      entryDate: DateTime.now().toUtc(),
      description: description ?? 'Voucher',
      lines: journalLines,
      branchId: session.branchId,
    );
    _journalValidator.validate(journalDraft);
    final id = _uuid.v4(), journalId = _uuid.v4();
    final type = draft.type == VoucherType.receipt ? 'RECEIPT' : 'PAYMENT';
    return _idempotent(
      session: session,
      requestId: requestId,
      method: 'POST',
      path: '/finance/vouchers',
      hash: _hash({
        'type': type,
        'branch': session.branchId,
        'party': draft.partyId,
        'cash': draft.cashAccount!.id,
        'amount': draft.amount.scaled,
        'currency': draft.currencyCode,
        'description': description,
        'lines': journalLines.map(_lineMap).toList(),
      }),
      action: 'VOUCHER_POSTED',
      entityType: 'vouchers',
      entityId: id,
      operation: (txn) async {
        await _party(txn, draft.partyId, session.branchId);
        final cash = await _cash(
          txn,
          draft.cashAccount!.id,
          session.branchId,
          draft.currencyCode,
        );
        final cashChartId = cash['account_id'] as String?;
        if (cashChartId == null)
          throw StateError('Cash account has no chart account.');
        final cashSide = draft.type == VoucherType.receipt
            ? JournalSide.debit
            : JournalSide.credit;
        if (!journalLines.any(
          (line) =>
              line.accountId == cashChartId &&
              line.side == cashSide &&
              line.amount == draft.amount,
        )) {
          throw ArgumentError(
            'The voucher journal must post the exact voucher amount to its cash account.',
          );
        }
        await _journal(
          txn,
          session,
          journalId,
          journalDraft,
          draft.currencyCode,
          'VOUCHER',
          id,
        );
        final no = 'VCH-' + DateTime.now().microsecondsSinceEpoch.toString();
        await txn.insert('vouchers', {
          'id': id,
          'branch_id': session.branchId,
          'voucher_no': no,
          'client_uuid': requestId,
          'voucher_type': type,
          'party_id': draft.partyId,
          'cash_account_id': draft.cashAccount!.id,
          'amount': draft.amount.toDecimal(fractionDigits: 4),
          'currency_code': draft.currencyCode,
          'exchange_rate': 1.0,
          'voucher_date': journalDraft.entryDate.toIso8601String(),
          'description': description,
          'journal_entry_id': journalId,
          'created_by': session.userId,
        });
        await _money(
          txn,
          'vouchers',
          id,
          'amount',
          draft.amount,
          draft.currencyCode,
        );
        _onStage?.call('voucher_saved');
        await _cashDelta(
          txn,
          draft.cashAccount!.id,
          draft.currencyCode,
          draft.type == VoucherType.receipt ? draft.amount : -draft.amount,
        );
        await _ledger(
          txn,
          partyId: draft.partyId,
          journalId: journalId,
          documentId: id,
          documentNo: no,
          documentType: 'VOUCHER',
          description: description ?? 'Voucher $type',
          currency: draft.currencyCode,
          amount: draft.amount,
          partyOwes: draft.type == VoucherType.payment,
        );
        _onStage?.call('voucher_ledger_saved');
        return id;
      },
    );
  }

  Future<String> transferCash({
    required BranchSessionContext session,
    required CashTransferDraft draft,
    required String requestId,
    required String feeAccountId,
    String? walletReceiptNo,
    String? notes,
  }) {
    _treasuryValidator.validateTransfer(draft);
    if (draft.fee.scaled > 0 && feeAccountId.trim().isEmpty) {
      throw ArgumentError('Fee account is required for a non-zero fee.');
    }
    final id = _uuid.v4(), journalId = _uuid.v4();
    return _idempotent(
      session: session,
      requestId: requestId,
      method: 'POST',
      path: '/finance/cash-transfers',
      hash: _hash({
        'from': draft.fromAccount.id,
        'to': draft.toAccount.id,
        'amount': draft.amount.scaled,
        'fee': draft.fee.scaled,
        'feeAccount': feeAccountId,
        'branch': session.branchId,
        'currency': draft.fromAccount.currencyCode,
        'walletReceiptNo': walletReceiptNo,
        'notes': notes,
      }),
      action: 'CASH_TRANSFER_POSTED',
      entityType: 'cash_transfers',
      entityId: id,
      operation: (txn) async {
        final from = await _cash(
          txn,
          draft.fromAccount.id,
          session.branchId,
          draft.fromAccount.currencyCode,
        );
        final to = await _cash(
          txn,
          draft.toAccount.id,
          session.branchId,
          draft.toAccount.currencyCode,
        );
        final fromChart = from['account_id'] as String?;
        final toChart = to['account_id'] as String?;
        if (fromChart == null || toChart == null) {
          throw StateError('Both cash accounts require chart-account links.');
        }
        if (draft.fee.scaled > 0) await _account(txn, feeAccountId);
        final lines = <JournalLineDraft>[
          JournalLineDraft(
            accountId: toChart,
            side: JournalSide.debit,
            amount: draft.amount,
            memo: 'Transfer destination',
          ),
          JournalLineDraft(
            accountId: fromChart,
            side: JournalSide.credit,
            amount: draft.amount + draft.fee,
            memo: 'Transfer source',
          ),
          if (draft.fee.scaled > 0)
            JournalLineDraft(
              accountId: feeAccountId,
              side: JournalSide.debit,
              amount: draft.fee,
              memo: 'Transfer fee',
            ),
        ];
        final jd = JournalDraft(
          entryDate: DateTime.now().toUtc(),
          description: notes ?? 'Cash transfer',
          lines: lines,
          branchId: session.branchId,
        );
        _journalValidator.validate(jd);
        await _journal(
          txn,
          session,
          journalId,
          jd,
          draft.fromAccount.currencyCode,
          'CASH_TRANSFER',
          id,
        );
        final no = 'TRF-' + DateTime.now().microsecondsSinceEpoch.toString();
        await txn.insert('cash_transfers', {
          'id': id,
          'branch_id': session.branchId,
          'transfer_no': no,
          'client_uuid': requestId,
          'from_account_id': draft.fromAccount.id,
          'to_account_id': draft.toAccount.id,
          'amount': draft.amount.toDecimal(fractionDigits: 4),
          'fee_amount': draft.fee.toDecimal(fractionDigits: 4),
          'wallet_receipt_no': walletReceiptNo,
          'journal_entry_id': journalId,
          'created_by': session.userId,
          'transfer_date': jd.entryDate.toIso8601String(),
          'notes': notes,
        });
        await _money(
          txn,
          'cash_transfers',
          id,
          'amount',
          draft.amount,
          draft.fromAccount.currencyCode,
        );
        await _money(
          txn,
          'cash_transfers',
          id,
          'fee_amount',
          draft.fee,
          draft.fromAccount.currencyCode,
        );
        _onStage?.call('transfer_saved');
        await _cashDelta(
          txn,
          draft.fromAccount.id,
          draft.fromAccount.currencyCode,
          -(draft.amount + draft.fee),
        );
        await _cashDelta(
          txn,
          draft.toAccount.id,
          draft.toAccount.currencyCode,
          draft.amount,
        );
        _onStage?.call('transfer_balances_saved');
        return id;
      },
    );
  }

  Future<PartyBalance> partyBalance({
    required String partyId,
    required String currencyCode,
    required String branchId,
  }) async {
    final p = await database.query(
      'parties',
      columns: ['id'],
      where:
          'id=? AND is_active=1 AND deleted_at IS NULL AND (branch_id IS NULL OR branch_id=?)',
      whereArgs: [partyId, branchId],
      limit: 1,
    );
    if (p.isEmpty) throw StateError('Party is unavailable in this branch.');
    final rows = await database.query(
      'lah_alayh_ledger',
      columns: ['id'],
      where: 'party_id=? AND currency_code=?',
      whereArgs: [partyId, currencyCode],
    );
    var lah = BigInt.zero, alayh = BigInt.zero;
    for (final row in rows) {
      final id = row['id'] as String;
      final scaledLah = await ScaledMoneyStore.read(
        database,
        table: 'lah_alayh_ledger',
        primaryKey: {'id': id},
        column: 'lah_amount',
      );
      final scaledAlayh = await ScaledMoneyStore.read(
        database,
        table: 'lah_alayh_ledger',
        primaryKey: {'id': id},
        column: 'alayh_amount',
      );
      if (scaledLah == null || scaledAlayh == null) {
        throw StateError(
          'Party ledger has an unscaled monetary row; reconcile before reading.',
        );
      }
      lah += BigInt.from(scaledLah);
      alayh += BigInt.from(scaledAlayh);
    }
    final total = lah - alayh;
    if (total < BigInt.from(-0x8000000000000000) ||
        total > BigInt.from(0x7fffffffffffffff))
      throw RangeError('Party balance overflow.');
    return PartyBalance(Money.fromScaled(total.toInt()));
  }

  Future<void> _journal(
    Transaction txn,
    BranchSessionContext session,
    String id,
    JournalDraft draft,
    String currency,
    String sourceType,
    String sourceId,
  ) async {
    _journalValidator.validate(draft);
    await txn.insert('journal_entries', {
      'id': id,
      'branch_id': session.branchId,
      'entry_date': draft.entryDate.toIso8601String(),
      'description': draft.description,
      'source_type': sourceType,
      'source_id': sourceId,
      'is_posted': 0,
      'created_by': session.userId,
    });
    for (final line in draft.lines) {
      await _account(txn, line.accountId);
      if (line.partyId != null)
        await _party(txn, line.partyId!, session.branchId);
      final lineId = _uuid.v4();
      final dr = line.side == JournalSide.debit ? line.amount : Money.zero;
      final cr = line.side == JournalSide.credit ? line.amount : Money.zero;
      await txn.insert('journal_lines', {
        'id': lineId,
        'journal_entry_id': id,
        'account_id': line.accountId,
        'party_id': line.partyId,
        'dr_amount': dr.toDecimal(fractionDigits: 4),
        'cr_amount': cr.toDecimal(fractionDigits: 4),
        'memo': line.memo,
      });
      await _money(txn, 'journal_lines', lineId, 'dr_amount', dr, currency);
      await _money(txn, 'journal_lines', lineId, 'cr_amount', cr, currency);
      _onStage?.call('journal_line_saved');
    }
    await txn.update(
      'journal_entries',
      {'is_posted': 1},
      where: 'id=? AND branch_id=? AND is_posted=0',
      whereArgs: [id, session.branchId],
    );
  }

  Future<void> _ledger(
    Transaction txn, {
    required String partyId,
    required String journalId,
    required String documentId,
    required String documentNo,
    required String documentType,
    required String description,
    required String currency,
    required Money amount,
    required bool partyOwes,
  }) async {
    final id = _uuid.v4(),
        alayh = partyOwes ? amount : Money.zero,
        lah = partyOwes ? Money.zero : amount;
    await txn.insert('lah_alayh_ledger', {
      'id': id,
      'party_id': partyId,
      'description': description,
      'doc_type': documentType,
      'doc_id': documentId,
      'doc_no': documentNo,
      'alayh_amount': alayh.toDecimal(fractionDigits: 4),
      'lah_amount': lah.toDecimal(fractionDigits: 4),
      'currency_code': currency,
      'exchange_rate': 1.0,
      'journal_entry_id': journalId,
    });
    await _money(txn, 'lah_alayh_ledger', id, 'alayh_amount', alayh, currency);
    await _money(txn, 'lah_alayh_ledger', id, 'lah_amount', lah, currency);
  }

  Future<void> _cashDelta(
    Transaction txn,
    String id,
    String currency,
    Money delta,
  ) async {
    final old = await ScaledMoneyStore.read(
      txn,
      table: 'cash_accounts',
      primaryKey: {'id': id},
      column: 'current_balance',
    );
    if (old == null)
      throw StateError(
        'Scaled cash balance is missing; reconcile before posting.',
      );
    await _money(
      txn,
      'cash_accounts',
      id,
      'current_balance',
      Money.fromScaled(old) + delta,
      currency,
    );
  }

  Future<void> _money(
    Transaction txn,
    String table,
    String id,
    String column,
    Money value,
    String currency,
  ) =>
      ScaledMoneyStore.write(
        txn,
        table: table,
        primaryKey: {'id': id},
        column: column,
        valueScaled: value.scaled,
        currencyCode: currency,
      );

  Future<Map<String, Object?>> _cash(
    Transaction txn,
    String id,
    String branch,
    String currency,
  ) async {
    final rows = await txn.query(
      'cash_accounts',
      where:
          'id=? AND is_active=1 AND deleted_at IS NULL AND (branch_id IS NULL OR branch_id=?) AND currency_code=?',
      whereArgs: [id, branch, currency],
      limit: 1,
    );
    if (rows.isEmpty)
      throw StateError('Cash account is unavailable for this branch/currency.');
    return rows.single;
  }

  Future<void> _party(Transaction txn, String id, String branch) async {
    final rows = await txn.query(
      'parties',
      columns: ['id'],
      where:
          'id=? AND is_active=1 AND deleted_at IS NULL AND (branch_id IS NULL OR branch_id=?)',
      whereArgs: [id, branch],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Party is unavailable for this branch.');
  }

  Future<void> _account(Transaction txn, String id) async {
    final rows = await txn.query(
      'chart_of_accounts',
      columns: ['id'],
      where: 'id=? AND is_postable=1 AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Posting account is unavailable.');
  }

  Future<String> _idempotent({
    required BranchSessionContext session,
    required String requestId,
    required String method,
    required String path,
    required String hash,
    required String action,
    required String entityType,
    required String entityId,
    required Future<String> Function(Transaction) operation,
  }) async {
    if (requestId.trim().isEmpty) throw ArgumentError('requestId is required.');
    try {
      return await runner.run<String>(
        session: session,
        action: action,
        entityType: entityType,
        entityId: entityId,
        requestId: requestId,
        newData: {'request_hash': hash},
        operation: (txn) async {
          final found = await txn.query(
            'idempotency_keys',
            where: 'key=?',
            whereArgs: [requestId],
            limit: 1,
          );
          if (found.isNotEmpty) {
            final row = found.single;
            if (row['user_id'] != session.userId ||
                row['request_hash'] != hash ||
                row['request_method'] != method ||
                row['request_path'] != path) {
              throw StateError(
                'Idempotency key was used for a different request.',
              );
            }
            final body = row['response_body'] as String?;
            if (body == null)
              throw StateError('Idempotency response is incomplete.');
            final previousId =
                (jsonDecode(body) as Map<String, dynamic>)['id'] as String;
            throw _IdempotentReplay(previousId);
          }
          await txn.insert('idempotency_keys', {
            'key': requestId,
            'user_id': session.userId,
            'request_method': method,
            'request_path': path,
            'request_hash': hash,
            'response_status': 201,
          });
          final result = await operation(txn);
          await txn.update(
            'idempotency_keys',
            {
              'response_body': jsonEncode({'id': result}),
            },
            where: 'key=?',
            whereArgs: [requestId],
          );
          _onStage?.call('idempotency_saved');
          return result;
        },
      );
    } on _IdempotentReplay catch (replay) {
      return replay.documentId;
    }
  }

  static Map<String, Object?> _lineMap(JournalLineDraft l) => {
        'account': l.accountId,
        'side': l.side.name,
        'amount': l.amount.scaled,
        'party': l.partyId,
        'memo': l.memo,
      };
  static String _hash(Map<String, Object?> value) =>
      sha256.convert(utf8.encode(jsonEncode(value))).toString();
}

class _IdempotentReplay implements Exception {
  const _IdempotentReplay(this.documentId);
  final String documentId;
}
