import 'sale_amounts.dart';

/// Tender method accepted by schema v8's sales_payments table.
enum SalePaymentMethod {
  cash,
  wallet;

  String get databaseValue => switch (this) {
        SalePaymentMethod.cash => 'CASH',
        SalePaymentMethod.wallet => 'WALLET',
      };
}

/// Validated payment row data before it is persisted by the POS repository.
///
/// This class deliberately contains no SQLite dependency. The repository must
/// persist the validated fields using the shared database transaction.
final class SalePayment {
  SalePayment._({
    required this.method,
    required this.cashAccountId,
    required this.amount,
    required this.currencyCode,
    required this.exchangeRate,
    required this.walletReceiptNumber,
  });

  factory SalePayment({
    required SalePaymentMethod method,
    required String cashAccountId,
    required SaleMoney amount,
    required String currencyCode,
    required SaleMoney exchangeRate,
    String? walletReceiptNumber,
  }) {
    final accountId = cashAccountId.trim();
    if (accountId.isEmpty) {
      throw const SalePaymentException(
        'A cash account is required for every payment.',
      );
    }
    if (amount.scaled <= 0) {
      throw const SalePaymentException('Payment amount must be positive.');
    }
    if (exchangeRate.scaled <= 0) {
      throw const SalePaymentException('Exchange rate must be positive.');
    }

    final currency = currencyCode.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw const SalePaymentException('Currency code must contain 3 letters.');
    }

    final receipt = walletReceiptNumber?.trim();
    if (method == SalePaymentMethod.wallet) {
      if (receipt == null || receipt.length < 6) {
        throw const SalePaymentException(
          'Wallet payments require a receipt number of at least 6 characters.',
        );
      }
    } else if (receipt != null && receipt.isNotEmpty) {
      throw const SalePaymentException(
        'A wallet receipt number is only valid for wallet payments.',
      );
    }

    return SalePayment._(
      method: method,
      cashAccountId: accountId,
      amount: amount,
      currencyCode: currency,
      exchangeRate: exchangeRate,
      walletReceiptNumber: method == SalePaymentMethod.wallet ? receipt : null,
    );
  }

  final SalePaymentMethod method;
  final String cashAccountId;
  final SaleMoney amount;
  final String currencyCode;
  final SaleMoney exchangeRate;
  final String? walletReceiptNumber;
}

/// Validation failure for a malformed POS tender draft.
final class SalePaymentException implements Exception {
  const SalePaymentException(this.message);

  final String message;

  @override
  String toString() => message;
}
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
          'Price, cost, and discount cannot be negative.');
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
    final product =
        BigInt.from(quantityScaled) * BigInt.from(conversionFactorScaled);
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
          'A matching product/unit already exists with different price or cost; update that line explicitly.',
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
import 'sale_amounts.dart';
