import 'package:sqflite/sqflite.dart';

import '../../../core/database/scaled_money_store.dart';
import '../../../core/database/sqlite_database.dart';
import '../domain/report_models.dart';

/// Immutable row returned by a read-only report query.
///
/// Values remain in their SQLite source representation. This adapter does not
/// sum financial values, convert currencies, or round inventory quantities.
class ReportRecord {
  ReportRecord(Map<String, Object?> values)
      : values = Map<String, Object?>.unmodifiable(values);

  final Map<String, Object?> values;

  Object? operator [](String key) => values[key];
}

/// Reads an authoritative signed party balance in scale-10,000 units.
///
/// Production callers should delegate to
/// `FinancePostingService.partyBalance` and return
/// `balance.signedScaled.scaled`. The finance service owns all balance math.
typedef PartyBalanceReportReader = Future<int> Function({
  required String partyId,
  required String currencyCode,
  required String branchId,
});

/// Reads an exact scaled-money value through the foundation-owned reader.
///
/// The report feature does not import or duplicate the foundation storage layer.
typedef ScaledMoneyReportReader = Future<int?> Function({
  required String table,
  required Map<String, Object?> primaryKey,
  required String column,
});

/// Read-only, branch-scoped report queries over the existing Schema v8 tables.
///
/// The caller supplies the already-open database executor owned by the
/// application database service. No second connection is opened here.
class SqliteReportQueries {
  const SqliteReportQueries(
    this._database, {
    required ScaledMoneyReportReader readScaledMoney,
  }) : _readScaledMoney = readScaledMoney;

  final DatabaseExecutor _database;
  final ScaledMoneyReportReader _readScaledMoney;

  /// Creates the production report reader from the shared database provider.
  ///
  /// This awaits the provider-owned connection and binds monetary reads to
  /// the foundation ScaledMoneyStore. It never opens a second SQLite handle.
  static Future<SqliteReportQueries> fromProvider(
    SqliteDatabase provider,
  ) async {
    final database = await provider.database;
    return SqliteReportQueries(
      database,
      readScaledMoney: ({
        required String table,
        required Map<String, Object?> primaryKey,
        required String column,
      }) =>
          ScaledMoneyStore.read(
        database,
        table: table,
        primaryKey: primaryKey,
        column: column,
      ),
    );
  }

  Future<List<ReportRecord>> sales({
    required String branchId,
    required ReportDateRange range,
    String? status,
  }) async {
    _requireBranch(branchId);
    final clauses = <String>[
      'i.branch_id = ?',
      'i.deleted_at IS NULL',
      'date(i.invoice_date) BETWEEN date(?) AND date(?)',
    ];
    final args = <Object?>[
      branchId,
      _date(range.from),
      _date(range.through),
    ];
    if (status != null) {
      clauses.add('i.status = ?');
      args.add(status);
    }
    final rows = await _database.rawQuery('''
      SELECT i.id, i.invoice_no, i.invoice_date, i.status, i.currency_code,
             i.party_id, p.name AS party_name,
             COUNT(DISTINCT li.id) AS line_count
      FROM sales_invoices i
      LEFT JOIN parties p ON p.id = i.party_id
        AND (p.branch_id = i.branch_id OR p.branch_id IS NULL)
      LEFT JOIN sales_invoice_items li ON li.invoice_id = i.id
      WHERE ${clauses.join(' AND ')}
      GROUP BY i.id
      ORDER BY i.invoice_date DESC, i.id DESC
    ''', args);
    return _records(rows);
  }

  Future<List<ReportRecord>> salesReturns({
    required String branchId,
    required ReportDateRange range,
  }) async {
    _requireBranch(branchId);
    final rows = await _database.rawQuery('''
      SELECT r.id, r.return_no, r.return_date, r.original_invoice_id,
             r.party_id, p.name AS party_name,
             COUNT(DISTINCT ri.id) AS line_count
      FROM sales_returns r
      LEFT JOIN parties p ON p.id = r.party_id
        AND (p.branch_id = r.branch_id OR p.branch_id IS NULL)
      LEFT JOIN sales_return_items ri ON ri.return_id = r.id
      WHERE r.branch_id = ?
        AND date(r.return_date) BETWEEN date(?) AND date(?)
      GROUP BY r.id
      ORDER BY r.return_date DESC, r.id DESC
    ''', [branchId, _date(range.from), _date(range.through)]);
    return _records(rows);
  }

  Future<List<ReportRecord>> inventoryBatches({
    required String branchId,
    String? warehouseId,
    String? productId,
    bool positiveStockOnly = true,
  }) async {
    _requireBranch(branchId);
    final clauses = <String>['w.branch_id = ?', 'w.deleted_at IS NULL'];
    final args = <Object?>[branchId];
    if (warehouseId != null) {
      clauses.add('b.warehouse_id = ?');
      args.add(warehouseId);
    }
    if (productId != null) {
      clauses.add('b.product_id = ?');
      args.add(productId);
    }
    if (positiveStockOnly) clauses.add('b.qty_base > 0');
    final rows = await _database.rawQuery('''
      SELECT b.id AS batch_id, b.product_id, p.name AS product_name,
             b.warehouse_id, w.name AS warehouse_name, b.batch_no,
             b.expiry_date, b.qty_base, b.received_at
      FROM stock_batches b
      JOIN warehouses w ON w.id = b.warehouse_id
      JOIN products p ON p.id = b.product_id
        AND (p.branch_id = w.branch_id OR p.branch_id IS NULL)
      WHERE ${clauses.join(' AND ')}
      ORDER BY CASE WHEN b.expiry_date IS NULL THEN 1 ELSE 0 END,
               b.expiry_date, b.received_at, b.id
    ''', args);
    return _records(rows);
  }

