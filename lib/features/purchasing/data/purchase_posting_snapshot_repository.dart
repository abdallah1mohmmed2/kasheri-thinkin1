import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/database/branch_session_service.dart';
import '../../../core/database/scaled_money_store.dart';

const int _purchaseScale = 10000;
final BigInt _maxSqliteInteger = BigInt.from(0x7fffffffffffffff);

/// Immutable, validated data handed to the purchase-posting orchestrator.
///
/// All quantities, conversion factors and monetary values use scale 10,000.
/// This object is a read-only snapshot: it never writes stock or finance data.
class PostablePurchaseLineSnapshot {
  const PostablePurchaseLineSnapshot({
    required this.id,
    required this.productId,
    required this.unitName,
    required this.quantityScaled,
    required this.bonusQuantityScaled,
    required this.conversionFactorScaled,
    required this.baseQuantityScaled,
    required this.unitCostScaled,
    required this.discountAmountScaled,
    required this.lineTotalScaled,
    this.unitId,
    this.batchNo,
    this.expiryDate,
  });

  final String id;
  final String productId;
  final String? unitId;
  final String unitName;
  final int quantityScaled;
  final int bonusQuantityScaled;
  final int conversionFactorScaled;
  final int baseQuantityScaled;
  final int unitCostScaled;
  final int discountAmountScaled;
  final int lineTotalScaled;
  final String? batchNo;
  final String? expiryDate;

  Map<String, Object?> toCanonicalMap() => {
        'id': id,
        'productId': productId,
        'unitId': unitId,
        'unitName': unitName,
        'quantityScaled': quantityScaled,
        'bonusQuantityScaled': bonusQuantityScaled,
        'conversionFactorScaled': conversionFactorScaled,
        'baseQuantityScaled': baseQuantityScaled,
        'unitCostScaled': unitCostScaled,
        'discountAmountScaled': discountAmountScaled,
        'lineTotalScaled': lineTotalScaled,
        'batchNo': batchNo,
        'expiryDate': expiryDate,
      };
}

/// A validated purchase invoice snapshot. The totals are derived from lines;
/// legacy Schema v8 REAL totals are deliberately never trusted or populated.
class PostablePurchaseSnapshot {
  PostablePurchaseSnapshot({
    required this.invoiceId,
    required this.branchId,
    required this.invoiceNo,
    required this.supplierId,
    required this.currencyCode,
    required this.invoiceDate,
    required this.warehouseId,
    required List<PostablePurchaseLineSnapshot> lines,
    required this.subtotalScaled,
    required this.discountTotalScaled,
    required this.netTotalScaled,
    required this.snapshotHash,
  }) : lines = List.unmodifiable(lines);

  final String invoiceId;
  final String branchId;
  final String invoiceNo;
  final String supplierId;
  final String currencyCode;
  final String invoiceDate;
  final String warehouseId;
  final List<PostablePurchaseLineSnapshot> lines;
  final int subtotalScaled;
  final int discountTotalScaled;
  final int netTotalScaled;
  final String snapshotHash;
}

/// Agent 05-owned validation boundary for the future Agent 06 orchestrator.
///
/// Both methods require the caller's SQLite transaction. They never open a
/// nested transaction and never write stock, accounting, cash or party ledgers.
/// The caller owns the outer transaction, audit event and posting orchestration.
class PurchasePostingSnapshotRepository {
  const PurchasePostingSnapshotRepository();

