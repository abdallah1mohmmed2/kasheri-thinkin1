import 'package:uuid/uuid.dart';

const _uuid = Uuid();

class CatalogCategory {
  const CatalogCategory({
    required this.id,
    required this.name,
    this.parentId,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final String? parentId;
  final int sortOrder;

  factory CatalogCategory.fromMap(Map<String, Object?> map) {
    return CatalogCategory(
      id: map['id']! as String,
      name: map['name']! as String,
      parentId: map['parent_id'] as String?,
      sortOrder: (map['sort_order'] as int?) ?? 0,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'parent_id': parentId,
        'name': name,
        'sort_order': sortOrder,
      };
}

class CatalogProduct {
  CatalogProduct({
    String? id,
    required this.branchId,
    required this.code,
    required this.name,
    this.categoryId,
    this.isScaleItem = false,
    this.scalePluCode,
    this.baseUnitName = 'حبة',
    this.trackExpiry = false,
    this.pricingCurrencyCode,
    this.avgCostScaled,
    this.isActive = true,
  }) : id = id ?? _uuid.v4();

  final String id;
  final String branchId;
  final String code;
  final String name;
  final String? categoryId;
  final bool isScaleItem;
  final String? scalePluCode;
  final String baseUnitName;
  final bool trackExpiry;
  final String? pricingCurrencyCode;

  /// Exact v9 scaled integer (scale 10,000); null means preserve existing value.
  final int? avgCostScaled;
  final bool isActive;

  factory CatalogProduct.fromMap(Map<String, Object?> map) {
    return CatalogProduct(
      id: map['id']! as String,
      branchId: map['branch_id']! as String,
      code: map['code']! as String,
      name: map['name']! as String,
      categoryId: map['category_id'] as String?,
      isScaleItem: (map['is_scale_item'] as int? ?? 0) == 1,
      scalePluCode: map['scale_plu_code'] as String?,
      baseUnitName: map['base_unit_name'] as String? ?? 'حبة',
      trackExpiry: (map['track_expiry'] as int? ?? 0) == 1,
      pricingCurrencyCode: map['pricing_currency_code'] as String?,
      avgCostScaled: map['avg_cost_scaled'] as int?,
      isActive: (map['is_active'] as int? ?? 1) == 1,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'branch_id': branchId,
        'code': code,
        'name': name,
        'category_id': categoryId,
        'is_scale_item': isScaleItem ? 1 : 0,
        'scale_plu_code': scalePluCode,
        'base_unit_name': baseUnitName,
        'track_expiry': trackExpiry ? 1 : 0,
        'pricing_currency_code': pricingCurrencyCode,
        'is_active': isActive ? 1 : 0,
      };
}

class CatalogUnit {
  CatalogUnit({
    String? id,
    required this.productId,
    required this.unitName,
    required this.conversionFactor,
    this.barcode,
    this.isBaseUnit = false,
    this.isDefaultSale = false,
    this.retailPriceScaled,
    this.wholesalePriceScaled,
    this.purchasePriceScaled,
  }) : id = id ?? _uuid.v4();

  final String id;
  final String productId;
  final String unitName;
  final double conversionFactor;
  final String? barcode;
  final bool isBaseUnit;
  final bool isDefaultSale;

  /// Exact v9 scaled integers (scale 10,000); null means preserve on update.
  final int? retailPriceScaled;
  final int? wholesalePriceScaled;
  final int? purchasePriceScaled;

  factory CatalogUnit.fromMap(Map<String, Object?> map) {
    return CatalogUnit(
      id: map['id']! as String,
      productId: map['product_id']! as String,
      unitName: map['unit_name']! as String,
      conversionFactor: (map['conversion_factor'] as num).toDouble(),
      barcode: map['barcode'] as String?,
      isBaseUnit: (map['is_base_unit'] as int? ?? 0) == 1,
      isDefaultSale: (map['is_default_sale'] as int? ?? 0) == 1,
      retailPriceScaled: map['retail_price_scaled'] as int?,
      wholesalePriceScaled: map['wholesale_price_scaled'] as int?,
      purchasePriceScaled: map['purchase_price_scaled'] as int?,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'product_id': productId,
        'unit_name': unitName,
        'conversion_factor': conversionFactor,
        'barcode': barcode,
        'is_base_unit': isBaseUnit ? 1 : 0,
        'is_default_sale': isDefaultSale ? 1 : 0,
      };
}

class CatalogProductDetails {
  const CatalogProductDetails({required this.product, required this.units});

  final CatalogProduct product;
  final List<CatalogUnit> units;
}
