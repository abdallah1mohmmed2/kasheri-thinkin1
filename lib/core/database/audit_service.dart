import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

class AuditService {
  const AuditService();

  static const genesisHash =
      '0000000000000000000000000000000000000000000000000000000000000000';

  /// Verifies every stored audit event and its link to the preceding event.
  /// Returns false on the first broken link or altered payload.
  Future<bool> verifyChain(DatabaseExecutor executor) async {
    final rows = await executor.query(
      'audit_logs',
      columns: [
        'prev_hash',
        'row_hash',
        'user_id',
        'branch_id',
        'action',
        'entity_type',
        'entity_id',
        'old_data',
        'new_data',
        'request_id',
        'event_at',
      ],
      orderBy: 'seq ASC',
    );
    var previousHash = genesisHash;
    for (final row in rows) {
      if (row['prev_hash'] != previousHash) return false;
      final canonical = jsonEncode([
        previousHash,
        row['user_id'],
        row['branch_id'],
        row['action'],
        row['entity_type'],
        row['entity_id'],
        row['old_data'],
        row['new_data'],
        row['request_id'],
        row['event_at'],
      ]);
      final expected = sha256.convert(utf8.encode(canonical)).toString();
      if (row['row_hash'] != expected) return false;
      previousHash = expected;
    }
    return true;
  }

  Future<String> append(
    Transaction transaction, {
    String? userId,
    String? branchId,
    required String action,
    required String entityType,
    String? entityId,
    Map<String, Object?>? oldData,
    Map<String, Object?>? newData,
    String? requestId,
  }) async {
    final last = await transaction.rawQuery(
      'SELECT row_hash FROM audit_logs ORDER BY seq DESC LIMIT 1',
    );
    final previousHash =
        last.isEmpty ? genesisHash : last.single['row_hash']! as String;
    final eventAt = DateTime.now().toUtc().toIso8601String();
    final oldJson = oldData == null ? null : jsonEncode(oldData);
    final newJson = newData == null ? null : jsonEncode(newData);
    final canonical = jsonEncode([
      previousHash,
      userId,
      branchId,
      action,
      entityType,
      entityId,
      oldJson,
      newJson,
      requestId,
      eventAt,
    ]);
    final rowHash = sha256.convert(utf8.encode(canonical)).toString();
    await transaction.insert('audit_logs', {
      'user_id': userId,
      'branch_id': branchId,
      'action': action,
      'entity_type': entityType,
      'entity_id': entityId,
      'old_data': oldJson,
      'new_data': newJson,
      'request_id': requestId,
      'event_at': eventAt,
      'prev_hash': previousHash,
      'row_hash': rowHash,
    });
    return rowHash;
  }
}
