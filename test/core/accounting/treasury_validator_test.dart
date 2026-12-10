import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/core/accounting/money.dart';
import 'package:supermarket_erp/core/accounting/treasury_models.dart';
import 'package:supermarket_erp/core/accounting/treasury_validator.dart';

void main() {
  const validator = TreasuryValidator();
  const cash = CashAccountSnapshot(
    id: 'cash-1',
    currencyCode: 'YER',
    isActive: true,
  );

  test('accepts a valid receipt voucher', () {
    expect(
      () => validator.validateVoucher(
        const VoucherDraft(
          type: VoucherType.receipt,
          partyId: 'party-1',
          amount: Money.parse('10'),
          currencyCode: 'YER',
          cashAccount: cash,
        ),
      ),
      returnsNormally,
    );
  });

  test('rejects a voucher using a mismatched currency', () {
    expect(
      () => validator.validateVoucher(
        VoucherDraft(
          type: VoucherType.payment,
          partyId: 'party-1',
          amount: Money.parse('10'),
          currencyCode: 'USD',
          cashAccount: cash,
        ),
      ),
      throwsArgumentError,
    );
  });

  test('validates same-currency internal cash transfers', () {
    const destination = CashAccountSnapshot(
      id: 'cash-2',
      currencyCode: 'YER',
      isActive: true,
    );
    expect(
      () => validator.validateTransfer(
        CashTransferDraft(
          fromAccount: cash,
          toAccount: destination,
          amount: Money.parse('10'),
          fee: Money.parse('0.25'),
        ),
      ),
      returnsNormally,
    );
  });

  test('rejects inactive accounts and same-account transfers', () {
    const inactive = CashAccountSnapshot(
      id: 'cash-3',
      currencyCode: 'YER',
      isActive: false,
    );
    expect(
      () => validator.validateTransfer(
        CashTransferDraft(
          fromAccount: inactive,
          toAccount: cash,
          amount: Money.parse('10'),
          fee: Money.zero,
        ),
      ),
      throwsStateError,
    );
    expect(
      () => validator.validateTransfer(
        CashTransferDraft(
          fromAccount: cash,
          toAccount: cash,
          amount: Money.parse('10'),
          fee: Money.zero,
        ),
      ),
      throwsArgumentError,
    );
  });
}
