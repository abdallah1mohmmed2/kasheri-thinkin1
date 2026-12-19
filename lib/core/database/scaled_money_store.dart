import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'scaled_money_codec.dart';
import 'v9_scaled_money_migration.dart';

class ScaledMoneyStore {
  const ScaledMoneyStore._();

  /// Monetary fields stored as scaled INTEGERs in feature-owned tables.
  ///
  /// These fields are sidecar-only: unlike [write], [writeScaledOnly] never
  /// mirrors a decimal value into the source table.
  static const Map<String, List<String>> scaledOnlyFields = {
    'purchase_invoice_draft_items': [
      'unit_cost_scaled',
      'discount_amount_scaled',
      'line_total_scaled',
    ],
  };

  static Future<int?> read(
    DatabaseExecutor executor, {
    required String table,
    required Map<String, Object?> primaryKey,
    required String column,
  }) async {
    _validateField(table, column);
    return _readSidecar(
      executor,
      table: table,
      primaryKey: primaryKey,
      column: column,
    );
  }

  /// Reads an INTEGER-scaled field that has no legacy REAL source column.
  static Future<int?> readScaledOnly(
    DatabaseExecutor executor, {
    required String table,
    required Map<String, Object?> primaryKey,
    required String column,
  }) async {
    _validateScaledOnlyField(table, column);
    return _readSidecar(
      executor,
      table: table,
      primaryKey: primaryKey,
      column: column,
    );
  }

  static Future<int?> _readSidecar(
    DatabaseExecutor executor, {
    required String table,
    required Map<String, Object?> primaryKey,
    required String column,
  }) async {
    if (primaryKey.isEmpty) throw ArgumentError('A primary key is required.');
    final rows = await executor.query(
      'money_scaled_values',
      columns: ['value_scaled'],
      where: 'source_table = ? AND source_record_key = ? AND source_column = ?',
      whereArgs: [table, _recordKey(primaryKey), column],
      limit: 1,
    );
    return rows.isEmpty ? null : (rows.single['value_scaled'] as num).toInt();
  }

  /// Writes the scaled integer and mirrors its decimal text to the legacy REAL
  /// column in the same transaction. The mirror is compatibility-only.
  static Future<void> write(
    Transaction transaction, {
    required String table,
    required Map<String, Object?> primaryKey,
    required String column,
    required int valueScaled,
    String? currencyCode,
  }) async {
    _validateField(table, column);
    if (primaryKey.isEmpty) throw ArgumentError('A primary key is required.');
    final where =
        primaryKey.keys.map((key) => '${_identifier(key)} = ?').join(' AND ');
    final args = primaryKey.values.toList();
    final affected = await transaction.rawUpdate(
      'UPDATE "${_identifier(table)}" SET "${_identifier(column)}" = ? WHERE $where',
      [ScaledMoneyCodec.format(valueScaled), ...args],
    );
    if (affected != 1) {
      throw StateError(
          'Expected exactly one row for $table.$column; found $affected.');
    }
    await _writeSidecar(
      transaction,
      table: table,
      primaryKey: primaryKey,
      column: column,
      valueScaled: valueScaled,
      currencyCode: currencyCode,
    );
  }

  /// Writes only to money_scaled_values for an approved INTEGER-only field.
  ///
  /// The source row must already exist. No UPDATE is issued against the source
  /// table, so no REAL compatibility mirror can be created accidentally.
  static Future<void> writeScaledOnly(
    Transaction transaction, {
    required String table,
    required Map<String, Object?> primaryKey,
    required String column,
    required int valueScaled,
    required String currencyCode,
  }) async {
    _validateScaledOnlyField(table, column);
    if (primaryKey.isEmpty) throw ArgumentError('A primary key is required.');
    if (currencyCode.trim().isEmpty) {
      throw ArgumentError('A currency code is required for scaled money.');
    }
    final where =
        primaryKey.keys.map((key) => '${_identifier(key)} = ?').join(' AND ');
    final rows = await transaction.rawQuery(
      'SELECT 1 FROM "${_identifier(table)}" WHERE $where LIMIT 2',
      primaryKey.values.toList(),
    );
    if (rows.length != 1) {
      throw StateError(
        'Expected exactly one source row for $table; found ${rows.length}.',
      );
    }
    await _writeSidecar(
      transaction,
      table: table,
      primaryKey: primaryKey,
      column: column,
      valueScaled: valueScaled,
      currencyCode: currencyCode.trim().toUpperCase(),
    );
  }

  static Future<void> _writeSidecar(
    Transaction transaction, {
    required String table,
    required Map<String, Object?> primaryKey,
    required String column,
    required int valueScaled,
    required String? currencyCode,
  }) async {
    await transaction.insert(
      'money_scaled_values',
      {
        'source_table': table,
        'source_record_key': _recordKey(primaryKey),
        'source_column': column,
        'currency_code': currencyCode,
        'value_scaled': valueScaled,
        'source_value_text': ScaledMoneyCodec.format(valueScaled),
        'scale': ScaledMoneyCodec.scale,
        'migration_version': V9ScaledMoneyMigration.version,
        'migrated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Removes all sidecar values belonging to a source record.
  static Future<void> deleteRecord(
    Transaction transaction, {
    required String table,
    required Map<String, Object?> primaryKey,
  }) async {
    _identifier(table);
    if (primaryKey.isEmpty) throw ArgumentError('A primary key is required.');
    await transaction.delete(
      'money_scaled_values',
      where: 'source_table = ? AND source_record_key = ?',
      whereArgs: [table, _recordKey(primaryKey)],
    );
  }

  static Future<void> deleteScaledOnly(
    Transaction transaction, {
    required String table,
    required Map<String, Object?> primaryKey,
    required String column,
  }) async {
    _validateScaledOnlyField(table, column);
    if (primaryKey.isEmpty) throw ArgumentError('A primary key is required.');
    await transaction.delete(
      'money_scaled_values',
      where: 'source_table = ? AND source_record_key = ? AND source_column = ?',
      whereArgs: [table, _recordKey(primaryKey), column],
    );
  }

  static String _recordKey(Map<String, Object?> key) {
    final sorted = key.keys.toList()..sort();
    return jsonEncode({for (final name in sorted) name: key[name]});
  }

  static void _validateField(String table, String column) {
    final fields = V9ScaledMoneyMigration.moneyColumns[table];
    if (fields == null || !fields.contains(column)) {
      throw ArgumentError('Unknown monetary field: $table.$column');
    }
  }

  static void _validateScaledOnlyField(String table, String column) {
    final fields = scaledOnlyFields[table];
    if (fields == null || !fields.contains(column)) {
      throw ArgumentError('Unknown scaled-only monetary field: $table.$column');
    }
  }

  static String _identifier(String value) {
    if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(value)) {
      throw ArgumentError.value(value, 'identifier');
    }
    return value;
  }
}
