import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/features/pos/domain/sale_amounts.dart';
import 'package:supermarket_erp/features/pos/domain/sale_return.dart';

SaleReturnLine returnLine({
  int sold = 30000,
  int returned = 0,
  int requested = 10000,
  String total = '10.0000',
  String refunded = '0.0000',
}) =>
    SaleReturnLine(
      originalInvoiceLineId: 'invoice-line-1',
      productId: 'product-1',
      soldQuantityScaled: sold,
      previouslyReturnedQuantityScaled: returned,
      requestedQuantityScaled: requested,
      originalLineNetTotal: SaleMoney.parse(total),
      previouslyRefundedTotal: SaleMoney.parse(refunded),
      restock: true,
    );

void main() {
  group('SaleReturnLine', () {
    test('calculates partial refund from original line price', () {
      final line = returnLine();
      expect(line.refundAmount, SaleMoney.parse('3.3333'));
    });

    test('rejects returns beyond remaining sold quantity', () {
      expect(
        () => returnLine(sold: 10000, requested: 10001),
        throwsA(isA<SaleReturnException>()),
      );
    });

    test('repeated partial returns reconcile to original line total', () {
      final first = returnLine(requested: 10000);
      final second = returnLine(
        returned: 10000,
        requested: 10000,
        refunded: first.refundAmount.toDecimalString(),
      );
      final third = returnLine(
        returned: 20000,
        requested: 10000,
        refunded: (first.refundAmount + second.refundAmount).toDecimalString(),
      );

      expect(
        first.refundAmount + second.refundAmount + third.refundAmount,
        SaleMoney.parse('10.0000'),
      );
    });

    test('rejects inconsistent previously refunded totals', () {
      expect(
        () => returnLine(
          returned: 10000,
          requested: 10000,
          refunded: '1.0000',
        ),
        throwsA(isA<SaleReturnException>()),
      );
    });

    test('draft rejects duplicate original lines and empty returns', () {
      expect(() => SaleReturnDraft([]), throwsA(isA<SaleReturnException>()));
      expect(
        () => SaleReturnDraft([returnLine(), returnLine()]),
        throwsA(isA<SaleReturnException>()),
      );
    });
  });
}
