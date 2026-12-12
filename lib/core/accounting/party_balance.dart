import 'money.dart';

enum PartyBalanceStatus {
  settled,
  remainingForParty,
  remainingFromParty,
}

/// Positive = «له», negative = «عليه», zero = settled.
class PartyBalance {
  const PartyBalance(this.signedScaled);

  final Money signedScaled;

  PartyBalanceStatus get status {
    if (signedScaled.isZero) return PartyBalanceStatus.settled;
    return signedScaled.isNegative
        ? PartyBalanceStatus.remainingFromParty
        : PartyBalanceStatus.remainingForParty;
  }

  Money get absoluteAmount => signedScaled.abs();

  String label(CurrencyPrecision precision) {
    switch (status) {
      case PartyBalanceStatus.settled:
        return 'مسدَّد (${precision.format(Money.zero)})';
      case PartyBalanceStatus.remainingForParty:
        return 'متبقي له ${precision.format(absoluteAmount)}';
      case PartyBalanceStatus.remainingFromParty:
        return 'متبقي عليه ${precision.format(absoluteAmount)}';
    }
  }

  factory PartyBalance.fromLedger({
    required Money lah,
    required Money alayh,
  }) =>
      PartyBalance(lah - alayh);
}

class CreditLimitDecision {
  const CreditLimitDecision({
    required this.allowed,
    required this.exposure,
    required this.limit,
    required this.overrideRequired,
  });

  final bool allowed;
  final Money exposure;
  final Money limit;
  final bool overrideRequired;
}

class CreditLimitPolicy {
  const CreditLimitPolicy();

  CreditLimitDecision evaluate({
    required PartyBalance currentBalance,
    required Money additionalCredit,
    required Money creditLimit,
    required bool authorizedOverride,
  }) {
    if (additionalCredit.scaled < 0 || creditLimit.scaled < 0) {
      throw ArgumentError('Credit values cannot be negative.');
    }

    final currentExposure = currentBalance.signedScaled.isNegative
        ? currentBalance.absoluteAmount
        : Money.zero;
    final exposure = currentExposure + additionalCredit;
    final exceeded =
        creditLimit.scaled > 0 && exposure.compareTo(creditLimit) > 0;
    return CreditLimitDecision(
      allowed: !exceeded || authorizedOverride,
      exposure: exposure,
      limit: creditLimit,
      overrideRequired: exceeded,
    );
  }
}
