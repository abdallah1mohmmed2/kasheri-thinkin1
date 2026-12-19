import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/branch_session_service.dart';
import '../../../core/database/database_transaction_runner.dart';

/// A purchase invoice header that is explicitly not financially posted.
class PurchaseInvoiceDraft {
  const PurchaseInvoiceDraft({
    required this.id,
    required this.branchId,
    required this.invoiceNo,
    required this.supplierId,
    required this.invoiceDate,
    required this.currencyCode,
    required this.status,
    this.supplierInvoiceNo,
    this.warehouseId,
    this.notes,
    this.createdAt,
  });

  final String id;
  final String branchId;
  final String invoiceNo;
  final String supplierId;
  final String invoiceDate;
  final String currencyCode;
  final String status;
  final String? supplierInvoiceNo;
  final String? warehouseId;
  final String? notes;
  final String? createdAt;

  factory PurchaseInvoiceDraft.fromMap(Map<String, Object?> row) =>
      PurchaseInvoiceDraft(
        id: row['id']! as String,
        branchId: row['branch_id']! as String,
        invoiceNo: row['invoice_no']! as String,
        supplierId: row['party_id']! as String,
        invoiceDate: row['invoice_date']! as String,
        currencyCode: row['currency_code']! as String,
        status: row['status']! as String,
        supplierInvoiceNo: row['supplier_invoice_no'] as String?,
        warehouseId: row['warehouse_id'] as String?,
        notes: row['notes'] as String?,
        createdAt: row['created_at'] as String?,
      );
}

