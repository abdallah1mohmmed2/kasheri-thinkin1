import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// Inventory movement vocabulary already allowed by SQLite schema v8.
enum InventoryMovementType {
  purchase,
  sale,
  saleReturn,
  purchaseReturn,
  unpackOut,
  unpackIn,
  stocktakeAdjustment,
  writeOff,
  transferOut,
  transferIn,
  opening,
}

extension InventoryMovementTypeSql on InventoryMovementType {
  String get sql => switch (this) {
        InventoryMovementType.purchase => 'PURCHASE',
        InventoryMovementType.sale => 'SALE',
        InventoryMovementType.saleReturn => 'SALE_RETURN',
        InventoryMovementType.purchaseReturn => 'PURCHASE_RETURN',
        InventoryMovementType.unpackOut => 'UNPACK_OUT',
        InventoryMovementType.unpackIn => 'UNPACK_IN',
        InventoryMovementType.stocktakeAdjustment => 'STOCKTAKE_ADJ',
        InventoryMovementType.writeOff => 'WRITE_OFF',
        InventoryMovementType.transferOut => 'TRANSFER_OUT',
        InventoryMovementType.transferIn => 'TRANSFER_IN',
        InventoryMovementType.opening => 'OPENING',
      };

  bool get isInbound => switch (this) {
        InventoryMovementType.purchase ||
        InventoryMovementType.saleReturn ||
        InventoryMovementType.unpackIn ||
        InventoryMovementType.transferIn ||
        InventoryMovementType.opening =>
          true,
        _ => false,
      };
}

class WarehouseRecord {
  const WarehouseRecord({
    required this.id,
    required this.branchId,
    required this.code,
    required this.name,
    required this.isSalesFloor,
  });

  final String id;
  final String branchId;
  final String code;
  final String name;
  final bool isSalesFloor;

  factory WarehouseRecord.fromMap(Map<String, Object?> row) => WarehouseRecord(
        id: row['id']! as String,
        branchId: row['branch_id']! as String,
        code: row['code']! as String,
        name: row['name']! as String,
        isSalesFloor: (row['is_sales_floor']! as int) == 1,
      );
}

class StockBalance {
  const StockBalance({
    required this.productId,
    required this.warehouseId,
    required this.quantityBase,
  });

  final String productId;
  final String warehouseId;
  final double quantityBase;
}

class BatchAllocation {
  const BatchAllocation({
    required this.batchId,
    required this.quantityBase,
    this.batchNo,
    this.expiryDate,
  });

  final String batchId;
  final double quantityBase;
  final String? batchNo;
  final String? expiryDate;
}

/// Local SQLite inventory operations. The caller supplies the already-open
/// database owned by Agent 01; this class never opens a second database.
class InventoryRepository {
  InventoryRepository(this.database, {Uuid? uuid})
      : _uuid = uuid ?? const Uuid();

  final Database database;
  final Uuid _uuid;

  Future<List<WarehouseRecord>> listWarehouses(String branchId) async {
    print('[AGENT04-TRACE] listWarehouses query start');
    final rows = await database.query(
      'warehouses',
      where: 'branch_id = ? AND deleted_at IS NULL',
      whereArgs: [branchId],
      orderBy: 'name COLLATE NOCASE',
    );
    print('[AGENT04-TRACE] listWarehouses query complete rows=${rows.length}');
    return rows.map(WarehouseRecord.fromMap).toList(growable: false);
  }

  Future<String> createWarehouse({
    required String branchId,
    required String code,
    required String name,
    bool isSalesFloor = false,
  }) async {
    final normalizedCode = code.trim();
    final normalizedName = name.trim();
    if (normalizedCode.isEmpty || normalizedName.isEmpty) {
      throw ArgumentError('Warehouse code and name are required.');
    }
    final id = _uuid.v4();
    await database.insert('warehouses', {
      'id': id,
      'branch_id': branchId,
      'code': normalizedCode,
      'name': normalizedName,
      'is_sales_floor': isSalesFloor ? 1 : 0,
    });
    return id;
  }

