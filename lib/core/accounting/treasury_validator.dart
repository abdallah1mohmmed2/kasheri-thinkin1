import 'treasury_models.dart';

class TreasuryValidator {
  const TreasuryValidator();

  void validateVoucher(VoucherDraft draft) {
    if (draft.partyId.trim().isEmpty) {
      throw ArgumentError('A party is required for a voucher.');
    }
    if (draft.amount.scaled <= 0) {
      throw ArgumentError('Voucher amount must be positive.');
    }

    final cash = draft.cashAccount;
    if (cash != null) {
      _requireAvailable(cash);
      if (cash.currencyCode != draft.currencyCode) {
        throw ArgumentError('Voucher and cash account currencies differ.');
      }
    }
  }

  void validateTransfer(CashTransferDraft draft) {
    final source = draft.fromAccount;
    final destination = draft.toAccount;
    _requireAvailable(source);
    _requireAvailable(destination);

    if (source.id == destination.id) {
      throw ArgumentError('Source and destination accounts must differ.');
    }
    if (source.currencyCode != destination.currencyCode) {
      throw ArgumentError('Transfer accounts must use the same currency.');
    }
    if (draft.amount.scaled <= 0) {
      throw ArgumentError('Transfer amount must be positive.');
    }
    if (draft.fee.scaled < 0) {
      throw ArgumentError('Transfer fee cannot be negative.');
    }
  }

  void _requireAvailable(CashAccountSnapshot account) {
    if (!account.isAvailable) {
      throw StateError('The selected cash account is inactive or deleted.');
    }
  }
}