/// Persists draft headers only. It never writes payments, journal entries,
/// stock batches, stock movements, supplier balances, or invoice item costs.
/// Item valuation is deferred because schema v8 stores those amounts as REAL.
class PurchaseInvoiceDraftRepository {
  PurchaseInvoiceDraftRepository(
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

  Future<PurchaseInvoiceDraft> create({
    required String branchId,
    required String invoiceNo,
    required String supplierId,
    required String invoiceDate,
    String currencyCode = 'YER',
    String? supplierInvoiceNo,
    String? warehouseId,
    String? notes,
    String? clientUuid,
  }) async {
    final branch = _branch(branchId);
    final number = invoiceNo.trim();
    final supplier = supplierId.trim();
    final currency = currencyCode.trim().toUpperCase();
    if (branch.isEmpty) {
      throw ArgumentError.value(branchId, 'branchId', 'الفرع مطلوب');
    }
    if (number.isEmpty) {
      throw ArgumentError.value(invoiceNo, 'invoiceNo', 'رقم الفاتورة مطلوب');
    }
    if (supplier.isEmpty) {
      throw ArgumentError.value(supplierId, 'supplierId', 'المورد مطلوب');
    }
    _validateDate(invoiceDate);
    final id = _uuid.v4();

    return _runner.run(
        session: _session,
        action: 'PURCHASE_DRAFT_CREATED',
        entityType: 'purchase_invoices',
        entityId: id,
        newData: {'invoice_no': number, 'party_id': supplier},
        operation: (txn) async {
          await _validateSupplier(txn, branch, supplier);
          await _validateCurrency(txn, currency);
          if (warehouseId != null && warehouseId.trim().isNotEmpty) {
            await _validateWarehouse(txn, branch, warehouseId.trim());
          }
          final now = DateTime.now().toUtc().toIso8601String();
          await txn.insert('purchase_invoices', {
            'id': id,
            'branch_id': branch,
            'invoice_no': number,
            'supplier_invoice_no': _clean(supplierInvoiceNo),
            'client_uuid': _clean(clientUuid),
            'party_id': supplier,
            'warehouse_id': _clean(warehouseId),
            'invoice_date': invoiceDate,
            'currency_code': currency,
            'status': 'DRAFT',
            'created_at': now,
            'updated_at': now,
            'notes': _clean(notes),
          });
          final rows = await txn.query(
            'purchase_invoices',
            where: 'id = ? AND branch_id = ? AND status = ?',
            whereArgs: [id, branch, 'DRAFT'],
            limit: 1,
          );
          if (rows.isEmpty) {
            throw StateError('تعذر حفظ مسودة فاتورة الشراء');
          }
          return PurchaseInvoiceDraft.fromMap(rows.single);
        });
  }

  Future<PurchaseInvoiceDraft> update({
    required String branchId,
    required String id,
    required String invoiceNo,
    required String supplierId,
    required String invoiceDate,
    String currencyCode = 'YER',
    String? supplierInvoiceNo,
    String? warehouseId,
    String? notes,
  }) async {
    final branch = _branch(branchId);
    final number = invoiceNo.trim();
    final supplier = supplierId.trim();
    final currency = currencyCode.trim().toUpperCase();
    if (branch.isEmpty || number.isEmpty || supplier.isEmpty) {
      throw ArgumentError('الفرع ورقم الفاتورة والمورد حقول مطلوبة');
    }
    _validateDate(invoiceDate);
    return _runner.run(
        session: _session,
        action: 'PURCHASE_DRAFT_UPDATED',
        entityType: 'purchase_invoices',
        entityId: id,
        newData: {'invoice_no': number, 'party_id': supplier},
        operation: (txn) async {
          await _validateSupplier(txn, branch, supplier);
          await _validateCurrency(txn, currency);
          if (warehouseId != null && warehouseId.trim().isNotEmpty) {
            await _validateWarehouse(txn, branch, warehouseId.trim());
          }
          final now = DateTime.now().toUtc().toIso8601String();
          final changed = await txn.update(
            'purchase_invoices',
            {
              'invoice_no': number,
              'supplier_invoice_no': _clean(supplierInvoiceNo),
              'party_id': supplier,
              'warehouse_id': _clean(warehouseId),
              'invoice_date': invoiceDate,
              'currency_code': currency,
              'notes': _clean(notes),
              'updated_at': now,
            },
            where: "id = ? AND branch_id = ? AND status = 'DRAFT' "
                'AND deleted_at IS NULL',
            whereArgs: [id, branch],
          );
          if (changed != 1) {
            throw StateError('المسودة غير موجودة أو لم تعد قابلة للتعديل');
          }
          final rows = await txn.query(
            'purchase_invoices',
            where: "id = ? AND branch_id = ? AND status = 'DRAFT' "
                'AND deleted_at IS NULL',
            whereArgs: [id, branch],
            limit: 1,
          );
          return PurchaseInvoiceDraft.fromMap(rows.single);
        });
  }

  /// Soft-deletes a draft header; posted invoices cannot be deleted here.
  Future<bool> remove({
    required String branchId,
    required String id,
  }) async {
    final branch = _branch(branchId);
    final invoice = id.trim();
    if (branch.isEmpty || invoice.isEmpty) return false;
    return _runner.run(
      session: _session,
      action: 'PURCHASE_DRAFT_DELETED',
      entityType: 'purchase_invoices',
      entityId: invoice,
      operation: (txn) async {
        final changed = await txn.update(
          'purchase_invoices',
          {'deleted_at': DateTime.now().toUtc().toIso8601String()},
          where: "id = ? AND branch_id = ? AND status = 'DRAFT' "
              'AND deleted_at IS NULL',
          whereArgs: [invoice, branch],
        );
        return changed == 1;
      },
    );
  }

  Future<PurchaseInvoiceDraft?> getById({
    required String branchId,
    required String id,
  }) async {
    await _validateRead(branchId);
    final rows = await _db.query(
      'purchase_invoices',
      where: 'id = ? AND branch_id = ? AND status = ? AND deleted_at IS NULL',
      whereArgs: [id, branchId, 'DRAFT'],
      limit: 1,
    );
    return rows.isEmpty ? null : PurchaseInvoiceDraft.fromMap(rows.single);
  }

  Future<List<PurchaseInvoiceDraft>> list({
    required String branchId,
    String search = '',
  }) async {
    await _validateRead(branchId);
    final branch = _branch(branchId);
    if (branch.isEmpty) {
      throw ArgumentError.value(branchId, 'branchId', 'الفرع مطلوب');
    }
    final term = search.trim();
    final where = StringBuffer(
      'branch_id = ? AND status = ? AND deleted_at IS NULL',
    );
    final args = <Object?>[branch, 'DRAFT'];
    if (term.isNotEmpty) {
      where.write(' AND (invoice_no LIKE ? OR supplier_invoice_no LIKE ?)');
      args.addAll(['%$term%', '%$term%']);
    }
    final rows = await _db.query(
      'purchase_invoices',
      where: where.toString(),
      whereArgs: args,
      orderBy: 'invoice_date DESC, created_at DESC',
    );
    return rows.map(PurchaseInvoiceDraft.fromMap).toList(growable: false);
  }

  Future<void> _validateSupplier(
    Transaction txn,
    String branchId,
    String supplierId,
  ) async {
    final rows = await txn.query(
      'parties',
      columns: ['id'],
      where: "id = ? AND branch_id = ? AND party_type IN ('SUPPLIER','BOTH') "
          'AND is_active = 1 AND deleted_at IS NULL',
      whereArgs: [supplierId, branchId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw ArgumentError.value(
        supplierId,
        'supplierId',
        'المورد غير موجود أو غير نشط أو لا يتبع الفرع المحدد',
      );
    }
  }

  Future<void> _validateCurrency(Transaction txn, String currency) async {
    final rows = await txn.query(
      'currencies',
      columns: ['code'],
      where: 'code = ? AND is_active = 1',
      whereArgs: [currency],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw ArgumentError.value(
        currency,
        'currencyCode',
        'العملة غير موجودة أو غير مفعّلة',
      );
    }
  }

  Future<void> _validateWarehouse(
    Transaction txn,
    String branchId,
    String warehouseId,
  ) async {
    final rows = await txn.query(
      'warehouses',
      columns: ['id'],
      where: 'id = ? AND branch_id = ? AND deleted_at IS NULL',
      whereArgs: [warehouseId, branchId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw ArgumentError.value(
        warehouseId,
        'warehouseId',
        'المخزن غير موجود أو لا يتبع الفرع المحدد',
      );
    }
  }

  void _validateDate(String value) {
    final parsed = DateTime.tryParse(value);
    final isDateOnly = value.length == 10 &&
        RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(value) &&
        parsed != null &&
        parsed.toIso8601String().substring(0, 10) == value;
    if (!isDateOnly) {
      throw ArgumentError.value(
        value,
        'invoiceDate',
        'تاريخ الفاتورة غير صالح؛ استخدم YYYY-MM-DD',
      );
    }
  }

  String? _clean(String? value) {
    final result = value?.trim();
    return result == null || result.isEmpty ? null : result;
  }
}
