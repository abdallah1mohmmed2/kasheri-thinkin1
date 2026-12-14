import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/features/pos/domain/sale_amounts.dart';
import 'package:supermarket_erp/features/pos/domain/sale_cart.dart';
import 'package:supermarket_erp/features/pos/domain/sale_draft.dart';
import 'package:supermarket_erp/features/pos/domain/sale_payment.dart';

SaleCartLine _line({
  String productId = 'product-1',
  int quantity = 10000,
  String price = '10.0000',
}) =>
    SaleCartLine(
      productId: productId,
      unitId: 'each',
      unitName: 'حبة',
      quantityScaled: quantity,
      conversionFactorScaled: 10000,
      unitPrice: SaleMoney.parse(price),
      unitCostSnapshot: SaleMoney.parse('6.0000'),
    );

SalePayment _cash(String amount) => SalePayment(
      method: SalePaymentMethod.cash,
      cashAccountId: 'cash-main',
      amount: SaleMoney.parse(amount),
      currencyCode: 'YER',
      exchangeRate: SaleMoney.parse('1'),
    );

void main() {
  group('SaleDraft', () {
    test('creates an empty normalized draft', () {
      final draft = SaleDraft(currencyCode: ' yer ', customerId: '  c-1 ');
      expect(draft.currencyCode, 'YER');
      expect(draft.customerId, 'c-1');
      expect(draft.isEmpty, isTrue);
    });

    test('adds lines and calculates remaining customer balance', () {
      final draft = SaleDraft(currencyCode: 'YER', customerId: 'customer-1')
          .addLine(_line())
          .addPayment(_cash('4.0000'));

      expect(draft.totals.netTotal, SaleMoney.parse('10'));
      expect(draft.totals.paidTotal, SaleMoney.parse('4'));
      expect(draft.totals.remaining, SaleMoney.parse('6'));
    });

    test('requires a customer before leaving an unpaid balance', () {
      final draft = SaleDraft(currencyCode: 'YER').addLine(_line());
      expect(
        () => draft.addPayment(_cash('4')),
        throwsA(isA<SaleAmountException>()),
      );
    });

    test('rejects payment in a different currency or non-unit rate', () {
      final draft = SaleDraft(currencyCode: 'YER').addLine(_line());
      final foreign = SalePayment(
        method: SalePaymentMethod.cash,
        cashAccountId: 'cash-main',
        amount: SaleMoney.parse('10'),
        currencyCode: 'SAR',
        exchangeRate: SaleMoney.parse('1'),
      );
      expect(
        () => draft.addPayment(foreign),
        throwsA(isA<SaleDraftException>()),
      );
    });

    test('rejects payment total above invoice total', () {
      final draft = SaleDraft(currencyCode: 'YER').addLine(_line());
      expect(
        () => draft.addPayment(_cash('10.0001')),
        throwsA(isA<SaleAmountException>()),
      );
    });

    test('discount and customer edits do not mutate the original draft', () {
      final original = SaleDraft(
        currencyCode: 'YER',
        customerId: 'customer-1',
      ).addLine(_line());
      final discounted = original.setDocumentDiscount(SaleMoney.parse('2'));
      final withoutCustomer = discounted.setCustomer(null);

      expect(original.totals.netTotal, SaleMoney.parse('10'));
      expect(discounted.totals.netTotal, SaleMoney.parse('8'));
      expect(
        () => withoutCustomer.totals,
        throwsA(isA<SaleAmountException>()),
      );
    });

    test('clearing cart also clears payments and document discount', () {
      final draft = SaleDraft(currencyCode: 'YER', customerId: 'customer-1')
          .addLine(_line())
          .setDocumentDiscount(SaleMoney.parse('1'))
          .addPayment(_cash('9'));
      final cleared = draft.clearCart();

      expect(cleared.isEmpty, isTrue);
      expect(cleared.documentDiscount, SaleMoney.zero);
      expect(cleared.payments, isEmpty);
      expect(draft.isEmpty, isFalse);
    });

    test('rejects malformed currency', () {
      expect(
        () => SaleDraft(currencyCode: 'Y'),
        throwsA(isA<SaleDraftException>()),
      );
    });
  });
}
