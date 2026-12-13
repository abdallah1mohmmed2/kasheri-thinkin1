import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import 'scaled_money_codec.dart';

class V9ScaledMoneyMigration {
  const V9ScaledMoneyMigration._();

  static const version = 9;
  static const batchSize = 250;

  /// v8 REAL columns remain untouched. This sidecar holds the v9 authoritative
  /// scaled integer values and a source-value audit trail during transition.
  static const Map<String, List<String>> moneyColumns = {
    'cash_accounts': ['current_balance'],
    'cash_transfers': ['amount', 'fee_amount'],
    'debt_collection_logs': ['promise_amount'],
    'employee_advances': ['amount', 'settled_amount'],
    'employees': ['base_salary'],
    'expense_budgets': ['budget_amount'],
    'expenses': ['amount'],
    'fx_reprice_items': ['old_price', 'new_cost_base', 'new_price'],
    'inter_branch_transfer_items': ['unit_cost'],
    'journal_lines': ['dr_amount', 'cr_amount'],
    'lah_alayh_ledger': ['alayh_amount', 'lah_amount', 'foreign_amount'],
    'loyalty_points_ledger': ['monetary_value'],
    'loyalty_programs': ['point_monetary_value'],
    'parties': ['credit_limit'],
    'partner_contracts': ['capital_amount'],
    'partner_withdrawals': ['amount'],
    'payroll_items': [
      'base_salary',
      'allowances',
      'deductions',
      'advances_deducted',
      'net_salary'
    ],
    'payroll_runs': ['total_net'],
    'price_cost_history': [
      'old_retail_price',
      'new_retail_price',
      'old_wholesale_price',
      'new_wholesale_price',
      'old_avg_cost',
      'new_avg_cost'
    ],
    'product_units_barcodes': [
      'retail_price',
      'wholesale_price',
      'purchase_price'
    ],
    'products': ['avg_cost'],
    'profit_distribution_items': ['amount'],
    'profit_distributions': ['net_profit'],
    'promotions': ['discount_amount', 'bundle_price'],
    'purchase_invoice_items': [
      'unit_cost',
      'foreign_unit_cost',
      'effective_base_cost',
      'line_total'
    ],
    'purchase_invoices': [
      'foreign_amount',
      'subtotal',
      'discount_amount',
      'net_total',
      'paid_total',
      'remaining_lah'
    ],
    'purchase_order_items': ['expected_unit_cost'],
    'purchase_return_items': ['unit_cost', 'line_total'],
    'purchase_returns': ['total_amount'],
    'sales_invoice_items': [
      'unit_price',
      'unit_cost',
      'line_discount',
      'line_total',
      'promo_discount'
    ],
    'sales_invoices': [
      'subtotal',
      'discount_amount',
      'net_total',
      'paid_total',
      'remaining_alayh',
      'change_given',
      'loyalty_discount'
    ],
    'sales_payments': ['amount'],
    'sales_return_items': ['unit_price', 'line_total'],
    'sales_returns': ['total_amount'],
    'shifts': [
      'opening_cash',
      'counted_cash',
      'expected_cash',
      'difference_amount'
    ],
    'stock_batches': ['unit_cost'],
    'stock_movements': ['unit_cost'],
    'stocktake_items': ['difference_value'],
    'vouchers': ['amount'],
    'write_offs': ['unit_cost'],
  };

