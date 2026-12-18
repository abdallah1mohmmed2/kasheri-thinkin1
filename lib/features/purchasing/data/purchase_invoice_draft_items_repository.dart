import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/branch_session_service.dart';
import '../../../core/database/database_transaction_runner.dart';
import '../../../core/database/scaled_money_store.dart';

const purchaseDraftScale = 10000;

/// One unposted line in a purchase invoice draft.
///
/// Quantity, conversion and money values are integer-scaled by 10,000.
/// This table is deliberately separate from Schema v8's REAL-valued
/// purchase_invoice_items table.
class PurchaseInvoiceDraftItem {
  const PurchaseInvoiceDraftItem({
    required this.id,
    required this.invoiceId,
    required this.productId,
    required this.unitName,
    required this.quantityScaled,
    required this.bonusQuantityScaled,
    required this.conversionFactorScaled,
    required this.unitCostScaled,
    required this.discountAmountScaled,
    required this.lineTotalScaled,
    this.unitId,
    this.batchNo,
    this.expiryDate,
  });

  final String id;
  final String invoiceId;
  final String productId;
  final String? unitId;
  final String unitName;
  final int quantityScaled;
  final int bonusQuantityScaled;
  final int conversionFactorScaled;
  final int unitCostScaled;
  final int discountAmountScaled;
  final int lineTotalScaled;
  final String? batchNo;
  final String? expiryDate;

  factory PurchaseInvoiceDraftItem.fromMap(Map<String, Object?> row) =>
      PurchaseInvoiceDraftItem(
        id: row['id']! as String,
        invoiceId: row['invoice_id']! as String,
        productId: row['product_id']! as String,
        unitId: row['unit_id'] as String?,
        unitName: row['unit_name']! as String,
        quantityScaled: row['quantity_scaled']! as int,
        bonusQuantityScaled: row['bonus_quantity_scaled']! as int,
        conversionFactorScaled: row['conversion_factor_scaled']! as int,
        unitCostScaled: row['unit_cost_scaled']! as int,
        discountAmountScaled: row['discount_amount_scaled']! as int,
        lineTotalScaled: row['line_total_scaled']! as int,
        batchNo: row['batch_no'] as String?,
        expiryDate: row['expiry_date'] as String?,
      );
}