  Future<void> updateWarehouse({
    required String warehouseId,
    required String code,
    required String name,
    required bool isSalesFloor,
  }) async {
    final normalizedCode = code.trim();
    final normalizedName = name.trim();
    if (normalizedCode.isEmpty || normalizedName.isEmpty) {
      throw ArgumentError('Warehouse code and name are required.');
    }
    final changed = await database.update(
      'warehouses',
      {
        'code': normalizedCode,
        'name': normalizedName,
        'is_sales_floor': isSalesFloor ? 1 : 0,
      },
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [warehouseId],
    );
    if (changed != 1) throw StateError('Warehouse not found or inactive.');
  }

  /// Soft-deletes an empty warehouse; history and foreign keys are preserved.
  Future<void> deactivateWarehouse(String warehouseId) async {
    await database.transaction((txn) async {
      final rows = await txn.rawQuery(
        'SELECT COALESCE(SUM(qty_base), 0) AS qty FROM stock_batches '
        'WHERE warehouse_id = ?',
        [warehouseId],
      );
      final qty = (rows.single['qty'] as num).toDouble();
      if (qty > 0) {
        throw StateError('Cannot deactivate a warehouse with stock.');
      }
      final changed = await txn.update(
        'warehouses',
        {'deleted_at': DateTime.now().toUtc().toIso8601String()},
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [warehouseId],
      );
      if (changed != 1) throw StateError('Warehouse not found or inactive.');
    });
  }

  Future<List<StockBalance>> getBalances({
    String? warehouseId,
    String? productId,
  }) async {
    final clauses = <String>[];
    final args = <Object?>[];
    if (warehouseId != null) {
      clauses.add('warehouse_id = ?');
      args.add(warehouseId);
    }
    if (productId != null) {
      clauses.add('product_id = ?');
      args.add(productId);
    }
    final where = clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';
    print('[AGENT04-TRACE] getBalances query start');
    final rows = await database.rawQuery('''
      SELECT product_id, warehouse_id, SUM(qty_base) AS quantity_base
      FROM stock_batches
      $where
      GROUP BY product_id, warehouse_id
      ORDER BY product_id, warehouse_id
    ''', args);
    print('[AGENT04-TRACE] getBalances query complete rows=${rows.length}');
    return rows
        .map((row) => StockBalance(
              productId: row['product_id']! as String,
              warehouseId: row['warehouse_id']! as String,
              quantityBase: (row['quantity_base'] as num).toDouble(),
            ))
        .toList(growable: false);
  }

  Future<List<BatchAllocation>> consumeFefo({
    required String productId,
    required String warehouseId,
    required double quantityBase,
    required InventoryMovementType movementType,
    String? documentType,
    String? documentId,
    String? createdBy,
    DateTime? asOf,
    bool allowExpired = false,
  }) {
    if (movementType.isInbound ||
        movementType == InventoryMovementType.stocktakeAdjustment) {
      throw ArgumentError('consumeFefo requires an outbound movement type.');
    }
    _requirePositiveQuantity(quantityBase);
    return database.transaction((txn) => _consumeFefo(
          txn,
          productId: productId,
          warehouseId: warehouseId,
          quantityBase: quantityBase,
          movementType: movementType,
          documentType: documentType,
          documentId: documentId,
          createdBy: createdBy,
          asOf: asOf ?? DateTime.now().toUtc(),
          allowExpired: allowExpired,
        ));
  }

