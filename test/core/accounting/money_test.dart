import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/core/accounting/money.dart';

void main() {
  group('Money', () {
    test('parses exact scaled values', () {
      expect(Money.parse('12.3456').scaled, 123456);
      expect(Money.parse('-0.0001').scaled, -1);
    });

    test('rounds excess precision half away from zero', () {
      expect(Money.parse('1.23445').scaled, 12345);
      expect(Money.parse('-1.23445').scaled, -12345);
      expect(Money.parse('1.23444').scaled, 12344);
    });

    test('formats at explicit currency precision', () {
      expect(Money.parse('12.3456').toDecimal(fractionDigits: 2), '12.35');
      expect(Money.parse('-12.3449').toDecimal(fractionDigits: 2), '-12.34');
      expect(Money.parse('12').toDecimal(fractionDigits: 0), '12');
    });

    test('rejects malformed decimal input', () {
      expect(() => Money.parse('1,25'), throwsFormatException);
      expect(() => Money.parse('NaN'), throwsFormatException);
    });

    test('checks signed 64-bit overflow', () {
      expect(
        () => Money.fromScaled(0x7fffffffffffffff) + Money.fromScaled(1),
        throwsRangeError,
      );
    });
  });
}
