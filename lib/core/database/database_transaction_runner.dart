import 'package:sqflite/sqflite.dart';

import 'audit_service.dart';
import 'branch_session_service.dart';

class DatabaseTransactionRunner {
  DatabaseTransactionRunner(
    this.database, {
    AuditService audit = const AuditService(),
  }) : _audit = audit;

  final Database database;
  final AuditService _audit;

  Future<T> run<T>({
    required BranchSessionContext session,
    required String action,
    required String entityType,
    String? entityId,
    Map<String, Object?>? oldData,
    Map<String, Object?>? newData,
    String? requestId,
    required Future<T> Function(Transaction transaction) operation,
  }) {
    return database.transaction((txn) async {
      final valid = await txn.rawQuery('''
        SELECT s.id FROM active_branch_sessions s
        JOIN users u ON u.id = s.user_id
        JOIN branches b ON b.id = s.branch_id
        JOIN user_branch_memberships m
          ON m.user_id = s.user_id AND m.branch_id = s.branch_id
        WHERE s.id = ? AND s.user_id = ? AND s.branch_id = ?
          AND s.is_active = 1 AND s.ended_at IS NULL
          AND u.is_active = 1 AND u.deleted_at IS NULL
          AND b.is_active = 1 AND b.deleted_at IS NULL AND m.is_active = 1
          AND (? IS NULL OR s.device_id = ?)
        LIMIT 1
      ''', [
        session.sessionId,
        session.userId,
        session.branchId,
        session.deviceId,
        session.deviceId
      ]);
      if (valid.isEmpty) {
        throw StateError(
            'Transaction rejected: active branch session is invalid.');
      }
      await txn.update(
        'active_branch_sessions',
        {'last_seen_at': DateTime.now().toUtc().toIso8601String()},
        where: 'id = ? AND is_active = 1',
        whereArgs: [session.sessionId],
      );
      final result = await operation(txn);
      await _audit.append(
        txn,
        userId: session.userId,
        branchId: session.branchId,
        action: action,
        entityType: entityType,
        entityId: entityId,
        oldData: oldData,
        newData: newData,
        requestId: requestId,
      );
      return result;
    });
  }
}