  Future<List<ReportRecord>> purchases({
    required String branchId,
    required ReportDateRange range,
    String? status,
  }) async {
    _requireBranch(branchId);
    final clauses = <String>[
      'i.branch_id = ?',
      'i.deleted_at IS NULL',
      'date(i.invoice_date) BETWEEN date(?) AND date(?)',
    ];
    final args = <Object?>[
      branchId,
      _date(range.from),
      _date(range.through),
    ];
    if (status != null) {
      clauses.add('i.status = ?');
      args.add(status);
    }
    final rows = await _database.rawQuery('''
      SELECT i.id, i.invoice_no, i.invoice_date, i.status, i.currency_code,
             i.party_id, p.name AS supplier_name,
             i.warehouse_id, COUNT(DISTINCT li.id) AS line_count
      FROM purchase_invoices i
      JOIN parties p ON p.id = i.party_id
        AND (p.branch_id = i.branch_id OR p.branch_id IS NULL)
      LEFT JOIN purchase_invoice_items li ON li.invoice_id = i.id
      WHERE ${clauses.join(' AND ')}
      GROUP BY i.id
      ORDER BY i.invoice_date DESC, i.id DESC
    ''', args);
    return _records(rows);
  }

  Future<List<ReportRecord>> partyLedger({
    required String branchId,
    required ReportDateRange range,
    String? partyId,
    String? currencyCode,
  }) async {
    _requireBranch(branchId);
    final clauses = <String>[
      'p.branch_id = ?',
      'date(l.entry_date) BETWEEN date(?) AND date(?)',
    ];
    final args = <Object?>[
      branchId,
      _date(range.from),
      _date(range.through),
    ];
    if (partyId != null) {
      clauses.add('l.party_id = ?');
      args.add(partyId);
    }
    if (currencyCode != null) {
      clauses.add('l.currency_code = ?');
      args.add(currencyCode);
    }
    final rows = await _database.rawQuery('''
      SELECT l.id, l.party_id, p.name AS party_name, l.entry_date,
             l.description, l.doc_type, l.doc_id, l.doc_no,
             l.currency_code
      FROM lah_alayh_ledger l
      JOIN parties p ON p.id = l.party_id
      WHERE ${clauses.join(' AND ')}
      ORDER BY l.entry_date ASC, l.id ASC
    ''', args);
    final records = <ReportRecord>[];
    for (final row in rows) {
      final id = row['id'] as String;
      final scaledAlayh = await _readScaledMoney(
        table: 'lah_alayh_ledger',
        primaryKey: {'id': id},
        column: 'alayh_amount',
      );
      final scaledLah = await _readScaledMoney(
        table: 'lah_alayh_ledger',
        primaryKey: {'id': id},
        column: 'lah_amount',
      );
      if (scaledAlayh == null || scaledLah == null) {
        throw StateError(
          'Party ledger has an unscaled monetary row; reconcile before reporting.',
        );
      }
      records.add(
        ReportRecord({
          ...row,
          'alayh_amount_scaled': scaledAlayh,
          'lah_amount_scaled': scaledLah,
        }),
      );
    }
    return records;
  }

  /// Reads current party balances from the finance owner's read contract.
  ///
  /// This intentionally returns one row per party/currency pair. It does not
  /// aggregate currencies or derive balances from ledger rows. Shared-party
  /// ledger rows are excluded until a branch-safe ledger relation is defined.
  Future<List<ReportRecord>> partyBalances({
    required String branchId,
    required PartyBalanceReportReader readSignedBalance,
  }) async {
    _requireBranch(branchId);
    final parties = await _database.rawQuery('''
      SELECT DISTINCT p.id AS party_id, p.name AS party_name,
             l.currency_code
      FROM parties p
      JOIN lah_alayh_ledger l ON l.party_id = p.id
      WHERE p.branch_id = ?
        AND p.is_active = 1
        AND p.deleted_at IS NULL
      ORDER BY p.name, l.currency_code
    ''', [branchId]);

    final records = <ReportRecord>[];
    for (final party in parties) {
      final partyId = party['party_id'] as String;
      final currencyCode = party['currency_code'] as String;
      final balanceScaled = await readSignedBalance(
        partyId: partyId,
        currencyCode: currencyCode,
        branchId: branchId,
      );
      records.add(ReportRecord({
        'party_id': partyId,
        'party_name': party['party_name'],
        'currency_code': currencyCode,
        'balance_scaled': balanceScaled,
      }));
    }
    return List<ReportRecord>.unmodifiable(records);
  }

  static List<ReportRecord> _records(List<Map<String, Object?>> rows) =>
      rows.map(ReportRecord.new).toList(growable: false);

  static String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  static void _requireBranch(String branchId) {
    if (branchId.trim().isEmpty) {
      throw ArgumentError.value(branchId, 'branchId', 'Branch is required.');
    }
  }
}
