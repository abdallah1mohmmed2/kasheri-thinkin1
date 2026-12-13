import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'audit_service.dart';

class BranchSessionContext {
  const BranchSessionContext({
    required this.sessionId,
    required this.userId,
    required this.branchId,
    this.deviceId,
  });

  final String sessionId;
  final String userId;
  final String branchId;
  final String? deviceId;
}

class BranchSessionService {
  BranchSessionService(this.database,
      {AuditService audit = const AuditService()})
      : _audit = audit;

  final Database database;
  final AuditService _audit;
  static const _uuid = Uuid();

  Future<BranchSessionContext> activate({
    required String userId,
    required String branchId,
    String? deviceId,
  }) async {
    return database.transaction((txn) async {
      final membership = await txn.rawQuery('''
        SELECT m.id FROM user_branch_memberships m
        JOIN users u ON u.id = m.user_id
        JOIN branches b ON b.id = m.branch_id
        WHERE m.user_id = ? AND m.branch_id = ?
          AND m.is_active = 1 AND u.is_active = 1 AND u.deleted_at IS NULL
          AND b.is_active = 1 AND b.deleted_at IS NULL
        LIMIT 1
      ''', [userId, branchId]);
      if (membership.isEmpty) {
        throw StateError(
            'User has no active membership in the requested branch.');
      }

      final old = await txn.query(
        'active_branch_sessions',
        columns: ['id', 'branch_id'],
        where: 'user_id = ? AND is_active = 1',
        whereArgs: [userId],
      );
      final now = DateTime.now().toUtc().toIso8601String();
      await txn.update(
        'active_branch_sessions',
        {'is_active': 0, 'ended_at': now},
        where: 'user_id = ? AND is_active = 1',
        whereArgs: [userId],
      );
      final sessionId = _uuid.v4();
      await txn.insert('active_branch_sessions', {
        'id': sessionId,
        'user_id': userId,
        'branch_id': branchId,
        'device_id': deviceId,
        'started_at': now,
        'last_seen_at': now,
        'is_active': 1,
      });
      await _audit.append(
        txn,
        userId: userId,
        branchId: branchId,
        action: 'BRANCH_SESSION_ACTIVATED',
        entityType: 'active_branch_sessions',
        entityId: sessionId,
        oldData: {'ended_sessions': old.map((row) => row['id']).toList()},
        newData: {'branch_id': branchId, 'device_id': deviceId},
      );
      return BranchSessionContext(
        sessionId: sessionId,
        userId: userId,
        branchId: branchId,
        deviceId: deviceId,
      );
    });
  }

  Future<BranchSessionContext?> activeForUser(String userId) async {
    final rows = await database.rawQuery('''
      SELECT s.id, s.branch_id, s.device_id
      FROM active_branch_sessions s
      JOIN users u ON u.id = s.user_id
      JOIN branches b ON b.id = s.branch_id
      JOIN user_branch_memberships m
        ON m.user_id = s.user_id AND m.branch_id = s.branch_id
      WHERE s.user_id = ? AND s.is_active = 1 AND s.ended_at IS NULL
        AND u.is_active = 1 AND u.deleted_at IS NULL
        AND b.is_active = 1 AND b.deleted_at IS NULL AND m.is_active = 1
      LIMIT 1
    ''', [userId]);
    if (rows.isEmpty) return null;
    final row = rows.single;
    return BranchSessionContext(
      sessionId: row['id'] as String,
      userId: userId,
      branchId: row['branch_id'] as String,
      deviceId: row['device_id'] as String?,
    );
  }

  Future<void> validate(BranchSessionContext context) async {
    final rows = await database.rawQuery('''
      SELECT s.id
      FROM active_branch_sessions s
      JOIN users u ON u.id = s.user_id
      JOIN branches b ON b.id = s.branch_id
      JOIN user_branch_memberships m
        ON m.user_id = s.user_id AND m.branch_id = s.branch_id
      WHERE s.id = ? AND s.user_id = ? AND s.branch_id = ?
        AND s.is_active = 1 AND s.ended_at IS NULL
        AND u.is_active = 1 AND u.deleted_at IS NULL
        AND b.is_active = 1 AND b.deleted_at IS NULL
        AND m.is_active = 1
        AND (? IS NULL OR s.device_id = ?)
      LIMIT 1
    ''', [
      context.sessionId,
      context.userId,
      context.branchId,
      context.deviceId,
      context.deviceId
    ]);
    if (rows.isEmpty) {
      throw StateError('The active user/branch session is missing or revoked.');
    }
  }

  Future<void> end(BranchSessionContext context) async {
    await database.transaction((txn) async {
      final changed = await txn.update(
        'active_branch_sessions',
        {
          'is_active': 0,
          'ended_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ? AND user_id = ? AND branch_id = ? AND is_active = 1',
        whereArgs: [context.sessionId, context.userId, context.branchId],
      );
      if (changed != 1) {
        throw StateError('Cannot end a session that is no longer active.');
      }
      await _audit.append(
        txn,
        userId: context.userId,
        branchId: context.branchId,
        action: 'BRANCH_SESSION_ENDED',
        entityType: 'active_branch_sessions',
        entityId: context.sessionId,
      );
    });
  }
}
