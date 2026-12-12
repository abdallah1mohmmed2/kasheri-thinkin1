import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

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
  CatalogRepository({required Database database, required this.branchId})
    : _database = database {
    if (branchId.trim().isEmpty) {
      throw ArgumentError.value(branchId, 'branchId', 'Must not be empty');
    }
  }

  final Database _database;
  final String branchId;

  Future<List<CatalogCategory>> listCategories() async {
    final rows = await _database.query(
      'product_categories',
      where: 'deleted_at IS NULL',
      orderBy: 'sort_order ASC, name COLLATE NOCASE ASC',
    );
    return rows.map(CatalogCategory.fromMap).toList(growable: false);
  }

  Future<void> saveCategory(CatalogCategory category) async {
    await _validateCategoryParent(category);
    final duplicate = await _database.query(
      'product_categories',
      columns: ['id'],
      where:
          'name = ? AND COALESCE(parent_id, \'\') = COALESCE(?, \'\') '
          'AND deleted_at IS NULL AND id <> ?',
      whereArgs: [category.name, category.parentId, category.id],
      limit: 1,
    );
    if (duplicate.isNotEmpty) {
      throw const CatalogConflictException(
        'يوجد تصنيف بالاسم نفسه تحت الأب نفسه',
      );
    }
    try {
      final existing = await _database.query(
        'product_categories',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [category.id],
        limit: 1,
      );
      final values = {
        'parent_id': category.parentId,
        'name': category.name,
        'sort_order': category.sortOrder,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'deleted_at': null,
      };
      if (existing.isEmpty) {
        await _database.insert('product_categories', {
          'id': category.id,
          ...values,
        });
      } else {
        await _database.update(
          'product_categories',
          values,
          where: 'id = ?',
          whereArgs: [category.id],
        );
      }
    } on DatabaseException catch (error) {
      throw CatalogPersistenceException(error.toString());
    }
  }

  Future<void> _validateCategoryParent(CatalogCategory category) async {
    var parentId = category.parentId;
    final visited = <String>{};
    while (parentId != null) {
      if (parentId == category.id || !visited.add(parentId)) {
        throw const CatalogConflictException(
          'توجد حلقة غير صالحة في التصنيفات',
        );
      }
      final rows = await _database.query(
        'product_categories',
        columns: ['parent_id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [parentId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const CatalogNotFoundException('التصنيف الأب غير موجود');
      }
      parentId = rows.first['parent_id'] as String?;
    }
  }

  Future<void> archiveCategory(String categoryId) async {
    final children = await _database.query(
      'product_categories',
      columns: ['id'],
      where: 'parent_id = ? AND deleted_at IS NULL',
      whereArgs: [categoryId],
      limit: 1,
    );
    final products = await _database.query(
      'products',
      columns: ['id'],
      where: 'category_id = ? AND deleted_at IS NULL',
      whereArgs: [categoryId],
      limit: 1,
    );
    if (children.isNotEmpty || products.isNotEmpty) {
      throw const CatalogConflictException(
        'انقل الأصناف والتصنيفات الفرعية قبل إيقاف هذا التصنيف',
      );
    }
    final count = await _database.update(
      'product_categories',
      {'deleted_at': DateTime.now().toUtc().toIso8601String()},
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [categoryId],
    );
    if (count == 0) {
      throw const CatalogNotFoundException('التصنيف غير موجود');
    }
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
    return rows.map(CatalogProduct.fromMap).toList(growable: false);
  }

  Future<CatalogProductDetails?> getProduct(String productId) async {
    final products = await _database.query(
      'products',
      where: 'id = ? AND branch_id = ? AND deleted_at IS NULL',
      whereArgs: [productId, branchId],
      limit: 1,
    );
    if (products.isEmpty) return null;
    final units = await _database.query(
      'product_units_barcodes',
      where: 'product_id = ? AND deleted_at IS NULL',
      whereArgs: [productId],
      orderBy: 'is_base_unit DESC, unit_name COLLATE NOCASE ASC',
    );
    return CatalogProductDetails(
      product: CatalogProduct.fromMap(products.first),
      units: units.map(CatalogUnit.fromMap).toList(growable: false),
    );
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

  Future<void> createProduct(
    CatalogProduct product, {
    String? baseBarcode,
  }) async {
    if (product.branchId != branchId) {
      throw const CatalogConflictException(
        'لا يمكن إنشاء صنف خارج الفرع النشط',
      );
    }
    await _database.transaction((txn) async {
      try {
        await txn.insert('products', product.toMap());
        await txn.insert('product_units_barcodes', {
          'id': _newId(),
          'product_id': product.id,
          'unit_name': product.baseUnitName,
          'conversion_factor': 1,
          'barcode': baseBarcode,
          'is_base_unit': 1,
          'is_default_sale': 1,
        });
      } on DatabaseException catch (error) {
        throw CatalogConflictException(
          'تعذر حفظ الصنف أو باركوده بسبب تعارض في البيانات: $error',
        );
      }
    });
  }

  Future<void> updateProduct(CatalogProduct product) async {
    if (product.branchId != branchId) {
      throw const CatalogConflictException(
        'لا يمكن تعديل صنف خارج الفرع النشط',
      );
    }
    final current = await _database.query(
      'products',
      columns: ['base_unit_name'],
      where: 'id = ? AND branch_id = ? AND deleted_at IS NULL',
      whereArgs: [product.id, branchId],
      limit: 1,
    );
    if (current.isEmpty) {
      throw const CatalogNotFoundException('الصنف غير موجود في الفرع النشط');
    }
    if (current.first['base_unit_name'] != product.baseUnitName) {
      throw const CatalogConflictException(
        'غيّر الوحدة الأساسية من شاشة إدارة الوحدات حتى تبقى علاقة الوحدة متطابقة',
      );
    }
    final values = product.toMap()
      ..remove('id')
      ..remove('branch_id');
    values['updated_at'] = DateTime.now().toUtc().toIso8601String();
    try {
      await _database.update(
        'products',
        values,
        where: 'id = ? AND branch_id = ? AND deleted_at IS NULL',
        whereArgs: [product.id, branchId],
      );
    } on DatabaseException catch (error) {
      throw CatalogConflictException('تعارض في كود الصنف أو بياناته: $error');
    }
  }

  Future<void> setProductActive(String productId, bool isActive) async {
    final count = await _database.update(
      'products',
      {
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ? AND branch_id = ? AND deleted_at IS NULL',
      whereArgs: [productId, branchId],
    );
    if (count == 0) {
      throw const CatalogNotFoundException('الصنف غير موجود في الفرع النشط');
    }
  }

  Future<List<CatalogUnit>> listUnits(String productId) async {
    final rows = await _database.rawQuery(
      '''
      SELECT u.* FROM product_units_barcodes u
      JOIN products p ON p.id = u.product_id
      WHERE p.id = ? AND p.branch_id = ? AND p.deleted_at IS NULL
        AND u.deleted_at IS NULL
      ORDER BY u.is_base_unit DESC, u.unit_name COLLATE NOCASE ASC
      ''',
      [productId, branchId],
    );
    return rows.map(CatalogUnit.fromMap).toList(growable: false);
  }

  Future<void> saveUnit(CatalogUnit unit) async {
    await _database.transaction((txn) async {
      final product = await txn.query(
        'products',
        columns: ['id'],
        where: 'id = ? AND branch_id = ? AND deleted_at IS NULL',
        whereArgs: [unit.productId, branchId],
        limit: 1,
      );
      if (product.isEmpty) {
        throw const CatalogNotFoundException('الصنف غير موجود في الفرع النشط');
      }
      final existing = await txn.query(
        'product_units_barcodes',
        where: 'id = ?',
        whereArgs: [unit.id],
        limit: 1,
      );
      if (existing.isNotEmpty &&
          existing.first['product_id'] != unit.productId) {
        throw const CatalogConflictException('معرف الوحدة مستخدم لصنف آخر');
      }
      if (!unit.isBaseUnit &&
          existing.isNotEmpty &&
          existing.first['is_base_unit'] == 1) {
        throw const CatalogConflictException(
          'عيّن وحدة أساسية بديلة قبل تغيير الوحدة الأساسية الحالية',
        );
      }
      if (unit.isDefaultSale) {
        await txn.update(
          'product_units_barcodes',
          {'is_default_sale': 0},
          where: 'product_id = ? AND deleted_at IS NULL',
          whereArgs: [unit.productId],
        );
      }
      if (unit.isBaseUnit) {
        await txn.update(
          'product_units_barcodes',
          {'is_base_unit': 0},
          where: 'product_id = ? AND deleted_at IS NULL',
          whereArgs: [unit.productId],
        );
      }
      final values = unit.toMap()
        ..remove('id')
        ..remove('product_id');
      values['updated_at'] = DateTime.now().toUtc().toIso8601String();
      try {
        if (existing.isEmpty) {
          await txn.insert('product_units_barcodes', unit.toMap());
        } else {
          await txn.update(
            'product_units_barcodes',
            values,
            where: 'id = ?',
            whereArgs: [unit.id],
          );
        }
      } on DatabaseException catch (error) {
        throw CatalogConflictException(
          'تعارض في اسم الوحدة أو الباركود: $error',
        );
      }
      if (unit.isBaseUnit) {
        await txn.update(
          'products',
          {
            'base_unit_name': unit.unitName,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'id = ? AND branch_id = ?',
          whereArgs: [unit.productId, branchId],
        );
      }
    });
  }

  Future<void> archiveUnit(String unitId) async {
    final rows = await _database.rawQuery(
      '''
      SELECT u.* FROM product_units_barcodes u
      JOIN products p ON p.id = u.product_id
      WHERE u.id = ? AND p.branch_id = ? AND p.deleted_at IS NULL
        AND u.deleted_at IS NULL
      LIMIT 1
      ''',
      [unitId, branchId],
    );
    if (rows.isEmpty) {
      throw const CatalogNotFoundException('الوحدة غير موجودة');
    }
    if (rows.first['is_base_unit'] == 1) {
      throw const CatalogConflictException('لا يمكن إيقاف الوحدة الأساسية');
    }
    final count = await _database.update(
      'product_units_barcodes',
      {'deleted_at': DateTime.now().toUtc().toIso8601String()},
      where:
          'id = ? AND product_id IN '
          '(SELECT id FROM products WHERE branch_id = ?)',
      whereArgs: [unitId, branchId],
    );
    if (count == 0) {
      throw const CatalogNotFoundException('الوحدة غير موجودة في الفرع النشط');
    }
  }

  String _newId() => _catalogUuid.v4();
}