  Future<List<BatchAllocation>> _consumeFefo(
    Transaction txn, {
    required String productId,
    required String warehouseId,
    required double quantityBase,
    required InventoryMovementType movementType,
    required DateTime asOf,
    String? documentType,
    String? documentId,
    String? createdBy,
    bool allowExpired = false,
  }) async {
    await _validateProductWarehouse(txn, productId, warehouseId);
    final rows = await txn.query(
      'stock_batches',
      where: allowExpired
          ? 'product_id = ? AND warehouse_id = ? AND qty_base > 0'
          : 'product_id = ? AND warehouse_id = ? AND qty_base > 0 '
              'AND (expiry_date IS NULL OR expiry_date >= ?)',
      whereArgs: allowExpired
          ? [productId, warehouseId]
          : [productId, warehouseId, _dateOnly(asOf)],
      orderBy: 'CASE WHEN expiry_date IS NULL THEN 1 ELSE 0 END, '
          'expiry_date, received_at, id',
    );
    var remaining = quantityBase;
    final allocations = <BatchAllocation>[];
    for (final batch in rows) {
      if (remaining <= 0) break;
      final available = (batch['qty_base'] as num).toDouble();
      final take = available < remaining ? available : remaining;
      await _postBatchMovement(
        txn,
        productId: productId,
        warehouseId: warehouseId,
        batchId: batch['id']! as String,
        quantityBase: take,
        signedQuantityOverride:
            movementType == InventoryMovementType.stocktakeAdjustment
                ? -take
                : null,
        movementType: movementType,
        documentType: documentType,
        documentId: documentId,
        createdBy: createdBy,
      );
      allocations.add(BatchAllocation(
        batchId: batch['id']! as String,
        quantityBase: take,
        batchNo: batch['batch_no'] as String?,
        expiryDate: batch['expiry_date'] as String?,
      ));
      remaining -= take;
    }
    if (remaining > 0.0000001) {
      throw StateError(
        'Insufficient available stock; negative stock is blocked.',
      );
    }
    return allocations;
  }

  /// Receives stock into a specific/new batch. No monetary cost is written:
  /// weighted-average cost is owned by Agent 06 and schema v8 stores REAL.
  Future<String> receiveStock({
    required String productId,
    required String warehouseId,
    required double quantityBase,
    String? batchId,
    String? batchNo,
    String? expiryDate,
    String? documentType,
    String? documentId,
    String? createdBy,
    InventoryMovementType movementType = InventoryMovementType.purchase,
  }) async {
    _requirePositiveQuantity(quantityBase);
    if (!movementType.isInbound ||
        movementType == InventoryMovementType.transferIn) {
      throw ArgumentError('receiveStock requires a receipt movement type.');
    }
    return database.transaction((txn) async {
      await _validateProductWarehouse(txn, productId, warehouseId);
      var targetBatchId = batchId;
      if (targetBatchId == null) {
        targetBatchId = _uuid.v4();
        await txn.insert('stock_batches', {
          'id': targetBatchId,
          'product_id': productId,
          'warehouse_id': warehouseId,
          'batch_no': batchNo,
          'expiry_date': expiryDate,
          'qty_base': 0,
          'unit_cost': 0,
        });
      } else {
        final matches = await txn.query(
          'stock_batches',
          columns: ['id'],
          where: 'id = ? AND product_id = ? AND warehouse_id = ?',
          whereArgs: [targetBatchId, productId, warehouseId],
          limit: 1,
        );
        if (matches.isEmpty) {
          throw StateError('Batch does not belong to product/warehouse.');
        }
      }
      await _postBatchMovement(
        txn,
        productId: productId,
        warehouseId: warehouseId,
        batchId: targetBatchId,
        quantityBase: quantityBase,
        movementType: movementType,
        documentType: documentType,
        documentId: documentId,
        createdBy: createdBy,
      );
      return targetBatchId;
    });
  }