  Future<PostablePurchaseSnapshot> loadPostablePurchaseSnapshot(
    Transaction txn,
    BranchSessionContext session,
    String invoiceId,
  ) async {
    await _validateSession(txn, session);
    final headers = await txn.query(
      'purchase_invoices',
      where: "id = ? AND branch_id = ? AND status = 'DRAFT' "
          'AND deleted_at IS NULL',
      whereArgs: [invoiceId, session.branchId],
      limit: 1,
    );
    if (headers.isEmpty) {
      throw StateError('فاتورة الشراء غير موجودة أو ليست مسودة صالحة');
    }
    final header = headers.single;
    final supplierId = header['party_id'] as String;
    final currencyCode =
        (header['currency_code'] as String? ?? '').trim().toUpperCase();
    final warehouseId = (header['warehouse_id'] as String?)?.trim();
    final invoiceDate = header['invoice_date'] as String;

    final supplier = await txn.query(
      'parties',
      columns: ['id'],
      where: "id = ? AND branch_id = ? "
          "AND party_type IN ('SUPPLIER','BOTH') "
          'AND is_active = 1 AND deleted_at IS NULL',
      whereArgs: [supplierId, session.branchId],
      limit: 1,
    );
    if (supplier.isEmpty) throw StateError('المورد غير صالح أو غير نشط');

    final currencies = await txn.query(
      'currencies',
      columns: ['code'],
      where: 'code = ? AND is_active = 1',
      whereArgs: [currencyCode],
      limit: 1,
    );
    if (currencyCode.isEmpty || currencies.isEmpty) {
      throw StateError('عملة فاتورة الشراء غير موجودة أو غير مفعّلة');
    }
    if (warehouseId == null || warehouseId.isEmpty) {
      throw StateError('يجب تحديد مخزن صالح قبل ترحيل فاتورة الشراء');
    }
    final warehouses = await txn.query(
      'warehouses',
      columns: ['id'],
      where: 'id = ? AND branch_id = ? AND deleted_at IS NULL',
      whereArgs: [warehouseId, session.branchId],
      limit: 1,
    );
    if (warehouses.isEmpty) throw StateError('مخزن الفاتورة غير صالح');

    _validateDate(invoiceDate);
    final itemRows = await txn.query(
      'purchase_invoice_draft_items',
      where: 'invoice_id = ?',
      whereArgs: [invoiceId],
      orderBy: 'id',
    );
    if (itemRows.isEmpty) throw StateError('لا يمكن ترحيل فاتورة بلا بنود');

    var subtotal = BigInt.zero;
    var discounts = BigInt.zero;
    var net = BigInt.zero;
    final lines = <PostablePurchaseLineSnapshot>[];
    for (final row in itemRows) {
      final productId = row['product_id'] as String;
      final products = await txn.query(
        'products',
        columns: ['id', 'base_unit_name'],
        where: "id = ? AND (branch_id = ? OR branch_id IS NULL) "
            'AND is_active = 1 AND deleted_at IS NULL',
        whereArgs: [productId, session.branchId],
        limit: 1,
      );
      if (products.isEmpty) throw StateError('يوجد صنف غير صالح في الفاتورة');

      final unitId = row['unit_id'] as String?;
      final unitName = (row['unit_name'] as String).trim();
      final conversionScaled =
          (row['conversion_factor_scaled'] as num).toInt();
      if (conversionScaled <= 0) throw StateError('معامل تحويل غير صالح');
      if (unitId == null) {
        if (products.single['base_unit_name'] != unitName ||
            conversionScaled != _purchaseScale) {
          throw StateError('الوحدة الأساسية لا تطابق بيانات الصنف');
        }
      } else {
        final units = await txn.query(
          'product_units_barcodes',
          columns: ['conversion_factor'],
          where: 'id = ? AND product_id = ? AND unit_name = ? '
              'AND deleted_at IS NULL',
          whereArgs: [unitId, productId, unitName],
          limit: 1,
        );
        if (units.isEmpty ||
            _decimalToScaled(units.single['conversion_factor'] as num) !=
                conversionScaled) {
          throw StateError('وحدة القياس أو معامل التحويل تغير بعد الحفظ');
        }
      }

      final id = row['id'] as String;
      final key = {'id': id};
      final unitCostValue = await ScaledMoneyStore.readScaledOnly(
        txn,
        table: 'purchase_invoice_draft_items',
        primaryKey: key,
        column: 'unit_cost_scaled',
      );
      final discountValue = await ScaledMoneyStore.readScaledOnly(
        txn,
        table: 'purchase_invoice_draft_items',
        primaryKey: key,
        column: 'discount_amount_scaled',
      );
      if (unitCostValue == null || discountValue == null) {
        throw StateError('بيانات المبالغ الدقيقة لأحد البنود ناقصة');
      }
      final unitCost = unitCostValue;
      final discount = discountValue;
      final storedTotal = await ScaledMoneyStore.readScaledOnly(
            txn,
            table: 'purchase_invoice_draft_items',
            primaryKey: key,
            column: 'line_total_scaled',
          );
      final quantity = (row['quantity_scaled'] as num).toInt();
      final bonus = (row['bonus_quantity_scaled'] as num).toInt();
      if (quantity <= 0 || bonus < 0 || unitCost < 0 || discount < 0) {
        throw StateError('كمية أو تكلفة أو خصم غير صالح في أحد البنود');
      }
      final gross = _multiplyScaled(quantity, unitCost);
      if (discount > gross) throw StateError('خصم البند يتجاوز قيمته');
      final calculatedLineTotal = gross - discount;
      if (storedTotal == null || storedTotal != calculatedLineTotal) {
        throw StateError('إجمالي أحد البنود لا يطابق إعادة الحساب');
      }
      final baseQtyBig = _multiplyScaledBigInt(
        BigInt.from(quantity) + BigInt.from(bonus),
        BigInt.from(conversionScaled),
      );
      _checkInt64(baseQtyBig, 'كمية المخزون الأساسية');
      final baseQty = baseQtyBig.toInt();
      subtotal += BigInt.from(gross);
      discounts += BigInt.from(discount);
      net += BigInt.from(calculatedLineTotal);
      _checkInt64(subtotal, 'إجمالي الفاتورة');
      _checkInt64(discounts, 'إجمالي الخصومات');
      _checkInt64(net, 'صافي الفاتورة');

      final batchNo = (row['batch_no'] as String?)?.trim();
      final expiryDate = (row['expiry_date'] as String?)?.trim();
      if (expiryDate != null && expiryDate.isNotEmpty) _validateDate(expiryDate);
      lines.add(PostablePurchaseLineSnapshot(
        id: id,
        productId: productId,
        unitId: unitId,
        unitName: unitName,
        quantityScaled: quantity,
        bonusQuantityScaled: bonus,
        conversionFactorScaled: conversionScaled,
        baseQuantityScaled: baseQty,
        unitCostScaled: unitCost,
        discountAmountScaled: discount,
        lineTotalScaled: calculatedLineTotal,
        batchNo: batchNo == null || batchNo.isEmpty ? null : batchNo,
        expiryDate: expiryDate == null || expiryDate.isEmpty ? null : expiryDate,
      ));
    }

    final canonical = <String, Object?>{
      'invoiceId': invoiceId,
      'branchId': session.branchId,
      'invoiceNo': header['invoice_no'],
      'supplierId': supplierId,
      'currencyCode': currencyCode,
      'invoiceDate': invoiceDate,
      'warehouseId': warehouseId,
      'subtotalScaled': subtotal.toInt(),
      'discountTotalScaled': discounts.toInt(),
      'netTotalScaled': net.toInt(),
      'lines': lines.map((line) => line.toCanonicalMap()).toList(),
    };
    final hash = sha256.convert(utf8.encode(jsonEncode(canonical))).toString();
    return PostablePurchaseSnapshot(
      invoiceId: invoiceId,
      branchId: session.branchId,
      invoiceNo: header['invoice_no'] as String,
      supplierId: supplierId,
      currencyCode: currencyCode,
      invoiceDate: invoiceDate,
      warehouseId: warehouseId,
      lines: lines,
      subtotalScaled: subtotal.toInt(),
      discountTotalScaled: discounts.toInt(),
      netTotalScaled: net.toInt(),
      snapshotHash: hash,
    );
  }

