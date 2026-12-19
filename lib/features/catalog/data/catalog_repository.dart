import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/branch_session_service.dart';
import '../../../core/database/database_transaction_runner.dart';
import '../../../core/database/scaled_money_store.dart';
import '../domain/catalog_models.dart';

class CatalogConflictException implements Exception {
  const CatalogConflictException(this.message);

  final String message;

  @override
  String toString() => message;
}

class CatalogNotFoundException implements Exception {
  const CatalogNotFoundException(this.message);

  final String message;

  @override
  String toString() => message;
}

class CatalogPersistenceException implements Exception {
  const CatalogPersistenceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Uses the existing v8 catalog tables. The branch ID must come from the
/// active branch session owned by the Foundation module.
const _catalogUuid = Uuid();

class CatalogRepository {
  CatalogRepository({
    required Database database,
    required DatabaseTransactionRunner transactionRunner,
    required this.session,
  })  : _database = database,
        _transactionRunner = transactionRunner,
        branchId = session.branchId {
    if (branchId.trim().isEmpty) {
      throw ArgumentError.value(branchId, 'branchId', 'Must not be empty');
    }
  }

  final Database _database;
  final DatabaseTransactionRunner _transactionRunner;
  final BranchSessionContext session;
  final String branchId;

  Future<List<CatalogCategory>> listCategories() async {
    final rows = await _database.query(
      'product_categories',
      where: 'deleted_at IS NULL',
      orderBy: 'sort_order ASC, name COLLATE NOCASE ASC',
    );
    return rows.map(CatalogCategory.fromMap).toList(growable: false);
  }

  Future<List<String>> listActiveCurrencyCodes() async {
    final rows = await _database.query(
      'currencies',
      columns: ['code'],
      where: 'is_active = 1',
      orderBy: 'code ASC',
    );
    return rows.map((row) => row['code']! as String).toList(growable: false);
  }

  Future<void> saveCategory(CatalogCategory category) async {
    await _transactionRunner.run<void>(
      session: session,
      action: 'CATALOG_CATEGORY_SAVED',
      entityType: 'product_category',
      entityId: category.id,
      newData: {'name': category.name, 'parent_id': category.parentId},
      operation: (txn) async {
        await _validateCategoryParent(category, txn);
        final duplicate = await txn.query('product_categories',
            columns: ['id'],
            where:
                'name = ? AND COALESCE(parent_id, \'\') = COALESCE(?, \'\') AND deleted_at IS NULL AND id <> ?',
            whereArgs: [category.name, category.parentId ?? '', category.id],
            limit: 1);
        if (duplicate.isNotEmpty)
          throw const CatalogConflictException(
              'يوجد تصنيف بالاسم نفسه تحت الأب نفسه');
        final existing = await txn.query('product_categories',
            columns: ['id'],
            where: 'id = ?',
            whereArgs: [category.id],
            limit: 1);
        final values = {
          'parent_id': category.parentId,
          'name': category.name,
          'sort_order': category.sortOrder,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
          'deleted_at': null,
        };
        if (existing.isEmpty) {
          await txn
              .insert('product_categories', {'id': category.id, ...values});
        } else {
          await txn.update('product_categories', values,
              where: 'id = ?', whereArgs: [category.id]);
        }
      },
    );
  }

  Future<void> _validateCategoryParent(
      CatalogCategory category, DatabaseExecutor executor) async {
    var parentId = category.parentId;
    final visited = <String>{};
    while (parentId != null) {
      if (parentId == category.id || !visited.add(parentId))
        throw const CatalogConflictException(
            'توجد حلقة غير صالحة في التصنيفات');
      final rows = await executor.query('product_categories',
          columns: ['parent_id'],
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [parentId],
          limit: 1);
      if (rows.isEmpty)
        throw const CatalogNotFoundException('التصنيف الأب غير موجود');
      parentId = rows.first['parent_id'] as String?;
    }
  }

