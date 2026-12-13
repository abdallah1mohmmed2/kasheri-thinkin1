import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/features/inventory/data/inventory_repository.dart';

import 'full_schema_test_support.dart';

void main() {
  late dynamic database;
  late InventoryRepository inventory;
  late String branchId;

  setUp(() async {
    database = await openFullSchemaInventoryDatabase();
    branchId = (await database.query(
      'branches',
      columns: ['id'],
      limit: 1,
    )).single['id'] as String;
    inventory = InventoryRepository(database);
  });

  tearDown(() async => database.close());

  test('canonical schema v8 supports real inventory lifecycle', () async {
    final warehouseId = await inventory.createWarehouse(
      branchId: branchId,
      code: 'FULL-01',
      name: 'المستودع الرئيسي',
    );

    await inventory.receiveStock(
      productId: 'inventory-product-1',
      warehouseId: warehouseId,
      quantityBase: 6,
      batchNo: 'FULL-BATCH-01',
      expiryDate: '2027-12-31',
    );
    final allocation = await inventory.consumeFefo(
      productId: 'inventory-product-1',
      warehouseId: warehouseId,
      quantityBase: 2,
      movementType: InventoryMovementType.sale,
      documentType: 'SCHEMA_TEST',
      documentId: 'schema-sale-1',
    );
    expect(allocation, hasLength(1));
    expect(allocation.single.batchNo, 'FULL-BATCH-01');

    final stocktakeId = await inventory.createStocktake(
      branchId: branchId,
      warehouseId: warehouseId,
      stocktakeNo: 'FULL-ST-01',
      isBlind: true,
    );
    await inventory.recordStocktakeCount(
      stocktakeId: stocktakeId,
      productId: 'inventory-product-1',
      countedBaseQty: 3,
    );
    await inventory.submitStocktakeForReview(stocktakeId);
    await inventory.approveStocktake(
      stocktakeId: stocktakeId,
      approvedBy: 'schema-test-user',
    );

    final balances = await inventory.getBalances(
      warehouseId: warehouseId,
      productId: 'inventory-product-1',
    );
    expect(balances.single.quantityBase, 3);
    final movements = await inventory.getMovementHistory(
      productId: 'inventory-product-1',
      warehouseId: warehouseId,
    );
    expect(movements, hasLength(3));
    expect(
      await inventory.getStockReconciliation(
        warehouseId: warehouseId,
        productId: 'inventory-product-1',
      ),
      isEmpty,
    );
    expect(
      (await database.rawQuery('PRAGMA foreign_key_check')),
      isEmpty,
    );
  });

  test('canonical schema rejects cross-branch stock batch writes', () async {
    await database.insert('branches', {
      'id': 'inventory-other-branch',
      'code': 'INV-OTHER',
      'name': 'فرع آخر',
    });
    await database.insert('warehouses', {
      'id': 'inventory-other-warehouse',
      'branch_id': 'inventory-other-branch',
      'code': 'INV-OTHER-WH',
      'name': 'مستودع الفرع الآخر',
    });

    await expectLater(
      inventory.receiveStock(
        productId: 'inventory-product-1',
        warehouseId: 'inventory-other-warehouse',
        quantityBase: 1,
      ),
      throwsA(isA<StateError>()),
    );
    expect(await database.query('stock_batches'), isEmpty);
    expect(await database.query('stock_movements'), isEmpty);
  });

  test('canonical schema enforces foreign keys and stock constraints', () async {
    final warehouseId = await inventory.createWarehouse(
      branchId: branchId,
      code: 'FULL-02',
      name: 'مخزن الاختبار',
    );

    await expectLater(
      database.insert('stock_batches', {
        'id': 'invalid-batch',
        'product_id': 'missing-product',
        'warehouse_id': warehouseId,
        'qty_base': 1,
      }),
      throwsA(anything),
    );
    await expectLater(
      database.insert('stock_batches', {
        'id': 'negative-batch',
        'product_id': 'inventory-product-1',
        'warehouse_id': warehouseId,
        'qty_base': -1,
      }),
      throwsA(anything),
    );
    expect(await database.query('stock_batches'), isEmpty);
  });
}
