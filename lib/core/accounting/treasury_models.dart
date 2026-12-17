import 'money.dart';

enum VoucherType { receipt, payment, adjustment }

class CashAccountSnapshot {
  const CashAccountSnapshot({
    required this.id,
    required this.currencyCode,
    required this.isActive,
    this.deletedAt,
  });

  final String id;
  final String currencyCode;
  final bool isActive;
  final DateTime? deletedAt;

  bool get isAvailable => isActive && deletedAt == null;
}

class VoucherDraft {
  const VoucherDraft({
    required this.type,
    required this.partyId,
    required this.amount,
    required this.currencyCode,
    this.cashAccount,
  });

  final VoucherType type;
  final String partyId;
  final Money amount;
  final String currencyCode;
  final CashAccountSnapshot? cashAccount;
}

class CashTransferDraft {
  const CashTransferDraft({
    required this.fromAccount,
    required this.toAccount,
    required this.amount,
    required this.fee,
  });

  final CashAccountSnapshot fromAccount;
  final CashAccountSnapshot toAccount;
  final Money amount;
  final Money fee;
}