  Future<void> _postBatchMovement(
    Transaction txn, {
    required String productId,
    required String warehouseId,
    required String batchId,
    required double quantityBase,
    required InventoryMovementType movementType,
    String? documentType,
    String? documentId,
    String? createdBy,
    double? signedQuantityOverride,
  }) async {
    final current = await txn.query(
      'stock_batches',
      columns: ['qty_base'],
      where: 'id = ? AND product_id = ? AND warehouse_id = ?',
      whereArgs: [batchId, productId, warehouseId],
      limit: 1,
    );
    if (current.isEmpty) throw StateError('Stock batch not found.');
    final oldQty = (current.single['qty_base'] as num).toDouble();
    final signedQty = signedQuantityOverride ??
        (movementType == InventoryMovementType.stocktakeAdjustment
            ? quantityBase
            : movementType.isInbound
                ? quantityBase
                : -quantityBase);
    final newQty = oldQty + signedQty;
    if (newQty < -0.0000001) {
      throw StateError(
        'Insufficient batch quantity; negative stock is blocked.',
      );
    }
    await txn.update(
      'stock_batches',
      {'qty_base': newQty < 0 ? 0 : newQty},
      where: 'id = ?',
      whereArgs: [batchId],
    );
    await txn.insert('stock_movements', {
      'id': _uuid.v4(),
      'product_id': productId,
      'warehouse_id': warehouseId,
      'batch_id': batchId,
      'movement_type': movementType.sql,
      'qty_base': signedQty,
      'doc_type': documentType,
      'doc_id': documentId,
      'created_by': createdBy,
    });
  }

