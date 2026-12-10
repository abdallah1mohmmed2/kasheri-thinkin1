import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/features/pos/domain/sale_amounts.dart';

void main() {
  group('SaleMoney', () {
    test('parses decimal text into scaled integers exactly', () {
      expect(SaleMoney.parse('12.3456').scaled, 123456);
      expect(SaleMoney.parse('0.0001').scaled, 1);
      expect(SaleMoney.parse('-2.5').scaled, -25000);
    });

    test('rounds half away from zero at the fifth decimal place', () {
      expect(SaleMoney.parse('1.23445').scaled, 12345);
      expect(SaleMoney.parse('-1.23445').scaled, -12345);
      expect(SaleMoney.parse('1.23444').scaled, 12344);
    });

    test('rejects malformed and out-of-range input', () {
      expect(() => SaleMoney.parse(''), throwsFormatException);
      expect(() => SaleMoney.parse('1,200.00'), throwsFormatException);
      expect(() => SaleMoney.parse('1e3'), throwsFormatException);
      expect(
        () => SaleMoney.parse('999999999999999999999999.00'),
        throwsFormatException,
      );
    });

    test('formats a fixed four-decimal representation', () {
      expect(SaleMoney.fromScaled(7).toDecimalString(), '0.0007');
      expect(SaleMoney.fromScaled(-120000).toDecimalString(), '-12.0000');
    });

    test('uses integer intermediates for ratio calculations', () {
      expect(
        SaleMoney.fromScaled(10001).multiplyByRatio(1, 2).scaled,
        5001,
      );
    });

    test('detects arithmetic overflow', () {
      final maximum = SaleMoney.fromScaled(0x7FFFFFFFFFFFFFFF);
      expect(() => maximum + SaleMoney.fromScaled(1), throwsRangeError);
    });
  });

  group('SaleTotals', () {
    test('calculates a cash sale with line and document discounts', () {
      final totals = SaleTotals.calculate(
        lines: [
          SaleLineAmounts(
            gross: SaleMoney.parse('10.0000'),
            discount: SaleMoney.parse('1.0000'),
          ),
          SaleLineAmounts(gross: SaleMoney.parse('5.0000')),
        ],
        documentDiscount: SaleMoney.parse('0.5000'),
        payments: [SaleMoney.parse('13.5000')],
        hasCustomer: false,
      );

      expect(totals.subtotal, SaleMoney.parse('15.0000'));
      expect(totals.lineDiscounts, SaleMoney.parse('1.0000'));
      expect(totals.netTotal, SaleMoney.parse('13.5000'));
      expect(totals.paidTotal, totals.netTotal);
      expect(totals.remaining, SaleMoney.zero);
      expect(totals.isPaid, isTrue);
    });

    test('allows partial and credit sales only with a customer', () {
      final totals = SaleTotals.calculate(
        lines: [
          SaleLineAmounts(gross: SaleMoney.parse('20.0000')),
        ],
        documentDiscount: SaleMoney.zero,
        payments: [SaleMoney.parse('5.0000')],
        hasCustomer: true,
      );

      expect(totals.paidTotal, SaleMoney.parse('5.0000'));
      expect(totals.remaining, SaleMoney.parse('15.0000'));
      expect(totals.isPaid, isFalse);
      expect(
        () => SaleTotals.calculate(
          lines: [
            SaleLineAmounts(gross: SaleMoney.parse('20.0000')),
          ],
          documentDiscount: SaleMoney.zero,
          payments: [SaleMoney.parse('5.0000')],
          hasCustomer: false,
        ),
        throwsA(isA<SaleAmountException>()),
      );
    });

    test('rejects invalid discounts, zero payments, and overpayment', () {
      expect(
        () => SaleTotals.calculate(
          lines: [
            SaleLineAmounts(
              gross: SaleMoney.parse('10.0000'),
              discount: SaleMoney.parse('11.0000'),
            ),
          ],
          documentDiscount: SaleMoney.zero,
          payments: [],
          hasCustomer: false,
        ),
        throwsA(isA<SaleAmountException>()),
      );

      expect(
        () => SaleTotals.calculate(
          lines: [
            SaleLineAmounts(gross: SaleMoney.parse('10.0000')),
          ],
          documentDiscount: SaleMoney.zero,
          payments: [SaleMoney.zero],
          hasCustomer: false,
        ),
        throwsA(isA<SaleAmountException>()),
      );

      expect(
        () => SaleTotals.calculate(
          lines: [
            SaleLineAmounts(gross: SaleMoney.parse('10.0000')),
          ],
          documentDiscount: SaleMoney.zero,
          payments: [SaleMoney.parse('10.0001')],
          hasCustomer: true,
        ),
        throwsA(isA<SaleAmountException>()),
      );
    });

    test('rejects empty invoices and discounts above eligible subtotal', () {
      expect(
        () => SaleTotals.calculate(
          lines: const [],
          documentDiscount: SaleMoney.zero,
          payments: [],
          hasCustomer: false,
        ),
        throwsA(isA<SaleAmountException>()),
      );

      expect(
        () => SaleTotals.calculate(
          lines: [
            SaleLineAmounts(gross: SaleMoney.parse('10.0000')),
          ],
          documentDiscount: SaleMoney.parse('10.0001'),
          payments: [],
          hasCustomer: false,
        ),
        throwsA(isA<SaleAmountException>()),
      );
    });
  });
}
