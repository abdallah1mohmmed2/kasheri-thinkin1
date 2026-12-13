import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'scaled_money_codec.dart';
import 'v9_scaled_money_migration.dart';

class ScaledMoneyStore {
  const ScaledMoneyStore._();

  static Future<int?> read(
    DatabaseExecutor executor, {
    required String table,
    required Map<String, Object?> primaryKey,
    required String column,
  }) async {
    _validateField(table, column);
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

  static Future<void> deleteRecord(
    Transaction transaction, {
    required String table,
    required Map<String, Object?> primaryKey,
  }) async {
    _identifier(table);
    await transaction.delete(
      'money_scaled_values',
      where: 'source_table = ? AND source_record_key = ?',
      whereArgs: [table, _recordKey(primaryKey)],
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

  static String _identifier(String value) {
    if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(value)) {
      throw ArgumentError.value(value, 'identifier');
    }
    return value;
  }
}
