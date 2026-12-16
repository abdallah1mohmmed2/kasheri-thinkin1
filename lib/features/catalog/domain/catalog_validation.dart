import 'catalog_models.dart';

class CatalogValidationException implements Exception {
  const CatalogValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

class CatalogValidator {
  const CatalogValidator();

  CatalogProduct validateProduct(CatalogProduct product) {
    final code = product.code.trim();
    final name = product.name.trim();
    final baseUnit = product.baseUnitName.trim();

    if (code.isEmpty) {
      throw const CatalogValidationException('كود الصنف مطلوب');
    }
    if (code.length > 64) {
      throw const CatalogValidationException('كود الصنف طويل جداً');
    }
    if (name.isEmpty) {
      throw const CatalogValidationException('اسم الصنف مطلوب');
    }
    if (name.length > 200) {
      throw const CatalogValidationException('اسم الصنف طويل جداً');
    }
    if (baseUnit.isEmpty) {
      throw const CatalogValidationException('الوحدة الأساسية مطلوبة');
    }
    final currencyCode = product.pricingCurrencyCode?.trim();
    if (currencyCode != null && !RegExp(r'^[A-Z]{3}
      final plu = product.scalePluCode ?? '';
      if (!RegExp(r'^\d{4}$').hasMatch(plu)) {
        throw const CatalogValidationException(
          'رمز الميزان يجب أن يتكون من أربعة أرقام',
        );
      }
    } else if (product.scalePluCode != null) {
      throw const CatalogValidationException(
        'لا يمكن تعيين رمز ميزان لصنف غير موزون',
      );
    }
    return CatalogProduct(
      id: product.id,
      branchId: product.branchId,
      code: code,
      name: name,
      categoryId: product.categoryId,
      isScaleItem: product.isScaleItem,
      scalePluCode: product.isScaleItem ? product.scalePluCode : null,
      baseUnitName: baseUnit,
      trackExpiry: product.trackExpiry,
      pricingCurrencyCode: currencyCode,
      avgCostScaled: product.avgCostScaled,
      isActive: product.isActive,
    );
  }

  CatalogCategory validateCategory(CatalogCategory category) {
    final name = category.name.trim();
    if (name.isEmpty || name.length > 100) {
      throw const CatalogValidationException(
        'اسم التصنيف مطلوب ويجب ألا يتجاوز 100 حرف',
      );
    }
    if (category.parentId == category.id) {
      throw const CatalogValidationException('لا يمكن جعل التصنيف أباً لنفسه');
    }
    return CatalogCategory(
      id: category.id,
      name: name,
      parentId: category.parentId,
      sortOrder: category.sortOrder,
    );
  }

  CatalogUnit validateUnit(CatalogUnit unit) {
    final name = unit.unitName.trim();
    if (name.isEmpty || name.length > 50) {
      throw const CatalogValidationException(
        'اسم الوحدة مطلوب ويجب ألا يتجاوز 50 حرفاً',
      );
    }
    if (!unit.conversionFactor.isFinite || unit.conversionFactor <= 0) {
      throw const CatalogValidationException(
        'معامل التحويل يجب أن يكون رقماً موجباً وصالحاً',
      );
    }
    if (unit.isBaseUnit && unit.conversionFactor != 1) {
      throw const CatalogValidationException(
        'معامل تحويل الوحدة الأساسية يجب أن يساوي 1',
      );
    }
    for (final value in [
      unit.retailPriceScaled,
      unit.wholesalePriceScaled,
      unit.purchasePriceScaled,
    ]) {
      if (value != null && value < 0) {
        throw const CatalogValidationException('أسعار الوحدة لا يمكن أن تكون سالبة');
      }
    }
    final barcode = normalizeBarcode(unit.barcode);
    return CatalogUnit(
      id: unit.id,
      productId: unit.productId,
      unitName: name,
      conversionFactor: unit.conversionFactor,
      barcode: barcode,
      isBaseUnit: unit.isBaseUnit,
      isDefaultSale: unit.isDefaultSale,
      retailPriceScaled: unit.retailPriceScaled,
      wholesalePriceScaled: unit.wholesalePriceScaled,
      purchasePriceScaled: unit.purchasePriceScaled,
    );
  }

  String? normalizeBarcode(String? value) {
    final barcode = value?.trim();
    if (barcode == null || barcode.isEmpty) return null;
    if (!RegExp(r'^\d{8,14}$').hasMatch(barcode)) {
      throw const CatalogValidationException(
        'الباركود يجب أن يتكون من 8 إلى 14 رقماً',
      );
    }
    return barcode;
  }
}
).hasMatch(currencyCode)) {
      throw const CatalogValidationException('رمز العملة يجب أن يتكون من ثلاثة أحرف كبيرة');
    }
    if (product.avgCostScaled != null && product.avgCostScaled! < 0) {
      throw const CatalogValidationException('متوسط التكلفة لا يمكن أن يكون سالباً');
    }
    if (product.isScaleItem) {
      final plu = product.scalePluCode ?? '';
      if (!RegExp(r'^\d{4}$').hasMatch(plu)) {
        throw const CatalogValidationException(
          'رمز الميزان يجب أن يتكون من أربعة أرقام',
        );
      }
    } else if (product.scalePluCode != null) {
      throw const CatalogValidationException(
        'لا يمكن تعيين رمز ميزان لصنف غير موزون',
      );
    }
    return CatalogProduct(
      id: product.id,
      branchId: product.branchId,
      code: code,
      name: name,
      categoryId: product.categoryId,
      isScaleItem: product.isScaleItem,
      scalePluCode: product.isScaleItem ? product.scalePluCode : null,
      baseUnitName: baseUnit,
      trackExpiry: product.trackExpiry,
      pricingCurrencyCode: product.pricingCurrencyCode,
      avgCostScaled: product.avgCostScaled,
      isActive: product.isActive,
    );
  }

  CatalogCategory validateCategory(CatalogCategory category) {
    final name = category.name.trim();
    if (name.isEmpty || name.length > 100) {
      throw const CatalogValidationException(
        'اسم التصنيف مطلوب ويجب ألا يتجاوز 100 حرف',
      );
    }
    if (category.parentId == category.id) {
      throw const CatalogValidationException('لا يمكن جعل التصنيف أباً لنفسه');
    }
    return CatalogCategory(
      id: category.id,
      name: name,
      parentId: category.parentId,
      sortOrder: category.sortOrder,
    );
  }

  CatalogUnit validateUnit(CatalogUnit unit) {
    final name = unit.unitName.trim();
    if (name.isEmpty || name.length > 50) {
      throw const CatalogValidationException(
        'اسم الوحدة مطلوب ويجب ألا يتجاوز 50 حرفاً',
      );
    }
    if (!unit.conversionFactor.isFinite || unit.conversionFactor <= 0) {
      throw const CatalogValidationException(
        'معامل التحويل يجب أن يكون رقماً موجباً وصالحاً',
      );
    }
    if (unit.isBaseUnit && unit.conversionFactor != 1) {
      throw const CatalogValidationException(
        'معامل تحويل الوحدة الأساسية يجب أن يساوي 1',
      );
    }
    final barcode = normalizeBarcode(unit.barcode);
    return CatalogUnit(
      id: unit.id,
      productId: unit.productId,
      unitName: name,
      conversionFactor: unit.conversionFactor,
      barcode: barcode,
      isBaseUnit: unit.isBaseUnit,
      isDefaultSale: unit.isDefaultSale,
      retailPriceScaled: unit.retailPriceScaled,
      wholesalePriceScaled: unit.wholesalePriceScaled,
      purchasePriceScaled: unit.purchasePriceScaled,
    );
  }

  String? normalizeBarcode(String? value) {
    final barcode = value?.trim();
    if (barcode == null || barcode.isEmpty) return null;
    if (!RegExp(r'^\d{8,14}$').hasMatch(barcode)) {
      throw const CatalogValidationException(
        'الباركود يجب أن يتكون من 8 إلى 14 رقماً',
      );
    }
    return barcode;
  }
}
