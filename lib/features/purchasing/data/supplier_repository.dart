import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/branch_session_service.dart';
import '../../../core/database/database_transaction_runner.dart';

/// A supplier backed by the existing Schema v8 `parties` table.
class Supplier {
  const Supplier({
    required this.id,
    required this.branchId,
    required this.name,
    required this.paymentDueDays,
    required this.isActive,
    this.code,
    this.phone,
    this.address,
    this.notes,
    this.createdAt,
  });

  final String id;
  final String branchId;
  final String name;
  final int paymentDueDays;
  final bool isActive;
  final String? code;
  final String? phone;
  final String? address;
  final String? notes;
  final String? createdAt;

  factory Supplier.fromMap(Map<String, Object?> row) => Supplier(
        id: row['id']! as String,
        branchId: row['branch_id']! as String,
        name: row['name']! as String,
        paymentDueDays: row['payment_due_days'] as int? ?? 30,
        isActive: (row['is_active'] as int? ?? 1) == 1,
        code: row['code'] as String?,
        phone: row['phone'] as String?,
        address: row['address'] as String?,
        notes: row['notes'] as String?,
        createdAt: row['created_at'] as String?,
      );
}

/// Supplier CRUD is deliberately limited to non-financial party data.
/// Invoice posting, balances and payments belong to the coordinated engines.
class SupplierRepository {
  SupplierRepository(
    this._db, {
    required BranchSessionContext session,
    DatabaseTransactionRunner? runner,
    Uuid? uuid,
  })  : _session = session,
        _runner = runner ?? DatabaseTransactionRunner(_db),
        _uuid = uuid ?? const Uuid();

  final Database _db;
  final BranchSessionContext _session;
  final DatabaseTransactionRunner _runner;
  final Uuid _uuid;

  String _branch(String requested) {
    if (requested != _session.branchId) {
      throw StateError(
          'The requested branch does not match the active session.');
    }
    return _session.branchId;
  }

  Future<void> _validateRead(String requested) async {
    _branch(requested);
    await BranchSessionService(_db).validate(_session);
  }

  Future<Supplier> create({
    required String branchId,
    required String name,
    String? code,
    String? phone,
    String? address,
    String? notes,
    int paymentDueDays = 30,
  }) async {
    final normalizedBranch = _branch(branchId);
    final normalizedName = name.trim();
    if (normalizedBranch.isEmpty) {
      throw ArgumentError.value(branchId, 'branchId', 'يجب تحديد الفرع');
    }
    if (normalizedName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'اسم المورد مطلوب');
    }
    if (paymentDueDays < 0) {
      throw ArgumentError.value(
        paymentDueDays,
        'paymentDueDays',
        'مدة السداد لا يمكن أن تكون سالبة',
      );
    }

    final id = _uuid.v4();
    await _runner.run(
      session: _session,
      action: 'SUPPLIER_CREATED',
      entityType: 'parties',
      entityId: id,
      newData: {'name': normalizedName, 'code': _clean(code)},
      operation: (txn) async {
        await txn.insert('parties', {
          'id': id,
          'branch_id': normalizedBranch,
          'code': _clean(code),
          'name': normalizedName,
          'party_type': 'SUPPLIER',
          'phone': _clean(phone),
          'address': _clean(address),
          'payment_due_days': paymentDueDays,
          'notes': _clean(notes),
          'is_active': 1,
        });
      },
    );
    return (await getById(branchId: normalizedBranch, id: id))!;
  }

  Future<Supplier?> getById({
    required String branchId,
    required String id,
  }) async {
    await _validateRead(branchId);
    final rows = await _db.query(
      'parties',
      where: "id = ? AND branch_id = ? AND party_type IN ('SUPPLIER','BOTH') "
          'AND deleted_at IS NULL',
      whereArgs: [id, branchId],
      limit: 1,
    );
    return rows.isEmpty ? null : Supplier.fromMap(rows.first);
  }

  Future<List<Supplier>> list({
    required String branchId,
    String search = '',
    bool activeOnly = false,
  }) async {
    await _validateRead(branchId);
    final query = search.trim();
    final clauses = <String>[
      'branch_id = ?',
      "party_type IN ('SUPPLIER','BOTH')",
      'deleted_at IS NULL',
    ];
    final args = <Object?>[branchId];
    if (activeOnly) clauses.add('is_active = 1');
    if (query.isNotEmpty) {
      clauses.add('(name LIKE ? OR code LIKE ? OR phone LIKE ?)');
      final pattern = '%$query%';
      args.addAll([pattern, pattern, pattern]);
    }
    final rows = await _db.query(
      'parties',
      where: clauses.join(' AND '),
      whereArgs: args,
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Supplier.fromMap).toList(growable: false);
  }

  Future<bool> update(Supplier supplier) async {
    if (supplier.name.trim().isEmpty) {
      throw ArgumentError.value(supplier.name, 'name', 'اسم المورد مطلوب');
    }
    if (supplier.paymentDueDays < 0) {
      throw ArgumentError.value(
        supplier.paymentDueDays,
        'paymentDueDays',
        'مدة السداد لا يمكن أن تكون سالبة',
      );
    }
    final branch = _branch(supplier.branchId);
    return _runner.run(
      session: _session,
      action: 'SUPPLIER_UPDATED',
      entityType: 'parties',
      entityId: supplier.id,
      newData: {'name': supplier.name.trim(), 'is_active': supplier.isActive},
      operation: (txn) async {
        final changed = await txn.update(
          'parties',
          {
            'code': _clean(supplier.code),
            'name': supplier.name.trim(),
            'phone': _clean(supplier.phone),
            'address': _clean(supplier.address),
            'payment_due_days': supplier.paymentDueDays,
            'notes': _clean(supplier.notes),
            'is_active': supplier.isActive ? 1 : 0,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: "id = ? AND branch_id = ? "
              "AND party_type IN ('SUPPLIER','BOTH') AND deleted_at IS NULL",
          whereArgs: [supplier.id, branch],
        );
        return changed == 1;
      },
    );
  }

  Future<bool> deactivate({
    required String branchId,
    required String id,
  }) async {
    final branch = _branch(branchId);
    return _runner.run(
      session: _session,
      action: 'SUPPLIER_DEACTIVATED',
      entityType: 'parties',
      entityId: id,
      operation: (txn) async {
        final changed = await txn.update(
          'parties',
          {
            'is_active': 0,
            'deleted_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: "id = ? AND branch_id = ? "
              "AND party_type IN ('SUPPLIER','BOTH') AND deleted_at IS NULL",
          whereArgs: [id, branch],
        );
        return changed == 1;
      },
    );
  }

  String? _clean(String? value) {
    final result = value?.trim();
    return result == null || result.isEmpty ? null : result;
  }
}