  Future<void> archiveCategory(String categoryId) async {
    await _transactionRunner.run<void>(
      session: session,
      action: 'CATALOG_CATEGORY_ARCHIVED',
      entityType: 'product_category',
      entityId: categoryId,
      operation: (txn) async {
        final children = await txn.query('product_categories',
            columns: ['id'],
            where: 'parent_id = ? AND deleted_at IS NULL',
            whereArgs: [categoryId],
            limit: 1);
        final products = await txn.query('products',
            columns: ['id'],
            where: 'category_id = ? AND deleted_at IS NULL',
            whereArgs: [categoryId],
            limit: 1);
        if (children.isNotEmpty || products.isNotEmpty)
          throw const CatalogConflictException(
              'انقل الأصناف والتصنيفات الفرعية قبل إيقاف هذا التصنيف');
        final count = await txn.update('product_categories',
            {'deleted_at': DateTime.now().toUtc().toIso8601String()},
            where: 'id = ? AND deleted_at IS NULL', whereArgs: [categoryId]);
        if (count == 0)
          throw const CatalogNotFoundException('التصنيف غير موجود');
      },
    );
  }

  Future<List<CatalogProduct>> listProducts({
    String? search,
    String? categoryId,
    bool activeOnly = true,
    int limit = 50,
    int offset = 0,
  }) async {
    final clauses = <String>['p.branch_id = ?', 'p.deleted_at IS NULL'];
    final args = <Object?>[branchId];
    if (activeOnly) clauses.add('p.is_active = 1');
    if (categoryId != null) {
      clauses.add('p.category_id = ?');
      args.add(categoryId);
    }
    final term = search?.trim();
    if (term != null && term.isNotEmpty) {
      final escaped = term
          .replaceAll(r'\', r'\\')
          .replaceAll('%', r'\%')
          .replaceAll('_', r'\_');
      final pattern = '%$escaped%';
      clauses.add('''
        (p.name LIKE ? ESCAPE '\\'
         OR p.code LIKE ? ESCAPE '\\'
         OR EXISTS (
           SELECT 1 FROM product_units_barcodes u
           WHERE u.product_id = p.id
             AND u.deleted_at IS NULL
             AND u.barcode LIKE ? ESCAPE '\\'
         ))
      ''');
      args.addAll([pattern, pattern, pattern]);
    }
    final rows = await _database.rawQuery(
      'SELECT p.* FROM products p WHERE ${clauses.join(' AND ')} '
      'ORDER BY p.name COLLATE NOCASE ASC LIMIT ? OFFSET ?',
      [...args, limit.clamp(1, 200).toInt(), offset < 0 ? 0 : offset],
    );
    return Future.wait(rows.map(_mapProduct));
  }

  Future<CatalogProductDetails?> getProduct(String productId) async {
    final products = await _database.query('products',
        where: 'id = ? AND branch_id = ? AND deleted_at IS NULL',
        whereArgs: [productId, branchId],
        limit: 1);
    if (products.isEmpty) return null;
    final product = await _mapProduct(products.first);
    final rows = await _database.query('product_units_barcodes',
        where: 'product_id = ? AND deleted_at IS NULL',
        whereArgs: [productId],
        orderBy: 'is_base_unit DESC, unit_name COLLATE NOCASE ASC');
    final units = await Future.wait(
        rows.map((row) => _mapUnit(row, product.pricingCurrencyCode)));
    return CatalogProductDetails(product: product, units: units);
  }

  Future<CatalogProductDetails?> findByBarcode(String barcode) async {
    final rows = await _database.rawQuery(
      '''
      SELECT p.*
      FROM products p
      JOIN product_units_barcodes u ON u.product_id = p.id
      WHERE p.branch_id = ? AND p.deleted_at IS NULL AND p.is_active = 1
        AND u.deleted_at IS NULL AND u.barcode = ?
      LIMIT 1
      ''',
      [branchId, barcode],
    );
    if (rows.isEmpty) return null;
    return getProduct(rows.first['id']! as String);
  }

  Future<void> createProduct(CatalogProduct product,
      {String? baseBarcode}) async {
    if (product.branchId != branchId)
      throw const CatalogConflictException(
          'لا يمكن إنشاء صنف خارج الفرع النشط');
    await _transactionRunner.run<void>(
      session: session,
      action: 'CATALOG_PRODUCT_CREATED',
      entityType: 'product',
      entityId: product.id,
      newData: {'code': product.code, 'name': product.name},
      operation: (txn) async {
        try {
          await txn.insert('products', product.toMap());
          final unitId = _newId();
          await txn.insert('product_units_barcodes', {
            'id': unitId,
            'product_id': product.id,
            'unit_name': product.baseUnitName,
            'conversion_factor': 1,
            'barcode': baseBarcode,
            'is_base_unit': 1,
            'is_default_sale': 1,
          });
          await ScaledMoneyStore.write(txn,
              table: 'products',
              primaryKey: {'id': product.id},
              column: 'avg_cost',
              valueScaled: product.avgCostScaled ?? 0,
              currencyCode: product.pricingCurrencyCode);
          for (final field in const [
            'retail_price',
            'wholesale_price',
            'purchase_price'
          ]) {
            await ScaledMoneyStore.write(txn,
                table: 'product_units_barcodes',
                primaryKey: {'id': unitId},
                column: field,
                valueScaled: 0,
                currencyCode: product.pricingCurrencyCode);
          }
        } on DatabaseException catch (error) {
          throw CatalogConflictException(
              'تعذر حفظ الصنف أو باركوده بسبب تعارض في البيانات: $error');
        }
      },
    );
  }

  Future<void> updateProduct(CatalogProduct product) async {
    if (product.branchId != branchId)
      throw const CatalogConflictException(
          'لا يمكن تعديل صنف خارج الفرع النشط');
    await _transactionRunner.run<void>(
      session: session,
      action: 'CATALOG_PRODUCT_UPDATED',
      entityType: 'product',
      entityId: product.id,
      newData: {'code': product.code, 'name': product.name},
      operation: (txn) async {
        final current = await txn.query('products',
            columns: ['base_unit_name', 'pricing_currency_code'],
            where: 'id = ? AND branch_id = ? AND deleted_at IS NULL',
            whereArgs: [product.id, branchId],
            limit: 1);
        if (current.isEmpty)
          throw const CatalogNotFoundException(
              'الصنف غير موجود في الفرع النشط');
        if (current.first['base_unit_name'] != product.baseUnitName) {
          throw const CatalogConflictException(
              'غيّر الوحدة الأساسية من شاشة إدارة الوحدات حتى تبقى علاقة الوحدة متطابقة');
        }
        final oldCurrency = current.first['pricing_currency_code'] as String?;
        if (oldCurrency != product.pricingCurrencyCode) {
          final currentCost = await ScaledMoneyStore.read(
            txn,
            table: 'products',
            primaryKey: {'id': product.id},
            column: 'avg_cost',
          );
          if (currentCost != null && currentCost != 0) {
            throw const CatalogConflictException(
              'لا يمكن تغيير عملة الصنف بعد تسجيل تكلفة؛ أنشئ إجراء إعادة تسعير صريحاً.',
            );
          }
          final units = await txn.query(
            'product_units_barcodes',
            columns: ['id'],
            where: 'product_id = ? AND deleted_at IS NULL',
            whereArgs: [product.id],
          );
          for (final unit in units) {
            final unitId = unit['id']! as String;
            for (final field in const [
              'retail_price',
              'wholesale_price',
              'purchase_price',
            ]) {
              final value = await ScaledMoneyStore.read(
                txn,
                table: 'product_units_barcodes',
                primaryKey: {'id': unitId},
                column: field,
              );
              if (value != null && value != 0) {
                throw const CatalogConflictException(
                  'لا يمكن تغيير عملة الصنف بعد تسجيل أسعار للوحدات؛ أعد تسعيرها أولاً.',
                );
              }
            }
          }
        }
        final values = product.toMap()
          ..remove('id')
          ..remove('branch_id');
        values['updated_at'] = DateTime.now().toUtc().toIso8601String();
        await txn.update('products', values,
            where: 'id = ? AND branch_id = ? AND deleted_at IS NULL',
            whereArgs: [product.id, branchId]);
        final oldCost = await ScaledMoneyStore.read(txn,
            table: 'products',
            primaryKey: {'id': product.id},
            column: 'avg_cost');
        if (oldCost == null && product.avgCostScaled == null)
          throw StateError('Missing scaled product average cost.');
        await ScaledMoneyStore.write(txn,
            table: 'products',
            primaryKey: {'id': product.id},
            column: 'avg_cost',
            valueScaled: product.avgCostScaled ?? oldCost!,
            currencyCode: product.pricingCurrencyCode);
        if (oldCurrency != product.pricingCurrencyCode) {
          final units = await txn.query('product_units_barcodes',
              columns: ['id'],
              where: 'product_id = ? AND deleted_at IS NULL',
              whereArgs: [product.id]);
          for (final row in units) {
            final id = row['id']! as String;
            for (final field in const [
              'retail_price',
              'wholesale_price',
              'purchase_price'
            ]) {
              final value = await ScaledMoneyStore.read(txn,
                  table: 'product_units_barcodes',
                  primaryKey: {'id': id},
                  column: field);
              if (value == null)
                throw StateError(
                    'Missing scaled unit price during currency change.');
              await ScaledMoneyStore.write(txn,
                  table: 'product_units_barcodes',
                  primaryKey: {'id': id},
                  column: field,
                  valueScaled: value,
                  currencyCode: product.pricingCurrencyCode);
            }
          }
        }
      },
    );
  }

  Future<void> setProductActive(String productId, bool isActive) async {
    await _transactionRunner.run<void>(
      session: session,
      action: isActive
          ? 'CATALOG_PRODUCT_ACTIVATED'
          : 'CATALOG_PRODUCT_DEACTIVATED',
      entityType: 'product',
      entityId: productId,
      newData: {'is_active': isActive},
      operation: (txn) async {
        final count = await txn.update(
            'products',
            {
              'is_active': isActive ? 1 : 0,
              'updated_at': DateTime.now().toUtc().toIso8601String()
            },
            where: 'id = ? AND branch_id = ? AND deleted_at IS NULL',
            whereArgs: [productId, branchId]);
        if (count == 0)
          throw const CatalogNotFoundException(
              'الصنف غير موجود في الفرع النشط');
      },
    );
  }

  Future<List<CatalogUnit>> listUnits(String productId) async {
    final rows = await _database.rawQuery(
      '''
      SELECT u.*, p.pricing_currency_code AS pricing_currency_code
      FROM product_units_barcodes u
      JOIN products p ON p.id = u.product_id
      WHERE p.id = ? AND p.branch_id = ? AND p.deleted_at IS NULL
        AND u.deleted_at IS NULL
      ORDER BY u.is_base_unit DESC, u.unit_name COLLATE NOCASE ASC
      ''',
      [productId, branchId],
    );
    return Future.wait(
      rows.map(
        (row) => _mapUnit(
          row,
          row['pricing_currency_code'] as String?,
        ),
      ),
    );
  }

  Future<void> saveUnit(CatalogUnit unit) async {
    await _transactionRunner.run<void>(
      session: session,
      action: 'CATALOG_UNIT_SAVED',
      entityType: 'product_unit',
      entityId: unit.id,
      newData: {'product_id': unit.productId, 'unit_name': unit.unitName},
      operation: (txn) async {
        final product = await txn.query('products',
            columns: ['id', 'pricing_currency_code'],
            where: 'id = ? AND branch_id = ? AND deleted_at IS NULL',
            whereArgs: [unit.productId, branchId],
            limit: 1);
        if (product.isEmpty)
          throw const CatalogNotFoundException(
              'الصنف غير موجود في الفرع النشط');
        final currency = product.first['pricing_currency_code'] as String?;
        final existing = await txn.query('product_units_barcodes',
            where: 'id = ?', whereArgs: [unit.id], limit: 1);
        if (existing.isNotEmpty &&
            existing.first['product_id'] != unit.productId)
          throw const CatalogConflictException('معرف الوحدة مستخدم لصنف آخر');
        if (!unit.isBaseUnit &&
            existing.isNotEmpty &&
            existing.first['is_base_unit'] == 1) {
          throw const CatalogConflictException(
              'عيّن وحدة أساسية بديلة قبل تغيير الوحدة الأساسية الحالية');
        }
        final oldPrices = <String, int>{};
        if (existing.isNotEmpty) {
          for (final field in const [
            'retail_price',
            'wholesale_price',
            'purchase_price'
          ]) {
            final old = await ScaledMoneyStore.read(txn,
                table: 'product_units_barcodes',
                primaryKey: {'id': unit.id},
                column: field);
            if (old == null)
              throw StateError('Missing scaled unit price during update.');
            oldPrices[field] = old;
          }
        }
        if (unit.isDefaultSale)
          await txn.update('product_units_barcodes', {'is_default_sale': 0},
              where: 'product_id = ? AND deleted_at IS NULL',
              whereArgs: [unit.productId]);
        if (unit.isBaseUnit)
          await txn.update('product_units_barcodes', {'is_base_unit': 0},
              where: 'product_id = ? AND deleted_at IS NULL',
              whereArgs: [unit.productId]);
        final values = unit.toMap()
          ..remove('id')
          ..remove('product_id');
        values['updated_at'] = DateTime.now().toUtc().toIso8601String();
        try {
          if (existing.isEmpty) {
            await txn.insert('product_units_barcodes', unit.toMap());
          } else {
            await txn.update('product_units_barcodes', values,
                where: 'id = ?', whereArgs: [unit.id]);
          }
        } on DatabaseException catch (error) {
          throw CatalogConflictException(
              'تعارض في اسم الوحدة أو الباركود: $error');
        }
        final prices = {
          'retail_price':
              unit.retailPriceScaled ?? oldPrices['retail_price'] ?? 0,
          'wholesale_price':
              unit.wholesalePriceScaled ?? oldPrices['wholesale_price'] ?? 0,
          'purchase_price':
              unit.purchasePriceScaled ?? oldPrices['purchase_price'] ?? 0,
        };
        for (final entry in prices.entries) {
          await ScaledMoneyStore.write(txn,
              table: 'product_units_barcodes',
              primaryKey: {'id': unit.id},
              column: entry.key,
              valueScaled: entry.value,
              currencyCode: currency);
        }
        if (unit.isBaseUnit)
          await txn.update(
              'products',
              {
                'base_unit_name': unit.unitName,
                'updated_at': DateTime.now().toUtc().toIso8601String()
              },
              where: 'id = ? AND branch_id = ?',
              whereArgs: [unit.productId, branchId]);
      },
    );
  }

  Future<void> archiveUnit(String unitId) async {
    await _transactionRunner.run<void>(
      session: session,
      action: 'CATALOG_UNIT_ARCHIVED',
      entityType: 'product_unit',
      entityId: unitId,
      operation: (txn) async {
        final rows = await txn.rawQuery('''
          SELECT u.* FROM product_units_barcodes u
          JOIN products p ON p.id = u.product_id
          WHERE u.id = ? AND p.branch_id = ? AND p.deleted_at IS NULL AND u.deleted_at IS NULL LIMIT 1
        ''', [unitId, branchId]);
        if (rows.isEmpty)
          throw const CatalogNotFoundException('الوحدة غير موجودة');
        if (rows.first['is_base_unit'] == 1)
          throw const CatalogConflictException('لا يمكن إيقاف الوحدة الأساسية');
        final count = await txn.update('product_units_barcodes',
            {'deleted_at': DateTime.now().toUtc().toIso8601String()},
            where:
                'id = ? AND product_id IN (SELECT id FROM products WHERE branch_id = ?)',
            whereArgs: [unitId, branchId]);
        if (count == 0)
          throw const CatalogNotFoundException(
              'الوحدة غير موجودة في الفرع النشط');
      },
    );
  }

  Future<CatalogProduct> _mapProduct(Map<String, Object?> row) async {
    final scaled = await ScaledMoneyStore.read(_database,
        table: 'products', primaryKey: {'id': row['id']}, column: 'avg_cost');
    if (scaled == null)
      throw StateError('Missing scaled product average cost.');
    return CatalogProduct.fromMap({...row, 'avg_cost_scaled': scaled});
  }

  Future<CatalogUnit> _mapUnit(
      Map<String, Object?> row, String? currencyCode) async {
    Future<int> read(String column) async {
      final value = await ScaledMoneyStore.read(_database,
          table: 'product_units_barcodes',
          primaryKey: {'id': row['id']},
          column: column);
      if (value == null) throw StateError('Missing scaled unit price.');
      return value;
    }

    final prices = await Future.wait([
      read('retail_price'),
      read('wholesale_price'),
      read('purchase_price')
    ]);
    return CatalogUnit.fromMap({
      ...row,
      'retail_price_scaled': prices[0],
      'wholesale_price_scaled': prices[1],
      'purchase_price_scaled': prices[2],
      'pricing_currency_code': currencyCode
    });
  }

  String _newId() => _catalogUuid.v4();
}