  Future<String> createStocktake({
    required String branchId,
    required String warehouseId,
    required String stocktakeNo,
    required bool isBlind,
    String? createdBy,
    String? notes,
  }) async {
    final normalizedStocktakeNo = stocktakeNo.trim();
    if (normalizedStocktakeNo.isEmpty) {
      throw ArgumentError('Stocktake number is required.');
    }
    final id = _uuid.v4();
    await database.transaction((txn) async {
      final warehouses = await txn.query(
        'warehouses',
        columns: ['branch_id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [warehouseId],
        limit: 1,
      );
      if (warehouses.isEmpty || warehouses.single['branch_id'] != branchId) {
        throw StateError(
          'Stocktake warehouse must belong to the selected branch.',
        );
      }
      await txn.insert('stocktakes', {
        'id': id,
        'branch_id': branchId,
        'warehouse_id': warehouseId,
        'stocktake_no': normalizedStocktakeNo,
        'status': 'COUNTING',
        'is_blind': isBlind ? 1 : 0,
        'started_by': createdBy,
        'notes': notes,
      });
    });
    return id;
  }

  Future<void> recordStocktakeCount({
    required String stocktakeId,
    required String productId,
    required double countedBaseQty,
    String? countedBy,
  }) async {
    if (!countedBaseQty.isFinite || countedBaseQty < 0) {
      throw ArgumentError.value(countedBaseQty, 'countedBaseQty');
    }
    await database.transaction((txn) async {
      final headers = await txn.query(
        'stocktakes',
        columns: ['status', 'warehouse_id', 'branch_id'],
        where: 'id = ?',
        whereArgs: [stocktakeId],
        limit: 1,
      );
      if (headers.isEmpty || headers.single['status'] != 'COUNTING') {
        throw StateError('Stocktake is not open for counting.');
      }
      final warehouseId = headers.single['warehouse_id'] as String?;
      if (warehouseId == null) {
        throw StateError('A warehouse is required to record stocktake counts.');
      }
      await _validateProductWarehouse(txn, productId, warehouseId);
      await txn.insert(
        'stocktake_items',
        {
          'id': _uuid.v4(),
          'stocktake_id': stocktakeId,
          'product_id': productId,
          'counted_base_qty': countedBaseQty,
          'counted_by': countedBy,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<void> submitStocktakeForReview(String stocktakeId) async {
    final changed = await database.update(
      'stocktakes',
      {'status': 'REVIEW'},
      where: "id = ? AND status = 'COUNTING'",
      whereArgs: [stocktakeId],
    );
    if (changed != 1) throw StateError('Stocktake cannot be submitted.');
  }

  Future<void> approveStocktake({
    required String stocktakeId,
    required String approvedBy,
  }) async {
    await database.transaction((txn) async {
      final headers = await txn.query(
        'stocktakes',
        where: "id = ? AND status = 'REVIEW'",
        whereArgs: [stocktakeId],
        limit: 1,
      );
      if (headers.isEmpty) {
        throw StateError('Stocktake is not awaiting approval.');
      }
      final header = headers.single;
      final warehouseId = header['warehouse_id'] as String?;
      if (warehouseId == null) {
        throw StateError('A warehouse is required to approve a stocktake.');
      }
      final items = await txn.query(
        'stocktake_items',
        where: 'stocktake_id = ?',
        whereArgs: [stocktakeId],
      );
      if (items.isEmpty) {
        throw StateError('A stocktake must contain at least one counted item.');
      }
      for (final item in items) {
        final productId = item['product_id']! as String;
        await _validateProductWarehouse(txn, productId, warehouseId);
        final counted = (item['counted_base_qty'] as num).toDouble();
        final balanceRows = await txn.rawQuery(
          'SELECT COALESCE(SUM(qty_base), 0) AS qty FROM stock_batches '
          'WHERE product_id = ? AND warehouse_id = ?',
          [productId, warehouseId],
        );
        final systemQty = (balanceRows.single['qty'] as num).toDouble();
        final difference = counted - systemQty;
        await txn.update(
          'stocktake_items',
          {
            'system_base_qty': systemQty,
            'difference_qty': difference,
          },
          where: 'id = ?',
          whereArgs: [item['id']],
        );
        if (difference > 0.0000001) {
          final batchId = _uuid.v4();
          await txn.insert('stock_batches', {
            'id': batchId,
            'product_id': productId,
            'warehouse_id': warehouseId,
            'batch_no': 'STOCKTAKE-${header['stocktake_no']}',
            'qty_base': 0,
            'unit_cost': 0,
          });
          await _postBatchMovement(
            txn,
            productId: productId,
            warehouseId: warehouseId,
            batchId: batchId,
            quantityBase: difference,
            movementType: InventoryMovementType.stocktakeAdjustment,
            documentType: 'STOCKTAKE',
            documentId: stocktakeId,
            createdBy: approvedBy,
          );
        } else if (difference < -0.0000001) {
          await _consumeFefo(
            txn,
            productId: productId,
            warehouseId: warehouseId,
            quantityBase: -difference,
            movementType: InventoryMovementType.stocktakeAdjustment,
            asOf: DateTime.now().toUtc(),
            documentType: 'STOCKTAKE',
            documentId: stocktakeId,
            createdBy: approvedBy,
            allowExpired: true,
          );
        }
      }
      final changed = await txn.update(
        'stocktakes',
        {
          'status': 'APPROVED',
          'approved_by': approvedBy,
          'approved_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: "id = ? AND status = 'REVIEW'",
        whereArgs: [stocktakeId],
      );
      if (changed != 1) {
        throw StateError('Stocktake approval was already applied.');
      }
    });
  }

  Future<String> transferStock({
    required String productId,
    required String sourceWarehouseId,
    required String destinationWarehouseId,
    required double quantityBase,
    String? transferNo,
    String? createdBy,
    DateTime? asOf,
  }) async {
    _requirePositiveQuantity(quantityBase);
    if (sourceWarehouseId == destinationWarehouseId) {
      throw ArgumentError('Source and destination warehouses must differ.');
    }
    final transferId = _uuid.v4();
    await database.transaction((txn) async {
      await _validateProductWarehouse(txn, productId, sourceWarehouseId);
      await _validateProductWarehouse(txn, productId, destinationWarehouseId);
      final source = await txn.query(
        'warehouses',
        columns: ['branch_id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [sourceWarehouseId],
        limit: 1,
      );
      final destination = await txn.query(
        'warehouses',
        columns: ['branch_id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [destinationWarehouseId],
        limit: 1,
      );
      if (source.single['branch_id'] != destination.single['branch_id']) {
        throw StateError(
          'Internal transfer must remain within one branch/device database.',
        );
      }
      final allocations = await _consumeFefo(
        txn,
        productId: productId,
        warehouseId: sourceWarehouseId,
        quantityBase: quantityBase,
        movementType: InventoryMovementType.transferOut,
        asOf: asOf ?? DateTime.now().toUtc(),
        documentType: 'WAREHOUSE_TRANSFER',
        documentId: transferId,
        createdBy: createdBy,
        allowExpired: true,
      );
      for (final allocation in allocations) {
        final batch = await txn.query(
          'stock_batches',
          where: 'id = ?',
          whereArgs: [allocation.batchId],
          limit: 1,
        );
        final sourceBatch = batch.single;
        final destinationBatchId = _uuid.v4();
        await txn.insert('stock_batches', {
          'id': destinationBatchId,
          'product_id': productId,
          'warehouse_id': destinationWarehouseId,
          'batch_no': sourceBatch['batch_no'],
          'expiry_date': sourceBatch['expiry_date'],
          'qty_base': 0,
          'unit_cost': sourceBatch['unit_cost'],
        });
        await _postBatchMovement(
          txn,
          productId: productId,
          warehouseId: destinationWarehouseId,
          batchId: destinationBatchId,
          quantityBase: allocation.quantityBase,
          movementType: InventoryMovementType.transferIn,
          documentType: 'WAREHOUSE_TRANSFER',
          documentId: transferId,
          createdBy: createdBy,
        );
      }
    });
    return transferId;
  }

  /// Returns only product/warehouse pairs whose batch balance differs from
  /// the signed movement ledger. Movement quantities follow the repository's
  /// inbound-positive/outbound-negative convention.
  Future<List<Map<String, Object?>>> getStockReconciliation({
    String? warehouseId,
    String? productId,
    double tolerance = 0.0000001,
  }) async {
    if (!tolerance.isFinite || tolerance < 0) {
      throw ArgumentError.value(tolerance, 'tolerance');
    }
    final batchClauses = <String>[];
    final movementClauses = <String>[];
    final args = <Object?>[];
    if (warehouseId != null) {
      batchClauses.add('warehouse_id = ?');
      movementClauses.add('warehouse_id = ?');
      args.add(warehouseId);
    }
    if (productId != null) {
      batchClauses.add('product_id = ?');
      movementClauses.add('product_id = ?');
      args.add(productId);
    }
    final batchWhere =
        batchClauses.isEmpty ? '' : 'WHERE ${batchClauses.join(' AND ')}';
    final movementWhere =
        movementClauses.isEmpty ? '' : 'WHERE ${movementClauses.join(' AND ')}';
    return database.rawQuery('''
      SELECT product_id, warehouse_id,
             SUM(batch_quantity) AS batch_quantity,
             SUM(movement_quantity) AS movement_quantity,
             SUM(batch_quantity) - SUM(movement_quantity) AS variance
      FROM (
        SELECT product_id, warehouse_id, SUM(qty_base) AS batch_quantity,
               0 AS movement_quantity
        FROM stock_batches
        $batchWhere
        GROUP BY product_id, warehouse_id
        UNION ALL
        SELECT product_id, warehouse_id, 0 AS batch_quantity,
               SUM(qty_base) AS movement_quantity
        FROM stock_movements
        $movementWhere
        GROUP BY product_id, warehouse_id
      )
      GROUP BY product_id, warehouse_id
      HAVING ABS(SUM(batch_quantity) - SUM(movement_quantity)) > ?
      ORDER BY product_id, warehouse_id
    ''', [...args, ...args, tolerance]);
  }

  Future<List<Map<String, Object?>>> getMovementHistory({
    String? productId,
    String? warehouseId,
    int limit = 100,
  }) async {
    if (limit < 1 || limit > 1000) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 1000.');
    }
    final clauses = <String>[];
    final args = <Object?>[];
    if (productId != null) {
      clauses.add('sm.product_id = ?');
      args.add(productId);
    }
    if (warehouseId != null) {
      clauses.add('sm.warehouse_id = ?');
      args.add(warehouseId);
    }
    final where = clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';
    print('[AGENT04-TRACE] getMovementHistory query start');
    final rows = await database.rawQuery('''
      SELECT sm.*, p.name AS product_name, w.name AS warehouse_name,
             sb.batch_no, sb.expiry_date
      FROM stock_movements sm
      JOIN products p ON p.id = sm.product_id
      LEFT JOIN warehouses w ON w.id = sm.warehouse_id
      LEFT JOIN stock_batches sb ON sb.id = sm.batch_id
      $where
      ORDER BY sm.created_at DESC, sm.id DESC
      LIMIT ?
    ''', [...args, limit]);
    print(
        '[AGENT04-TRACE] getMovementHistory query complete rows=${rows.length}');
    return rows;
  }

  Future<List<Map<String, Object?>>> getExpiringBatches({
    required String warehouseId,
    required DateTime throughDate,
    DateTime? fromDate,
  }) {
    final from = _dateOnly(fromDate ?? DateTime.now().toUtc());
    final through = _dateOnly(throughDate);
    if (through.compareTo(from) < 0) {
      throw ArgumentError('throughDate must not precede fromDate.');
    }
    return database.rawQuery('''
      SELECT sb.*, p.name AS product_name
      FROM stock_batches sb
      JOIN products p ON p.id = sb.product_id
      WHERE sb.warehouse_id = ?
        AND sb.qty_base > 0
        AND sb.expiry_date IS NOT NULL
        AND sb.expiry_date BETWEEN ? AND ?
      ORDER BY sb.expiry_date, p.name COLLATE NOCASE, sb.id
    ''', [warehouseId, from, through]);
  }

  /// Lists active storage locations in one active warehouse.
  Future<List<Map<String, Object?>>> listStorageLocations({
    required String warehouseId,
  }) {
    return database.query(
      'storage_locations',
      where: 'warehouse_id = ? AND deleted_at IS NULL',
      whereArgs: [warehouseId],
      orderBy:
          'aisle COLLATE NOCASE, shelf COLLATE NOCASE, label COLLATE NOCASE',
    );
  }

  /// Creates a location only under an active warehouse.
  Future<String> createStorageLocation({
    required String warehouseId,
    required String label,
    String? aisle,
    String? shelf,
  }) async {
    final normalizedLabel = label.trim();
    if (normalizedLabel.isEmpty) {
      throw ArgumentError('Storage location label is required.');
    }
    final id = _uuid.v4();
    await database.transaction((txn) async {
      final warehouses = await txn.query(
        'warehouses',
        columns: ['id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [warehouseId],
        limit: 1,
      );
      if (warehouses.isEmpty) {
        throw StateError('Active warehouse not found.');
      }
      await txn.insert('storage_locations', {
        'id': id,
        'warehouse_id': warehouseId,
        'aisle': _normalizeOptionalText(aisle),
        'shelf': _normalizeOptionalText(shelf),
        'label': normalizedLabel,
      });
    });
    return id;
  }

  /// Assigns a product to a location after checking branch/warehouse scope.
  Future<void> assignProductToLocation({
    required String productId,
    required String locationId,
  }) async {
    await database.transaction((txn) async {
      final rows = await txn.rawQuery('''
        SELECT sl.warehouse_id, w.branch_id, p.branch_id AS product_branch_id
        FROM storage_locations sl
        JOIN warehouses w ON w.id = sl.warehouse_id
        JOIN products p ON p.id = ?
        WHERE sl.id = ? AND sl.deleted_at IS NULL
          AND w.deleted_at IS NULL
          AND (p.branch_id IS NULL OR p.branch_id = w.branch_id)
        LIMIT 1
      ''', [productId, locationId]);
      if (rows.isEmpty) {
        throw StateError('Product or active storage location is invalid.');
      }
      await txn.insert(
        'product_locations',
        {'product_id': productId, 'location_id': locationId},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    });
  }

  Future<void> removeProductFromLocation({
    required String productId,
    required String locationId,
  }) async {
    await database.delete(
      'product_locations',
      where: 'product_id = ? AND location_id = ?',
      whereArgs: [productId, locationId],
    );
  }

  /// Soft-deactivates an empty location; batches/history remain intact.
  Future<void> deactivateStorageLocation(String locationId) async {
    await database.transaction((txn) async {
      final locations = await txn.query(
        'storage_locations',
        columns: ['id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [locationId],
        limit: 1,
      );
      if (locations.isEmpty) {
        throw StateError('Storage location not found or inactive.');
      }
      final batches = await txn.rawQuery(
        'SELECT COUNT(*) AS count FROM stock_batches '
        'WHERE location_id = ? AND qty_base > 0',
        [locationId],
      );
      if ((batches.single['count'] as num).toInt() > 0) {
        throw StateError('Cannot deactivate a location containing stock.');
      }
      final changed = await txn.update(
        'storage_locations',
        {'deleted_at': DateTime.now().toUtc().toIso8601String()},
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [locationId],
      );
      if (changed != 1) {
        throw StateError('Storage location could not be deactivated.');
      }
    });
  }

  /// Receives purchase stock inside a caller-owned transaction.
  ///
  /// Agent 05 must call this with the same transaction used for its purchase
  /// invoice rows. This method never starts a nested transaction and never
  /// performs financial/cost calculations.
  Future<String> receivePurchaseStockInTransaction(
    Transaction txn, {
    required String productId,
    required String warehouseId,
    required double quantityBase,
    required String documentId,
    required String documentType,
    String? batchNo,
    String? expiryDate,
    String? createdBy,
  }) async {
    _requirePositiveQuantity(quantityBase);
    if (documentId.trim().isEmpty || documentType.trim().isEmpty) {
      throw ArgumentError('Purchase document identity is required.');
    }
    await _validateProductWarehouse(txn, productId, warehouseId);
    final batchId = _uuid.v4();
    await txn.insert('stock_batches', {
      'id': batchId,
      'product_id': productId,
      'warehouse_id': warehouseId,
      'batch_no': batchNo,
      'expiry_date': expiryDate,
      'qty_base': 0,
      'unit_cost': 0,
    });
    await _postBatchMovement(
      txn,
      productId: productId,
      warehouseId: warehouseId,
      batchId: batchId,
      quantityBase: quantityBase,
      movementType: InventoryMovementType.purchase,
      documentType: documentType,
      documentId: documentId,
      createdBy: createdBy,
    );
    return batchId;
  }

  /// Deducts stock for a sale inside the caller's invoice transaction.
  ///
  /// Agent 03 can include invoice, line, and this stock deduction in one
  /// SQLite transaction. Payment/journal/cost work remains outside this port.
  Future<List<BatchAllocation>> deductSaleStockInTransaction(
    Transaction txn, {
    required String productId,
    required String warehouseId,
    required double quantityBase,
    required String documentId,
    String? createdBy,
    DateTime? asOf,
  }) {
    _requirePositiveQuantity(quantityBase);
    if (documentId.trim().isEmpty) {
      throw ArgumentError('Sale document identity is required.');
    }
    return _consumeFefo(
      txn,
      productId: productId,
      warehouseId: warehouseId,
      quantityBase: quantityBase,
      movementType: InventoryMovementType.sale,
      documentType: 'SALES_INVOICE',
      documentId: documentId,
      createdBy: createdBy,
      asOf: asOf ?? DateTime.now().toUtc(),
      allowExpired: false,
    );
  }

  static String? _normalizeOptionalText(String? value) {
    final normalized = value?.trim();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }

  Future<void> _validateProductWarehouse(
    Transaction txn,
    String productId,
    String warehouseId,
  ) async {
    final rows = await txn.rawQuery('''
      SELECT p.id
      FROM products p
      JOIN warehouses w ON w.id = ?
      WHERE p.id = ? AND w.deleted_at IS NULL
        AND (p.branch_id IS NULL OR p.branch_id = w.branch_id)
      LIMIT 1
    ''', [warehouseId, productId]);
    if (rows.isEmpty) {
      throw StateError('Product or active warehouse is invalid.');
    }
  }

  static void _requirePositiveQuantity(double quantity) {
    if (!quantity.isFinite || quantity <= 0) {
      throw ArgumentError.value(
        quantity,
        'quantityBase',
        'Must be finite and positive.',
      );
    }
  }

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
