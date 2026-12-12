import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/features/inventory/data/inventory_repository.dart';

void main() {
  late Database db;
  late InventoryRepository inventory;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await databaseFactory.openDatabase(inMemoryDatabasePath);
    await db.execute('PRAGMA foreign_keys = ON');
    await db.execute('CREATE TABLE branches (id TEXT PRIMARY KEY)');
    await db.execute('''
      CREATE TABLE products (
        id TEXT PRIMARY KEY,
        branch_id TEXT REFERENCES branches(id),
        code TEXT NOT NULL,
        name TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE warehouses (
        id TEXT PRIMARY KEY,
        branch_id TEXT NOT NULL REFERENCES branches(id),
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        is_sales_floor INTEGER NOT NULL DEFAULT 0,
        deleted_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE storage_locations (
        id TEXT PRIMARY KEY,
        warehouse_id TEXT NOT NULL REFERENCES warehouses(id),
        aisle TEXT,
        shelf TEXT,
        label TEXT NOT NULL,
        created_at TEXT NOT NULL DEFAULT '2026-01-01T00:00:00Z',
        updated_at TEXT NOT NULL DEFAULT '2026-01-01T00:00:00Z',
        deleted_at TEXT,
        UNIQUE (warehouse_id, aisle, shelf)
      )
    ''');
    await db.execute('''
      CREATE TABLE product_locations (
        product_id TEXT NOT NULL REFERENCES products(id) ON DELETE CASCADE,
        location_id TEXT NOT NULL REFERENCES storage_locations(id) ON DELETE CASCADE,
        PRIMARY KEY (product_id, location_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE stock_batches (
        id TEXT PRIMARY KEY,
        product_id TEXT NOT NULL REFERENCES products(id),
        warehouse_id TEXT NOT NULL REFERENCES warehouses(id),
        location_id TEXT REFERENCES storage_locations(id),
        batch_no TEXT,
        expiry_date TEXT,
        qty_base REAL NOT NULL DEFAULT 0 CHECK(qty_base >= 0),
        unit_cost REAL NOT NULL DEFAULT 0,
        received_at TEXT NOT NULL DEFAULT '2026-01-01T00:00:00Z'
      )
    ''');
    await db.execute('''
      CREATE TABLE stock_movements (
        id TEXT PRIMARY KEY,
        product_id TEXT NOT NULL REFERENCES products(id),
        warehouse_id TEXT REFERENCES warehouses(id),
        batch_id TEXT REFERENCES stock_batches(id),
        movement_type TEXT NOT NULL,
        qty_base REAL NOT NULL,
        unit_cost REAL,
        doc_type TEXT,
        doc_id TEXT,
        created_by TEXT,
        created_at TEXT NOT NULL DEFAULT '2026-01-01T00:00:00Z'
      )
    ''');
    await db.execute('''
      CREATE TABLE stocktakes (
        id TEXT PRIMARY KEY,
        branch_id TEXT NOT NULL REFERENCES branches(id),
        warehouse_id TEXT REFERENCES warehouses(id),
        stocktake_no TEXT NOT NULL UNIQUE,
        status TEXT NOT NULL DEFAULT 'COUNTING',
        is_blind INTEGER NOT NULL DEFAULT 1,
        started_by TEXT,
        approved_by TEXT,
        started_at TEXT NOT NULL DEFAULT '2026-01-01T00:00:00Z',
        approved_at TEXT,
        notes TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE stocktake_items (
        id TEXT PRIMARY KEY,
        stocktake_id TEXT NOT NULL REFERENCES stocktakes(id) ON DELETE CASCADE,
        product_id TEXT NOT NULL REFERENCES products(id),
        counted_base_qty REAL NOT NULL CHECK(counted_base_qty >= 0),
        system_base_qty REAL,
        difference_qty REAL,
        difference_value REAL,
        counted_by TEXT,
        UNIQUE(stocktake_id, product_id)
      )
    ''');
    await db.insert('branches', {'id': 'branch-1'});
    await db.insert('products', {
      'id': 'product-1',
      'branch_id': 'branch-1',
      'code': 'P-1',
      'name': 'Test Product',
    });
    await db.insert('warehouses', {
      'id': 'warehouse-a',
      'branch_id': 'branch-1',
      'code': 'A',
      'name': 'Main',
    });
    await db.insert('warehouses', {
      'id': 'warehouse-b',
      'branch_id': 'branch-1',
      'code': 'B',
      'name': 'Store',
    });
    inventory = InventoryRepository(db);
  });

  tearDown(() async => db.close());

  test(
    'receipts and FEFO consumption update batch balances and ledger',
    () async {
      await inventory.receiveStock(
        productId: 'product-1',
        warehouseId: 'warehouse-a',
        quantityBase: 4,
        batchNo: 'LATE',
        expiryDate: '2027-12-31',
      );
      await inventory.receiveStock(
        productId: 'product-1',
        warehouseId: 'warehouse-a',
        quantityBase: 3,
        batchNo: 'EARLY',
        expiryDate: '2027-01-31',
      );

      final allocations = await inventory.consumeFefo(
        productId: 'product-1',
        warehouseId: 'warehouse-a',
        quantityBase: 2,
        movementType: InventoryMovementType.sale,
      );

      expect(allocations, hasLength(1));
      expect(allocations.single.batchNo, 'EARLY');
      final balances = await inventory.getBalances(
        productId: 'product-1',
        warehouseId: 'warehouse-a',
      );
      expect(balances.single.quantityBase, 5);
      expect(await db.rawQuery('SELECT * FROM stock_movements'), hasLength(3));
    },
  );

  test(
    'insufficient stock rejects and rolls back all partial FEFO picks',
    () async {
      await inventory.receiveStock(
        productId: 'product-1',
        warehouseId: 'warehouse-a',
        quantityBase: 2,
        batchNo: 'ONE',
        expiryDate: '2027-01-31',
      );

      await expectLater(
        inventory.consumeFefo(
          productId: 'product-1',
          warehouseId: 'warehouse-a',
          quantityBase: 3,
          movementType: InventoryMovementType.sale,
        ),
        throwsStateError,
      );

      final balances = await inventory.getBalances(
        productId: 'product-1',
        warehouseId: 'warehouse-a',
      );
      expect(balances.single.quantityBase, 2);
      expect(await db.rawQuery('SELECT * FROM stock_movements'), hasLength(1));
    },
  );

  test('warehouse transfer posts paired movements atomically', () async {
    await inventory.receiveStock(
      productId: 'product-1',
      warehouseId: 'warehouse-a',
      quantityBase: 6,
      batchNo: 'B-1',
      expiryDate: '2027-06-30',
    );

    await inventory.transferStock(
      productId: 'product-1',
      sourceWarehouseId: 'warehouse-a',
      destinationWarehouseId: 'warehouse-b',
      quantityBase: 4,
    );

    final balances = await inventory.getBalances(productId: 'product-1');
    final byWarehouse = {
      for (final b in balances) b.warehouseId: b.quantityBase,
    };
    expect(byWarehouse['warehouse-a'], 2);
    expect(byWarehouse['warehouse-b'], 4);
    final transferRows = await db.query(
      'stock_movements',
      where: "doc_type = 'WAREHOUSE_TRANSFER'",
    );
    expect(transferRows, hasLength(2));
    expect(
      transferRows.map((r) => r['movement_type']).toSet(),
      {'TRANSFER_OUT', 'TRANSFER_IN'},
    );
  });

  test(
    'failed transfer-in rolls back transfer-out and destination batch',
    () async {
      await inventory.receiveStock(
        productId: 'product-1',
        warehouseId: 'warehouse-a',
        quantityBase: 5,
        batchNo: 'B-2',
        expiryDate: '2027-06-30',
      );
      await db.execute('''
        CREATE TRIGGER fail_transfer_in BEFORE INSERT ON stock_movements
        WHEN NEW.movement_type = 'TRANSFER_IN'
        BEGIN SELECT RAISE(ABORT, 'forced transfer failure'); END
      ''');

      await expectLater(
        inventory.transferStock(
          productId: 'product-1',
          sourceWarehouseId: 'warehouse-a',
          destinationWarehouseId: 'warehouse-b',
          quantityBase: 3,
        ),
        throwsA(isA<Exception>()),
      );

      final balances = await inventory.getBalances(productId: 'product-1');
      expect(balances.single.quantityBase, 5);
      expect(await db.query('stock_batches'), hasLength(1));
      expect(await db.query('stock_movements'), hasLength(1));
    },
  );

  test(
    'stocktake approval applies variance once and rejects duplicate approval',
    () async {
      await inventory.receiveStock(
        productId: 'product-1',
        warehouseId: 'warehouse-a',
        quantityBase: 5,
        batchNo: 'COUNT',
        expiryDate: '2027-06-30',
      );
      final id = await inventory.createStocktake(
        branchId: 'branch-1',
        warehouseId: 'warehouse-a',
        stocktakeNo: 'ST-001',
        isBlind: true,
      );
      await inventory.recordStocktakeCount(
        stocktakeId: id,
        productId: 'product-1',
        countedBaseQty: 3,
      );
      await inventory.submitStocktakeForReview(id);
      await inventory.approveStocktake(stocktakeId: id, approvedBy: 'user-1');

      final balance = await inventory.getBalances(
        productId: 'product-1',
        warehouseId: 'warehouse-a',
      );
      expect(balance.single.quantityBase, 3);
      final item = (await db.query('stocktake_items')).single;
      expect(item['system_base_qty'], 5);
      expect(item['difference_qty'], -2);
      await expectLater(
        inventory.approveStocktake(stocktakeId: id, approvedBy: 'user-1'),
        throwsStateError,
      );
      expect(await db.query('stock_movements'), hasLength(2));
    },
  );

  test(
    'stocktake rejects a warehouse belonging to another branch',
    () async {
      await db.insert('branches', {'id': 'branch-2'});
      await db.insert('warehouses', {
        'id': 'warehouse-other-branch',
        'branch_id': 'branch-2',
        'code': 'C',
        'name': 'Other Branch',
      });

      await expectLater(
        inventory.createStocktake(
          branchId: 'branch-1',
          warehouseId: 'warehouse-other-branch',
          stocktakeNo: 'ST-CROSS-BRANCH',
          isBlind: true,
        ),
        throwsStateError,
      );
      expect(await db.query('stocktakes'), isEmpty);
    },
  );

  test(
    'reconciliation reports batch and movement ledger mismatches',
    () async {
      await db.insert('stock_batches', {
        'id': 'reconciliation-batch',
        'product_id': 'product-1',
        'warehouse_id': 'warehouse-a',
        'qty_base': 4,
      });

      var discrepancies = await inventory.getStockReconciliation(
        warehouseId: 'warehouse-a',
        productId: 'product-1',
      );
      expect(discrepancies, hasLength(1));
      expect(discrepancies.single['batch_quantity'], 4);
      expect(discrepancies.single['movement_quantity'], 0);
      expect(discrepancies.single['variance'], 4);

      await db.insert('stock_movements', {
        'id': 'reconciliation-movement',
        'product_id': 'product-1',
        'warehouse_id': 'warehouse-a',
        'batch_id': 'reconciliation-batch',
        'movement_type': 'OPENING',
        'qty_base': 4,
      });
      expect(
        await inventory.getStockReconciliation(
          warehouseId: 'warehouse-a',
          productId: 'product-1',
        ),
        isEmpty,
      );
    });

  test('storage locations are scoped, assignable and safely deactivated',
      () async {
    final locationId = await inventory.createStorageLocation(
      warehouseId: 'warehouse-a',
      label: '  Shelf A1  ',
      aisle: ' A ',
      shelf: ' 1 ',
    );
    expect(await inventory.listStorageLocations(warehouseId: 'warehouse-a'),
        hasLength(1));
    expect(await inventory.listStorageLocations(warehouseId: 'warehouse-b'),
        isEmpty);

    await inventory.assignProductToLocation(
      productId: 'product-1',
      locationId: locationId,
    );
    expect(await db.query('product_locations'), hasLength(1));

    await inventory.removeProductFromLocation(
      productId: 'product-1',
      locationId: locationId,
    );
    expect(await db.query('product_locations'), isEmpty);

    await inventory.deactivateStorageLocation(locationId);
    expect(await inventory.listStorageLocations(warehouseId: 'warehouse-a'),
        isEmpty);
    await expectLater(
      inventory.assignProductToLocation(
        productId: 'product-1',
        locationId: locationId,
      ),
      throwsStateError,
    );
  });

  test('storage location cannot be deactivated while stock remains there',
      () async {
    final locationId = await inventory.createStorageLocation(
      warehouseId: 'warehouse-a',
      label: 'Shelf B2',
    );
    await db.insert('stock_batches', {
      'id': 'located-batch',
      'product_id': 'product-1',
      'warehouse_id': 'warehouse-a',
      'location_id': locationId,
      'qty_base': 2,
    });

    await expectLater(
      inventory.deactivateStorageLocation(locationId),
      throwsStateError,
    );
    expect(await inventory.listStorageLocations(warehouseId: 'warehouse-a'),
        hasLength(1));
  });

  test('storage location creation rejects inactive or missing warehouse',
      () async {
    await expectLater(
      inventory.createStorageLocation(
        warehouseId: 'missing-warehouse',
        label: 'Shelf C3',
      ),
      throwsStateError,
    );
    await expectLater(
      inventory.createStorageLocation(
        warehouseId: 'warehouse-a',
        label: '   ',
      ),
      throwsArgumentError,
    );
    expect(await db.query('storage_locations'), isEmpty);
  });
}
