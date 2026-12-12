/// Exact money value for POS domain calculations.
///
/// One unit is 1/10000 of the currency's major unit. Parsing is performed
/// directly from decimal text; no binary floating-point conversion is used.
final class SaleMoney implements Comparable<SaleMoney> {
  const SaleMoney._(this.scaled);

  static const int scale = 10000;
  static const SaleMoney zero = SaleMoney._(0);

  static final BigInt _maxInt = BigInt.from(0x7FFFFFFFFFFFFFFF);
  static final BigInt _minInt = BigInt.from(-0x7FFFFFFFFFFFFFFF) - BigInt.one;

  /// Builds a value from already-scaled integer units.
  factory SaleMoney.fromScaled(int scaled) => SaleMoney._(scaled);

  /// Parses a decimal string and rounds half away from zero to four places.
  ///
  /// Exponent notation, separators, and empty input are rejected deliberately
  /// so callers must normalize localized input before entering the domain.
  factory SaleMoney.parse(String input) {
    final value = input.trim();
    final match = RegExp(r'^([+-]?)(\d+)(?:\.(\d*))?$').firstMatch(value);
    if (match == null) {
      throw const FormatException('Invalid monetary amount.');
    }

    final negative = match.group(1) == '-';
    final whole = BigInt.parse(match.group(2)!);
    final fraction = match.group(3) ?? '';
    final kept = fraction.padRight(4, '0').substring(0, 4);
    var magnitude = whole * BigInt.from(scale) + BigInt.parse(kept);

    if (fraction.length > 4 && int.parse(fraction[4]) >= 5) {
      magnitude += BigInt.one;
    }
    final signed = negative ? -magnitude : magnitude;
    if (signed < _minInt || signed > _maxInt) {
      throw const FormatException('Monetary amount is out of range.');
    }
    return SaleMoney._(signed.toInt());
  }

  final int scaled;

  SaleMoney operator +(SaleMoney other) =>
      _fromBigInt(BigInt.from(scaled) + BigInt.from(other.scaled));

  SaleMoney operator -(SaleMoney other) =>
      _fromBigInt(BigInt.from(scaled) - BigInt.from(other.scaled));

  SaleMoney operator -() => _fromBigInt(-BigInt.from(scaled));

  SaleMoney multiplyByRatio(int numerator, int denominator) {
    if (denominator <= 0 || numerator < 0) {
      throw ArgumentError(
        'Ratio must be non-negative with a positive divisor.',
      );
    }
    final product = BigInt.from(scaled) * BigInt.from(numerator);
    final divisor = BigInt.from(denominator);
    final quotient = product.abs() ~/ divisor;
    final remainder = product.abs() % divisor;
    final rounded = remainder * BigInt.two >= divisor
        ? quotient + BigInt.one
        : quotient;
    return _fromBigInt(product.isNegative ? -rounded : rounded);
  }

  bool get isNegative => scaled < 0;
  bool get isZero => scaled == 0;

  String toDecimalString() {
    final value = BigInt.from(scaled);
    final negative = value.isNegative;
    final digits = value.abs().toString().padLeft(5, '0');
    final whole = digits.substring(0, digits.length - 4);
    final fraction = digits.substring(digits.length - 4);
    return '${negative ? '-' : ''}$whole.$fraction';
  }

  @override
  int compareTo(SaleMoney other) => scaled.compareTo(other.scaled);

  bool operator <(SaleMoney other) => compareTo(other) < 0;
  bool operator <=(SaleMoney other) => compareTo(other) <= 0;
  bool operator >(SaleMoney other) => compareTo(other) > 0;
  bool operator >=(SaleMoney other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is SaleMoney && other.scaled == scaled;

  @override
  int get hashCode => scaled.hashCode;

  @override
  String toString() => toDecimalString();

  static SaleMoney _fromBigInt(BigInt value) {
    if (value < _minInt || value > _maxInt) {
      throw RangeError('Monetary arithmetic overflow.');
    }
    return SaleMoney._(value.toInt());
  }
}

/// Amounts captured for one POS line after the quantity/unit calculation.
final class SaleLineAmounts {
  const SaleLineAmounts({
    required this.gross,
    this.discount = SaleMoney.zero,
  });

  final SaleMoney gross;
  final SaleMoney discount;

  SaleMoney get net {
    if (gross.isNegative || discount.isNegative || discount > gross) {
      throw const SaleAmountException('Invalid line amount or discount.');
    }
    return gross - discount;
  }
}

/// Pure POS totals. Tax is intentionally absent because schema v8 has no
/// sales-tax fields in its invoice header/line contract.
final class SaleTotals {
  const SaleTotals({
    required this.subtotal,
    required this.lineDiscounts,
    required this.documentDiscount,
    required this.netTotal,
    required this.paidTotal,
    required this.remaining,
    required this.change,
  });

  factory SaleTotals.calculate({
    required List<SaleLineAmounts> lines,
    required SaleMoney documentDiscount,
    required List<SaleMoney> payments,
    required bool hasCustomer,
  }) {
    if (lines.isEmpty) {
      throw const SaleAmountException(
        'A sale must contain at least one line.',
      );
    }
    if (documentDiscount.isNegative) {
      throw const SaleAmountException(
        'Document discount cannot be negative.',
      );
    }

    var subtotal = SaleMoney.zero;
    var lineDiscounts = SaleMoney.zero;
    for (final line in lines) {
      subtotal += line.gross;
      lineDiscounts += line.discount;
      // Validate each line's gross and discount before aggregation.
      line.net;
    }

    final eligible = subtotal - lineDiscounts;
    if (documentDiscount > eligible) {
      throw const SaleAmountException(
        'Document discount exceeds the amount eligible for discount.',
      );
    }
    final netTotal = eligible - documentDiscount;

    var paidTotal = SaleMoney.zero;
    for (final payment in payments) {
      if (payment.scaled <= 0) {
        throw const SaleAmountException('Each payment must be positive.');
      }
      paidTotal += payment;
    }

    if (paidTotal > netTotal) {
      throw const SaleAmountException(
        'Payments exceed invoice total; calculate and record change explicitly.',
      );
    }

    final remaining = netTotal - paidTotal;
    if (!remaining.isZero && !hasCustomer) {
      throw const SaleAmountException(
        'A customer is required when an invoice has an outstanding balance.',
      );
    }

    return SaleTotals(
      subtotal: subtotal,
      lineDiscounts: lineDiscounts,
      documentDiscount: documentDiscount,
      netTotal: netTotal,
      paidTotal: paidTotal,
      remaining: remaining,
      change: SaleMoney.zero,
    );
  }

  final SaleMoney subtotal;
  final SaleMoney lineDiscounts;
  final SaleMoney documentDiscount;
  final SaleMoney netTotal;
  final SaleMoney paidTotal;
  final SaleMoney remaining;
  final SaleMoney change;

  bool get isPaid => remaining.isZero;
}

final class SaleAmountException implements Exception {
  const SaleAmountException(this.message);

  final String message;

  @override
  String toString() => message;
}
