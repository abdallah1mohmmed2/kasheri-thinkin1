import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:supermarket_erp/core/database/audit_service.dart';
import 'package:supermarket_erp/core/database/branch_session_service.dart';
import 'package:supermarket_erp/core/database/database_transaction_runner.dart';
import 'package:supermarket_erp/core/database/sql_script_runner.dart';
import 'package:supermarket_erp/core/database/v10_module_registry_migration.dart';
import 'package:supermarket_erp/core/database/v9_scaled_money_migration.dart';
import 'package:supermarket_erp/features/catalog/application/catalog_service.dart';
import 'package:supermarket_erp/features/catalog/catalog_module.dart';
import 'package:supermarket_erp/features/catalog/presentation/catalog_screen.dart';
import 'package:supermarket_erp/features/catalog/data/catalog_repository.dart';
import 'package:supermarket_erp/features/catalog/domain/catalog_models.dart';

void main() {
  late Database database;
  late CatalogService service;
  late BranchSessionContext session;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    final schema = await rootBundle.loadString(
      'database/migrations/0001_initial_schema.sql',
    );
    database = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 10,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await SqlScriptRunner.execute(db, schema);
          await V9ScaledMoneyMigration.apply(db);
          await V10ModuleRegistryMigration.apply(db);
        },
      ),
    );

    final branch = await database.query(
      'branches',
      columns: ['id'],
      where: 'code = ?',
      whereArgs: ['BR01'],
      limit: 1,
    );
    final role = await database.query(
      'roles',
      columns: ['id'],
      where: 'code = ?',
      whereArgs: ['OWNER'],
      limit: 1,
    );
    expect(branch, isNotEmpty);
    expect(role, isNotEmpty);
    const userId = 'catalog-integration-user';
    await database.insert('users', {
      'id': userId,
      'firebase_uid': 'catalog-integration-firebase',
      'branch_id': branch.single['id'],
      'role_id': role.single['id'],
      'full_name': 'Catalog Integration Test',
    });

    session = await BranchSessionService(database).activate(
      userId: userId,
      branchId: branch.single['id']! as String,
    );
    service = CatalogService(
      repository: CatalogRepository(
        database: database,
        transactionRunner: DatabaseTransactionRunner(database),
        session: session,
      ),
    );
  });

  tearDown(() async {
    await database.close();
  });

  test('module factory binds catalog screen to the validated session', () {
    final screen = CatalogModule.buildScreen(
      database: database,
      session: session,
    );
    expect(screen, isA<CatalogScreen>());
  });

  test('uses canonical v8 schema with v9/v10 migrations and session audit',
      () async {
    final version = await database.rawQuery('PRAGMA user_version');
    expect((version.single.values.single as num).toInt(), 10);

    final product = CatalogProduct(
      branchId: service.branchId,
      code: 'CATALOG-INTEGRATION-001',
      name: 'صنف تكامل',
      pricingCurrencyCode: 'YER',
      avgCostScaled: 876543,
    );
    await service.createProduct(product, baseBarcode: '6298765432109');
    await service.saveUnit(CatalogUnit(
      productId: product.id,
      unitName: 'صندوق',
      conversionFactor: 12,
      barcode: '6298765432110',
      retailPriceScaled: 245678,
      wholesalePriceScaled: 220000,
      purchasePriceScaled: 190000,
    ));

    final details = (await service.getProduct(product.id))!;
    expect(details.product.avgCostScaled, 876543);
    final carton =
        details.units.singleWhere((unit) => unit.unitName == 'صندوق');
    expect(carton.retailPriceScaled, 245678);
    expect(carton.wholesalePriceScaled, 220000);
    expect(carton.purchasePriceScaled, 190000);

    final auditValid = await AuditService().verifyChain(database);
    expect(auditValid, isTrue);
    final module = await database.query(
      'dashboard_actions',
      where: 'action_id = ?',
      whereArgs: ['catalog'],
    );
    expect(module, hasLength(1));
  });
}
