import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

class AuditService {
  const AuditService();

  static const genesisHash =
      '0000000000000000000000000000000000000000000000000000000000000000';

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
