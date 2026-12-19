import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/features/pos/domain/sale_amounts.dart';
import 'package:supermarket_erp/features/pos/domain/sale_payment.dart';

void main() {
  group('SalePayment', () {
    test('accepts a cash payment and normalizes its currency', () {
      final payment = SalePayment(
        method: SalePaymentMethod.cash,
        cashAccountId: ' cash-main ',
        amount: SaleMoney.parse('250.0000'),
        currencyCode: 'yer',
        exchangeRate: SaleMoney.parse('1.0000'),
      );

      expect(payment.method.databaseValue, 'CASH');
      expect(payment.cashAccountId, 'cash-main');
      expect(payment.currencyCode, 'YER');
      expect(payment.amount, SaleMoney.parse('250.0000'));
      expect(payment.walletReceiptNumber, isNull);
    });

    test('accepts wallet payments only with a schema-valid receipt number', () {
      final payment = SalePayment(
        method: SalePaymentMethod.wallet,
        cashAccountId: 'wallet-clearing',
        amount: SaleMoney.parse('75.0000'),
        currencyCode: 'SAR',
        exchangeRate: SaleMoney.parse('0.6667'),
        walletReceiptNumber: 'RCPT-123',
      );

      expect(payment.method.databaseValue, 'WALLET');
      expect(payment.walletReceiptNumber, 'RCPT-123');
    });

    test('requires an account and positive amount and exchange rate', () {
      SalePayment create({
        String account = 'cash',
        SaleMoney? amount,
        SaleMoney? rate,
      }) =>
          SalePayment(
            method: SalePaymentMethod.cash,
            cashAccountId: account,
            amount: amount ?? SaleMoney.parse('1'),
            currencyCode: 'YER',
            exchangeRate: rate ?? SaleMoney.parse('1'),
          );

      expect(() => create(account: '  '), throwsA(isA<SalePaymentException>()));
      expect(
        () => create(amount: SaleMoney.zero),
        throwsA(isA<SalePaymentException>()),
      );
      expect(
        () => create(rate: SaleMoney.zero),
        throwsA(isA<SalePaymentException>()),
      );
    });

    test('rejects invalid currency codes', () {
      expect(
        () => SalePayment(
          method: SalePaymentMethod.cash,
          cashAccountId: 'cash',
          amount: SaleMoney.parse('1'),
          currencyCode: 'YER1',
          exchangeRate: SaleMoney.parse('1'),
        ),
        throwsA(isA<SalePaymentException>()),
      );
    });

    test('rejects wallet receipts shorter than six characters', () {
      expect(
        () => SalePayment(
          method: SalePaymentMethod.wallet,
          cashAccountId: 'wallet',
          amount: SaleMoney.parse('1'),
          currencyCode: 'YER',
          exchangeRate: SaleMoney.parse('1'),
          walletReceiptNumber: '12345',
        ),
        throwsA(isA<SalePaymentException>()),
      );
    });

    test('rejects a wallet receipt on a cash payment', () {
      expect(
        () => SalePayment(
          method: SalePaymentMethod.cash,
          cashAccountId: 'cash',
          amount: SaleMoney.parse('1'),
          currencyCode: 'YER',
          exchangeRate: SaleMoney.parse('1'),
          walletReceiptNumber: '123456',
        ),
        throwsA(isA<SalePaymentException>()),
      );
    });
  });
}
