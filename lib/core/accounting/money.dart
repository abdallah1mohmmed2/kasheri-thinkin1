/// Exact monetary value stored as an integer at scale 10,000.
library;

const int moneyScale = 10000;
const int _maxInt64 = 0x7fffffffffffffff;
const int _minInt64 = -0x7fffffffffffffff - 1;

class Money implements Comparable<Money> {
  const Money._(this.scaled);

  final int scaled;

  static const Money zero = Money._(0);

  factory Money.fromScaled(int value) => Money._(value);

  factory Money.parse(String value) {
    final pattern = RegExp(r'^([+-]?)(\d+)(?:\.(\d+))?$');
    final match = pattern.firstMatch(value.trim());
    if (match == null) {
      throw FormatException('Invalid monetary amount', value);
    }

    final negative = match.group(1) == '-';
    final whole = BigInt.parse(match.group(2)!);
    final fraction = match.group(3) ?? '';
    final kept = fraction.padRight(4, '0').substring(0, 4);
    var magnitude =
        whole * BigInt.from(moneyScale) +
        (kept.isEmpty ? BigInt.zero : BigInt.parse(kept));

    if (fraction.length > 4 && int.parse(fraction[4]) >= 5) {
      magnitude += BigInt.one;
    }

    final signed = negative ? -magnitude : magnitude;
    _ensureInt64(signed);
    return Money._(signed.toInt());
  }

  Money operator +(Money other) =>
      Money._(_checkedInt64(BigInt.from(scaled) + BigInt.from(other.scaled)));

  Money operator -(Money other) =>
      Money._(_checkedInt64(BigInt.from(scaled) - BigInt.from(other.scaled)));

  Money operator -() => Money._(_checkedInt64(-BigInt.from(scaled)));

  Money abs() => scaled < 0 ? -this : this;

  @override
  int compareTo(Money other) => scaled.compareTo(other.scaled);

  bool get isZero => scaled == 0;

  bool get isNegative => scaled < 0;

  String toDecimal({required int fractionDigits}) {
    if (fractionDigits < 0 || fractionDigits > 4) {
      throw ArgumentError.value(fractionDigits, 'fractionDigits');
    }

    final divisor = BigInt.from(_pow10(4 - fractionDigits));
    final magnitude = BigInt.from(scaled).abs();
    var rounded = magnitude ~/ divisor;
    final remainder = magnitude % divisor;
    if (remainder * BigInt.two >= divisor) {
      rounded += BigInt.one;
    }

    final sign = scaled < 0 && rounded != BigInt.zero ? '-' : '';
    if (fractionDigits == 0) return '$sign$rounded';

    final base = BigInt.from(_pow10(fractionDigits));
    final whole = rounded ~/ base;
    final fraction = (rounded % base).toString().padLeft(fractionDigits, '0');
    return '$sign$whole.$fraction';
  }

  static int _pow10(int power) {
    var result = 1;
    for (var i = 0; i < power; i++) {
      result *= 10;
    }
    return result;
  }

  static int _checkedInt64(BigInt value) {
    _ensureInt64(value);
    return value.toInt();
  }

  static void _ensureInt64(BigInt value) {
    if (value < BigInt.from(_minInt64) ||
        value > BigInt.from(_maxInt64)) {
      throw RangeError('Monetary value exceeds signed 64-bit storage');
    }
  }

  @override
  String toString() => toDecimal(fractionDigits: 4);

  @override
  bool operator ==(Object other) => other is Money && other.scaled == scaled;

  @override
  int get hashCode => scaled.hashCode;
}

class CurrencyPrecision {
  const CurrencyPrecision({
    required this.code,
    required this.fractionDigits,
  }) : assert(fractionDigits >= 0 && fractionDigits <= 4);

  final String code;
  final int fractionDigits;

  String format(Money amount) =>
      amount.toDecimal(fractionDigits: fractionDigits);
}
