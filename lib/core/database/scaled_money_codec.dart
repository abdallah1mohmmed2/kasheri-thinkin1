class ScaledMoneyCodec {
  const ScaledMoneyCodec._();

  static const int scale = 10000;
  static final BigInt _max = BigInt.parse('9223372036854775807');
  static final BigInt _minMagnitude = BigInt.parse('9223372036854775808');

  /// Converts a SQLite numeric value through its shortest decimal representation.
  /// Rounds half away from zero and never performs monetary math with double.
  static int toScaled(Object value) {
    final source = value.toString().trim();
    final match = RegExp(
      r'^([+-]?)(\d+)(?:\.(\d*))?(?:[eE]([+-]?\d+))?$',
    ).firstMatch(source);
    if (match == null) {
      throw FormatException('Invalid monetary value: $source');
    }
    final negative = match.group(1) == '-';
    final whole = match.group(2)!;
    final fraction = match.group(3) ?? '';
    final exponent = int.parse(match.group(4) ?? '0');
    final digits = BigInt.parse('$whole$fraction');
    final shift = 4 - fraction.length + exponent;
    BigInt magnitude;
    if (shift >= 0) {
      if (shift > 100) throw RangeError('Monetary value exceeds int64.');
      magnitude = digits * BigInt.from(10).pow(shift);
    } else if (shift < -100) {
      magnitude = BigInt.zero;
    } else {
      final divisor = BigInt.from(10).pow(-shift);
      magnitude = digits ~/ divisor;
      if ((digits % divisor) * BigInt.from(2) >= divisor) {
        magnitude += BigInt.one;
      }
    }
    final limit = negative ? _minMagnitude : _max;
    if (magnitude > limit) {
      throw RangeError('Monetary value exceeds signed 64-bit range: $source');
    }
    return (negative ? -magnitude : magnitude).toInt();
  }

  static String format(int scaled) {
    final negative = scaled < 0;
    final digits = BigInt.from(scaled).abs().toString().padLeft(5, '0');
    final whole = digits.substring(0, digits.length - 4);
    final fraction = digits.substring(digits.length - 4);
    return '${negative ? '-' : ''}$whole.$fraction';
  }
}
