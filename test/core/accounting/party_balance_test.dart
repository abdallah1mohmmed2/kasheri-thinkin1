import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/core/accounting/money.dart';
import 'package:supermarket_erp/core/accounting/party_balance.dart';

void main() {
  const precision = CurrencyPrecision(code: 'YER', fractionDigits: 2);

  test('maps signed balances to Arabic labels', () {
    expect(
      PartyBalance(Money.parse('8.50')).label(precision),
      'متبقي له 8.50',
    );
    expect(
      PartyBalance(Money.parse('-3.25')).label(precision),
      'متبقي عليه 3.25',
    );
    expect(
      PartyBalance(Money.zero).label(precision),
      'مسدَّد (0.00)',
    );
  });

  test('projects the signed balance from ledger totals', () {
    final balance = PartyBalance.fromLedger(
      lah: Money.parse('20'),
      alayh: Money.parse('7'),
    );
    expect(balance.signedScaled.scaled, 130000);
  });

  test('blocks credit limit excess unless authorized override exists', () {
    const policy = CreditLimitPolicy();
    final current = PartyBalance(Money.parse('-80'));
    final blocked = policy.evaluate(
      currentBalance: current,
      additionalCredit: Money.parse('30'),
      creditLimit: Money.parse('100'),
      authorizedOverride: false,
    );
    expect(blocked.allowed, isFalse);
    expect(blocked.overrideRequired, isTrue);

    final approved = policy.evaluate(
      currentBalance: current,
      additionalCredit: Money.parse('30'),
      creditLimit: Money.parse('100'),
      authorizedOverride: true,
    );
    expect(approved.allowed, isTrue);
  });
}
