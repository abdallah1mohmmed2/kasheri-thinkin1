import 'sale_amounts.dart';

/// Quantity and conversion values use the same 1/10000 integer scale as the
/// POS quantity contract. They are never represented as binary doubles.
final class SaleCartLine {
  SaleCartLine({
    required this.productId,
    required this.unitId,
    required this.unitName,
    required this.quantityScaled,
    required this.conversionFactorScaled,
    required this.unitPrice,
    required this.unitCostSnapshot,
    this.discount = SaleMoney.zero,
    this.scannedBarcode,
  }) {
    if (productId.trim().isEmpty || unitName.trim().isEmpty) {
      throw const SaleCartException('Product and unit are required.');
    }
    if (quantityScaled <= 0 || conversionFactorScaled <= 0) {
      throw const SaleCartException(
        'Quantity and unit conversion factor must be positive.',
      );
    }
    if (unitPrice.isNegative ||
        unitCostSnapshot.isNegative ||
        discount.isNegative) {
      throw const SaleCartException(
        'Price, cost, and discount cannot be negative.',
      );
    }
    if (discount > gross) {
      throw const SaleCartException('Line discount exceeds the line amount.');
    }
  }

  final String productId;
  final String? unitId;
  final String unitName;
  final int quantityScaled;
  final int conversionFactorScaled;
  final SaleMoney unitPrice;
  final SaleMoney unitCostSnapshot;
  final SaleMoney discount;
  final String? scannedBarcode;

  SaleMoney get gross =>
      unitPrice.multiplyByRatio(quantityScaled, SaleMoney.scale);

  SaleMoney get net => gross - discount;

  int get baseQuantityScaled {
    final product = BigInt.from(quantityScaled) *
        BigInt.from(conversionFactorScaled);
    final divisor = BigInt.from(SaleMoney.scale);
    final quotient = product ~/ divisor;
    final remainder = product % divisor;
    final rounded =
        remainder * BigInt.two >= divisor ? quotient + BigInt.one : quotient;
    if (rounded > BigInt.from(0x7FFFFFFFFFFFFFFF)) {
      throw RangeError('Base quantity overflow.');
    }
    return rounded.toInt();
  }

  SaleCartLine copyWith({
    int? quantityScaled,
    SaleMoney? unitPrice,
    SaleMoney? discount,
  }) =>
      SaleCartLine(
        productId: productId,
        unitId: unitId,
        unitName: unitName,
        quantityScaled: quantityScaled ?? this.quantityScaled,
        conversionFactorScaled: conversionFactorScaled,
        unitPrice: unitPrice ?? this.unitPrice,
        unitCostSnapshot: unitCostSnapshot,
        discount: discount ?? this.discount,
        scannedBarcode: scannedBarcode,
      );

  String get identity => '$productId::${unitId ?? ''}';
}

/// Immutable cart operations make UI edits deterministic and easy to test.
final class SaleCart {
  SaleCart._(this.lines);

  factory SaleCart.empty() => SaleCart._(const []);

  final List<SaleCartLine> lines;

  bool get isEmpty => lines.isEmpty;
  int get lineCount => lines.length;

  SaleCart add(SaleCartLine line) {
    final index = lines.indexWhere((item) => item.identity == line.identity);
    final next = List<SaleCartLine>.of(lines);
    if (index < 0) {
      next.add(line);
    } else {
      final current = next[index];
      if (current.conversionFactorScaled != line.conversionFactorScaled ||
          current.unitPrice != line.unitPrice ||
          current.unitCostSnapshot != line.unitCostSnapshot ||
          current.discount != line.discount) {
        throw const SaleCartException(
          'A matching product/unit already exists with different price or cost; '
          'update that line explicitly.',
        );
      }
      final combined = BigInt.from(current.quantityScaled) +
          BigInt.from(line.quantityScaled);
      if (combined > BigInt.from(0x7FFFFFFFFFFFFFFF)) {
        throw RangeError('Cart quantity overflow.');
      }
      next[index] = current.copyWith(quantityScaled: combined.toInt());
    }
    return SaleCart._(List.unmodifiable(next));
  }

  SaleCart updateQuantity(String identity, int quantityScaled) {
    if (quantityScaled <= 0) {
      throw const SaleCartException('Quantity must be positive.');
    }
    final index = lines.indexWhere((line) => line.identity == identity);
    if (index < 0) {
      throw const SaleCartException('Cart line was not found.');
    }
    final next = List<SaleCartLine>.of(lines);
    next[index] = next[index].copyWith(quantityScaled: quantityScaled);
    return SaleCart._(List.unmodifiable(next));
  }

  SaleCart remove(String identity) {
    final next = lines.where((line) => line.identity != identity).toList();
    return SaleCart._(List.unmodifiable(next));
  }

  SaleCart clear() => SaleCart.empty();

  SaleTotals totals({
    required SaleMoney documentDiscount,
    required List<SaleMoney> payments,
    required bool hasCustomer,
  }) =>
      SaleTotals.calculate(
        lines: lines
            .map((line) => SaleLineAmounts(
                  gross: line.gross,
                  discount: line.discount,
                ))
            .toList(growable: false),
        documentDiscount: documentDiscount,
        payments: payments,
        hasCustomer: hasCustomer,
      );
}

final class SaleCartException implements Exception {
  const SaleCartException(this.message);

  final String message;

  @override
  String toString() => message;
}