/// Draft-only item persistence. No stock, accounting, balance or v8 REAL
/// monetary column is read or changed by this repository.
class PurchaseInvoiceDraftItemsRepository {
  PurchaseInvoiceDraftItemsRepository(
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

  Future<String> _currencyCode(
      DatabaseExecutor executor, String invoiceId) async {
    final rows = await executor.query(
      'purchase_invoices',
      columns: ['currency_code'],
      where: 'id = ? AND branch_id = ? AND status = ? AND deleted_at IS NULL',
      whereArgs: [invoiceId, _session.branchId, 'DRAFT'],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('مسودة الشراء غير موجودة');
    return (rows.single['currency_code'] as String? ?? 'YER').toUpperCase();
  }

  Future<PurchaseInvoiceDraftItem> _hydrate(
    DatabaseExecutor executor,
    Map<String, Object?> row,
  ) async {
    final key = {'id': row['id']};
    final unitCost = await ScaledMoneyStore.readScaledOnly(
      executor,
      table: 'purchase_invoice_draft_items',
      primaryKey: key,
      column: 'unit_cost_scaled',
    );
    final discount = await ScaledMoneyStore.readScaledOnly(
      executor,
      table: 'purchase_invoice_draft_items',
      primaryKey: key,
      column: 'discount_amount_scaled',
    );
    final total = await ScaledMoneyStore.readScaledOnly(
      executor,
      table: 'purchase_invoice_draft_items',
      primaryKey: key,
      column: 'line_total_scaled',
    );
    return PurchaseInvoiceDraftItem.fromMap({
      ...row,
      'unit_cost_scaled': unitCost ?? 0,
      'discount_amount_scaled': discount ?? 0,
      'line_total_scaled': total ?? 0,
    });
  }

  Future<void> _writeMoney(
    Transaction txn, {
    required String id,
    required String invoiceId,
    required int unitCostScaled,
    required int discountAmountScaled,
    required int lineTotalScaled,
  }) async {
    final currency = await _currencyCode(txn, invoiceId);
    final key = {'id': id};
    for (final entry in <String, int>{
      'unit_cost_scaled': unitCostScaled,
      'discount_amount_scaled': discountAmountScaled,
      'line_total_scaled': lineTotalScaled,
    }.entries) {
      await ScaledMoneyStore.writeScaledOnly(
        txn,
        table: 'purchase_invoice_draft_items',
        primaryKey: key,
        column: entry.key,
        valueScaled: entry.value,
        currencyCode: currency,
      );
    }
  }

  Future<void> ensureSchema() async {
    await _db.execute('''
      CREATE TABLE IF NOT EXISTS purchase_invoice_draft_items (
        id TEXT PRIMARY KEY,
        invoice_id TEXT NOT NULL REFERENCES purchase_invoices(id)
          ON DELETE CASCADE,
        product_id TEXT NOT NULL REFERENCES products(id),
        unit_id TEXT REFERENCES product_units_barcodes(id),
        unit_name TEXT NOT NULL CHECK (length(trim(unit_name)) > 0),
        quantity_scaled INTEGER NOT NULL CHECK (quantity_scaled > 0),
        bonus_quantity_scaled INTEGER NOT NULL DEFAULT 0
          CHECK (bonus_quantity_scaled >= 0),
        conversion_factor_scaled INTEGER NOT NULL
          CHECK (conversion_factor_scaled > 0),
        unit_cost_scaled INTEGER NOT NULL CHECK (unit_cost_scaled >= 0),
        discount_amount_scaled INTEGER NOT NULL DEFAULT 0
          CHECK (discount_amount_scaled >= 0),
        line_total_scaled INTEGER NOT NULL CHECK (line_total_scaled >= 0),
        batch_no TEXT,
        expiry_date TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await _db.execute(
      'CREATE INDEX IF NOT EXISTS idx_purchase_draft_items_invoice '
      'ON purchase_invoice_draft_items(invoice_id)',
    );
    await _db.execute(
      'CREATE INDEX IF NOT EXISTS idx_purchase_draft_items_product '
      'ON purchase_invoice_draft_items(product_id)',
    );
  }

  Future<PurchaseInvoiceDraftItem> add({
    required String branchId,
    required String invoiceId,
    required String productId,
    required String unitName,
    required int quantityScaled,
    required int conversionFactorScaled,
    required int unitCostScaled,
    int bonusQuantityScaled = 0,
    int discountAmountScaled = 0,
    String? unitId,
    String? batchNo,
    String? expiryDate,
  }) async {
    final branch = _branch(branchId);
    await ensureSchema();
    _validateValues(
      unitName: unitName,
      quantityScaled: quantityScaled,
      bonusQuantityScaled: bonusQuantityScaled,
      conversionFactorScaled: conversionFactorScaled,
      unitCostScaled: unitCostScaled,
      discountAmountScaled: discountAmountScaled,
      expiryDate: expiryDate,
    );
    final id = _uuid.v4();
    return _runner.run(
        session: _session,
        action: 'PURCHASE_DRAFT_ITEM_CREATED',
        entityType: 'purchase_invoice_draft_items',
        entityId: id,
        newData: {'invoice_id': invoiceId, 'product_id': productId},
        operation: (txn) async {
          await _validateDraft(txn, branch, invoiceId);
          await _validateProduct(txn, branch, productId);
          if (unitId != null) {
            await _validateUnit(
              txn,
              productId,
              unitId,
              unitName,
              conversionFactorScaled,
            );
          } else {
            await _validateBaseUnit(
              txn,
              productId,
              unitName,
              conversionFactorScaled,
            );
          }
          final gross = _multiplyScaled(quantityScaled, unitCostScaled);
          if (discountAmountScaled > gross) {
            throw ArgumentError.value(
              discountAmountScaled,
              'discountAmountScaled',
              'خصم السطر يتجاوز إجمالي السطر',
            );
          }
          final now = DateTime.now().toUtc().toIso8601String();
          await txn.insert('purchase_invoice_draft_items', {
            'id': id,
            'invoice_id': invoiceId,
            'product_id': productId,
            'unit_id': unitId,
            'unit_name': unitName.trim(),
            'quantity_scaled': quantityScaled,
            'bonus_quantity_scaled': bonusQuantityScaled,
            'conversion_factor_scaled': conversionFactorScaled,
            'unit_cost_scaled': 0,
            'discount_amount_scaled': 0,
            'line_total_scaled': 0,
            'batch_no': _clean(batchNo),
            'expiry_date': _clean(expiryDate),
            'created_at': now,
            'updated_at': now,
          });
          await _writeMoney(
            txn,
            id: id,
            invoiceId: invoiceId,
            unitCostScaled: unitCostScaled,
            discountAmountScaled: discountAmountScaled,
            lineTotalScaled: gross - discountAmountScaled,
          );
          final row = await txn.query(
            'purchase_invoice_draft_items',
            where: 'id = ?',
            whereArgs: [id],
            limit: 1,
          );
          return _hydrate(txn, row.single);
        });
  }

  Future<PurchaseInvoiceDraftItem> update({
    required String branchId,
    required String invoiceId,
    required String itemId,
    required String productId,
    required String unitName,
    required int quantityScaled,
    required int conversionFactorScaled,
    required int unitCostScaled,
    int bonusQuantityScaled = 0,
    int discountAmountScaled = 0,
    String? unitId,
    String? batchNo,
    String? expiryDate,
  }) async {
    final branch = _branch(branchId);
    await ensureSchema();
    _validateValues(
      unitName: unitName,
      quantityScaled: quantityScaled,
      bonusQuantityScaled: bonusQuantityScaled,
      conversionFactorScaled: conversionFactorScaled,
      unitCostScaled: unitCostScaled,
      discountAmountScaled: discountAmountScaled,
      expiryDate: expiryDate,
    );
    return _runner.run(
        session: _session,
        action: 'PURCHASE_DRAFT_ITEM_UPDATED',
        entityType: 'purchase_invoice_draft_items',
        entityId: itemId,
        newData: {'invoice_id': invoiceId, 'product_id': productId},
        operation: (txn) async {
          await _validateDraft(txn, branch, invoiceId);
          await _validateProduct(txn, branch, productId);
          if (unitId != null) {
            await _validateUnit(
              txn,
              productId,
              unitId,
              unitName,
              conversionFactorScaled,
            );
          } else {
            await _validateBaseUnit(
              txn,
              productId,
              unitName,
              conversionFactorScaled,
            );
          }
          final gross = _multiplyScaled(quantityScaled, unitCostScaled);
          if (discountAmountScaled > gross) {
            throw ArgumentError.value(
              discountAmountScaled,
              'discountAmountScaled',
              'خصم السطر يتجاوز إجمالي السطر',
            );
          }
          final now = DateTime.now().toUtc().toIso8601String();
          final changed = await txn.update(
            'purchase_invoice_draft_items',
            {
              'product_id': productId,
              'unit_id': unitId,
              'unit_name': unitName.trim(),
              'quantity_scaled': quantityScaled,
              'bonus_quantity_scaled': bonusQuantityScaled,
              'conversion_factor_scaled': conversionFactorScaled,
              'unit_cost_scaled': 0,
              'discount_amount_scaled': 0,
              'line_total_scaled': 0,
              'batch_no': _clean(batchNo),
              'expiry_date': _clean(expiryDate),
              'updated_at': now,
            },
            where: 'id = ? AND invoice_id = ?',
            whereArgs: [itemId, invoiceId],
          );
          if (changed != 1) {
            throw StateError('صنف المسودة غير موجود');
          }
          await _writeMoney(
            txn,
            id: itemId,
            invoiceId: invoiceId,
            unitCostScaled: unitCostScaled,
            discountAmountScaled: discountAmountScaled,
            lineTotalScaled: gross - discountAmountScaled,
          );
          final rows = await txn.query(
            'purchase_invoice_draft_items',
            where: 'id = ? AND invoice_id = ?',
            whereArgs: [itemId, invoiceId],
            limit: 1,
          );
          return _hydrate(txn, rows.single);
        });
  }

  Future<bool> remove({
    required String branchId,
    required String invoiceId,
    required String itemId,
  }) async {
    final branch = _branch(branchId);
    await ensureSchema();
    return _runner.run(
        session: _session,
        action: 'PURCHASE_DRAFT_ITEM_DELETED',
        entityType: 'purchase_invoice_draft_items',
        entityId: itemId,
        operation: (txn) async {
          await _validateDraft(txn, branch, invoiceId);
          final changed = await txn.delete(
            'purchase_invoice_draft_items',
            where: 'id = ? AND invoice_id = ?',
            whereArgs: [itemId, invoiceId],
          );
          if (changed == 1) {
            await ScaledMoneyStore.deleteRecord(
              txn,
              table: 'purchase_invoice_draft_items',
              primaryKey: {'id': itemId},
            );
          }
          return changed == 1;
        });
  }

  Future<List<PurchaseInvoiceDraftItem>> list({
    required String branchId,
    required String invoiceId,
  }) async {
    await _validateRead(branchId);
    final branch = _branch(branchId);
    await ensureSchema();
    await _validateDraft(_db, branch, invoiceId);
    final rows = await _db.query(
      'purchase_invoice_draft_items',
      where: 'invoice_id = ?',
      whereArgs: [invoiceId],
      orderBy: 'created_at, id',
    );
    final hydrated = <PurchaseInvoiceDraftItem>[];
    for (final row in rows) {
      hydrated.add(await _hydrate(_db, row));
    }
    return hydrated;
  }

  Future<int> totalScaled({
    required String branchId,
    required String invoiceId,
  }) async {
    await _validateRead(branchId);
    final branch = _branch(branchId);
    await ensureSchema();
    await _validateDraft(_db, branch, invoiceId);
    final rows = await _db.query(
      'purchase_invoice_draft_items',
      columns: ['id'],
      where: 'invoice_id = ?',
      whereArgs: [invoiceId],
    );
    var total = BigInt.zero;
    for (final row in rows) {
      total += BigInt.from(
        await ScaledMoneyStore.readScaledOnly(
              _db,
              table: 'purchase_invoice_draft_items',
              primaryKey: {'id': row['id']},
              column: 'line_total_scaled',
            ) ??
            0,
      );
      if (total > BigInt.from(0x7fffffffffffffff)) {
        throw ArgumentError('إجمالي المسودة يتجاوز سعة SQLite INTEGER');
      }
    }
    return total.toInt();
  }

  Future<void> _validateDraft(
    DatabaseExecutor db,
    String branchId,
    String invoiceId,
  ) async {
    final rows = await db.query(
      'purchase_invoices',
      columns: ['id'],
      where: "id = ? AND branch_id = ? AND status = 'DRAFT' "
          'AND deleted_at IS NULL',
      whereArgs: [invoiceId, branchId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw ArgumentError.value(
        invoiceId,
        'invoiceId',
        'المسودة غير موجودة أو لا تتبع الفرع أو لم تعد مسودة',
      );
    }
  }

  Future<void> _validateProduct(
    DatabaseExecutor db,
    String branchId,
    String productId,
  ) async {
    final rows = await db.query(
      'products',
      columns: ['id'],
      where: "id = ? AND (branch_id = ? OR branch_id IS NULL) "
          'AND is_active = 1 AND deleted_at IS NULL',
      whereArgs: [productId, branchId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw ArgumentError.value(
        productId,
        'productId',
        'الصنف غير موجود أو غير نشط أو لا يتبع الفرع',
      );
    }
  }

  Future<void> _validateUnit(
    DatabaseExecutor db,
    String productId,
    String unitId,
    String unitName,
    int conversionFactorScaled,
  ) async {
    final rows = await db.query(
      'product_units_barcodes',
      columns: ['id', 'conversion_factor'],
      where: 'id = ? AND product_id = ? AND unit_name = ? '
          'AND deleted_at IS NULL',
      whereArgs: [unitId, productId, unitName.trim()],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw ArgumentError.value(
        unitId,
        'unitId',
        'الوحدة لا تتبع الصنف أو أن اسمها غير مطابق أو أنها محذوفة',
      );
    }
    final storedFactor = rows.single['conversion_factor'] as num;
    final expectedScaled =
        (storedFactor.toDouble() * purchaseDraftScale).round();
    if (conversionFactorScaled != expectedScaled) {
      throw ArgumentError.value(
        conversionFactorScaled,
        'conversionFactorScaled',
        'معامل التحويل لا يطابق وحدة الصنف',
      );
    }
  }

  Future<void> _validateBaseUnit(
    DatabaseExecutor db,
    String productId,
    String unitName,
    int conversionFactorScaled,
  ) async {
    final rows = await db.query(
      'products',
      columns: ['base_unit_name'],
      where: 'id = ?',
      whereArgs: [productId],
      limit: 1,
    );
    if (rows.isEmpty ||
        rows.single['base_unit_name'] != unitName.trim() ||
        conversionFactorScaled != purchaseDraftScale) {
      throw ArgumentError.value(
        unitName,
        'unitName',
        'الوحدة الأساسية لا تطابق وحدة الصنف',
      );
    }
  }

  void _validateValues({
    required String unitName,
    required int quantityScaled,
    required int bonusQuantityScaled,
    required int conversionFactorScaled,
    required int unitCostScaled,
    required int discountAmountScaled,
    required String? expiryDate,
  }) {
    if (unitName.trim().isEmpty ||
        quantityScaled <= 0 ||
        bonusQuantityScaled < 0 ||
        conversionFactorScaled <= 0 ||
        unitCostScaled < 0 ||
        discountAmountScaled < 0) {
      throw ArgumentError('بيانات كمية أو وحدة أو تكلفة المسودة غير صالحة');
    }
    if (expiryDate != null && expiryDate.trim().isNotEmpty) {
      final parsedExpiry = DateTime.tryParse(expiryDate);
      final validExpiry = expiryDate.length == 10 &&
          RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(expiryDate) &&
          parsedExpiry != null &&
          parsedExpiry.toIso8601String().substring(0, 10) == expiryDate;
      if (!validExpiry) {
        throw ArgumentError.value(
          expiryDate,
          'expiryDate',
          'تاريخ انتهاء غير صالح؛ استخدم YYYY-MM-DD',
        );
      }
    }
  }

  int _multiplyScaled(int quantityScaled, int unitCostScaled) {
    final result = (BigInt.from(quantityScaled) * BigInt.from(unitCostScaled) +
            BigInt.from(purchaseDraftScale ~/ 2)) ~/
        BigInt.from(purchaseDraftScale);
    if (result > BigInt.from(0x7fffffffffffffff)) {
      throw ArgumentError('قيمة السطر تتجاوز سعة SQLite INTEGER');
    }
    return result.toInt();
  }

  String? _clean(String? value) {
    final result = value?.trim();
    return result == null || result.isEmpty ? null : result;
  }
}