  /// Atomically locks the draft as POSTED and records its one-time posting ID.
  ///
  /// Call only after the orchestrator has completed inventory and finance
  /// writes in this same transaction. A failed later operation rolls this
  /// transition back with the outer transaction.
  Future<void> markPurchasePostedInTransaction(
    Transaction txn,
    BranchSessionContext session,
    String invoiceId,
    String expectedSnapshotHash,
    String postingId,
  ) async {
    await _validateSession(txn, session);
    final normalizedPostingId = postingId.trim();
    if (normalizedPostingId.isEmpty) {
      throw ArgumentError.value(postingId, 'postingId', 'معرّف الترحيل مطلوب');
    }
    final current = await loadPostablePurchaseSnapshot(txn, session, invoiceId);
    if (current.snapshotHash != expectedSnapshotHash) {
      throw StateError('تغيرت الفاتورة بعد إنشاء النسخة؛ أعد تحميلها');
    }
    await txn.execute('''
      CREATE TABLE IF NOT EXISTS purchase_invoice_posting_guards (
        invoice_id TEXT PRIMARY KEY REFERENCES purchase_invoices(id),
        posting_id TEXT NOT NULL UNIQUE,
        snapshot_hash TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        posted_at TEXT NOT NULL
      )
    ''');
    final existing = await txn.query(
      'purchase_invoice_posting_guards',
      where: 'invoice_id = ? OR posting_id = ?',
      whereArgs: [invoiceId, normalizedPostingId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      throw StateError('فاتورة الشراء أو معرّف الترحيل مستخدم مسبقاً');
    }
    final changed = await txn.update(
      'purchase_invoices',
      {
        'status': 'POSTED',
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: "id = ? AND branch_id = ? AND status = 'DRAFT' "
          'AND deleted_at IS NULL',
      whereArgs: [invoiceId, session.branchId],
    );
    if (changed != 1) {
      throw StateError('تعذر قفل المسودة؛ ربما تم ترحيلها مسبقاً');
    }
    await txn.insert('purchase_invoice_posting_guards', {
      'invoice_id': invoiceId,
      'posting_id': normalizedPostingId,
      'snapshot_hash': current.snapshotHash,
      'branch_id': session.branchId,
      'posted_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> _validateSession(
    DatabaseExecutor txn,
    BranchSessionContext session,
  ) async {
    final rows = await txn.rawQuery('''
      SELECT s.id FROM active_branch_sessions s
      JOIN users u ON u.id = s.user_id
      JOIN branches b ON b.id = s.branch_id
      JOIN user_branch_memberships m
        ON m.user_id = s.user_id AND m.branch_id = s.branch_id
      WHERE s.id = ? AND s.user_id = ? AND s.branch_id = ?
        AND s.is_active = 1 AND s.ended_at IS NULL
        AND u.is_active = 1 AND u.deleted_at IS NULL
        AND b.is_active = 1 AND b.deleted_at IS NULL AND m.is_active = 1
        AND s.device_id IS ?
      LIMIT 1
    ''', [
      session.sessionId,
      session.userId,
      session.branchId,
      session.deviceId,
    ]);
    if (rows.isEmpty) throw StateError('جلسة المستخدم أو عضوية الفرع غير صالحة');
  }

  static int _decimalToScaled(num value) {
    final text = value.toString().toLowerCase();
    final parsed = double.tryParse(text);
    if (parsed == null || !parsed.isFinite || parsed <= 0) {
      throw StateError('معامل تحويل غير صالح');
    }
    final scaled = (parsed * _purchaseScale).round();
    if ((parsed - scaled / _purchaseScale).abs() > 0.000000001) {
      throw StateError('معامل التحويل يتجاوز دقة 4 منازل');
    }
    return scaled;
  }

  static int _multiplyScaled(int left, int right) =>
      _multiplyScaledBigInt(BigInt.from(left), BigInt.from(right)).toInt();

  static BigInt _multiplyScaledBigInt(BigInt left, BigInt right) {
    if (left < BigInt.zero || right < BigInt.zero) {
      throw StateError('قيمة سالبة غير صالحة');
    }
    final result = (left * right + BigInt.from(_purchaseScale ~/ 2)) ~/
        BigInt.from(_purchaseScale);
    _checkInt64(result, 'ناتج الضرب');
    return result;
  }

  static void _checkInt64(BigInt value, String label) {
    if (value < BigInt.zero || value > _maxSqliteInteger) {
      throw StateError('$label يتجاوز سعة SQLite INTEGER');
    }
  }

  static void _validateDate(String value) {
    final parsed = DateTime.tryParse(value);
    final valid = value.length == 10 &&
        RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) &&
        parsed != null &&
        parsed.toIso8601String().substring(0, 10) == value;
    if (!valid) throw StateError('التاريخ غير صالح؛ استخدم YYYY-MM-DD');
  }
}