  static Future<void> apply(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS schema_migrations (
        version INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        checksum TEXT NOT NULL,
        applied_at TEXT NOT NULL
      )
    ''');
    final applied = await db.query(
      'schema_migrations',
      columns: ['version'],
      where: 'version = ?',
      whereArgs: [version],
      limit: 1,
    );
    if (applied.isNotEmpty) return;

    await db.execute('''
      CREATE TABLE IF NOT EXISTS money_scaled_values (
        source_table TEXT NOT NULL,
        source_record_key TEXT NOT NULL,
        source_column TEXT NOT NULL,
        currency_code TEXT,
        value_scaled INTEGER NOT NULL,
        source_value_text TEXT NOT NULL,
        scale INTEGER NOT NULL DEFAULT 10000 CHECK (scale = 10000),
        migration_version INTEGER NOT NULL DEFAULT 9,
        migrated_at TEXT NOT NULL,
        PRIMARY KEY (source_table, source_record_key, source_column)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_money_scaled_lookup
      ON money_scaled_values(source_table, source_column, source_record_key)
    ''');

    var converted = 0;
    for (final entry in moneyColumns.entries) {
      converted += await _migrateTable(
        db,
        table: entry.key,
        moneyFields: entry.value,
      );
    }

    final descriptor = moneyColumns.entries
        .map((e) => '${e.key}:${e.value.join(',')}')
        .join('|');
    final checksum = sha256.convert(utf8.encode(descriptor)).toString();
    await db.insert('schema_migrations', {
      'version': version,
      'name': 'scaled-money-shadow-values',
      'checksum': checksum,
      'applied_at': DateTime.now().toUtc().toIso8601String(),
    });
    await db.execute('''
      CREATE TABLE IF NOT EXISTS money_migration_status (
        version INTEGER PRIMARY KEY,
        converted_values INTEGER NOT NULL,
        scale INTEGER NOT NULL CHECK (scale = 10000),
        completed_at TEXT NOT NULL
      )
    ''');
    await db.insert('money_migration_status', {
      'version': version,
      'converted_values': converted,
      'scale': ScaledMoneyCodec.scale,
      'completed_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  static Future<int> _migrateTable(
    Database db, {
    required String table,
    required List<String> moneyFields,
  }) async {
    final safeTable = _identifier(table);
    final info = await db.rawQuery('PRAGMA table_info("$safeTable")');
    final columns = {for (final row in info) row['name'].toString(): row};
    for (final field in moneyFields) {
      final column = columns[field];
      if (column == null ||
          !column['type'].toString().toUpperCase().contains('REAL')) {
        throw StateError(
            'Expected REAL column $table.$field during v9 migration.');
      }
    }
    final primaryKeys = info
        .where((row) => (row['pk'] as int? ?? 0) > 0)
        .toList()
      ..sort((a, b) => (a['pk'] as int).compareTo(b['pk'] as int));
    if (primaryKeys.isEmpty) {
      throw StateError('Cannot migrate $table without a primary key.');
    }
    final keyNames =
        primaryKeys.map((row) => _identifier(row['name'].toString())).toList();
    final recordKeyNames = [...keyNames]..sort();
    final orderBy = keyNames.map((name) => '"$name"').join(', ');
    final countRows =
        await db.rawQuery('SELECT COUNT(*) AS n FROM "$safeTable"');
    final rowCount = (countRows.first['n'] as num).toInt();
    var offset = 0;
    var converted = 0;
    while (offset < rowCount) {
      final rows = await db.rawQuery(
        'SELECT * FROM "$safeTable" ORDER BY $orderBy LIMIT ? OFFSET ?',
        [batchSize, offset],
      );
      if (rows.isEmpty) break;
      final migratedAt = DateTime.now().toUtc().toIso8601String();
      for (final row in rows) {
        final key = <String, Object?>{
          for (final name in recordKeyNames) name: row[name],
        };
        final recordKey = jsonEncode(key);
        final currency = row['currency_code']?.toString();
        for (final field in moneyFields) {
          final raw = row[field];
          if (raw == null) continue;
          final scaled = ScaledMoneyCodec.toScaled(raw as Object);
          await db.insert(
            'money_scaled_values',
            {
              'source_table': table,
              'source_record_key': recordKey,
              'source_column': field,
              'currency_code': currency,
              'value_scaled': scaled,
              'source_value_text': raw.toString(),
              'scale': ScaledMoneyCodec.scale,
              'migration_version': version,
              'migrated_at': migratedAt,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          converted++;
        }
      }
      offset += rows.length;
    }
    return converted;
  }

  static String _identifier(String value) {
    if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(value)) {
      throw ArgumentError.value(value, 'identifier');
    }
    return value;
  }
}
