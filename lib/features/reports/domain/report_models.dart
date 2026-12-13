/// Shared, data-source-neutral report primitives.
///
/// Report queries must supply already-authoritative values from their owning
/// feature repositories. This layer never recalculates accounting totals.
library;

const int reportMoneyScale = 10000;

enum ReportColumnKind { text, date, quantity, money }

enum ReportPartyBalanceStatus {
  settled,
  remainingForParty,
  remainingFromParty,
}

/// Inclusive calendar-date filter. Time components are intentionally ignored.
class ReportDateRange {
  ReportDateRange({required DateTime from, required DateTime through})
      : from = DateTime(from.year, from.month, from.day),
        through = DateTime(through.year, through.month, through.day) {
    if (this.from.isAfter(this.through)) {
      throw ArgumentError.value(
        through,
        'through',
        'End date must not be earlier than start date.',
      );
    }
  }

  final DateTime from;
  final DateTime through;

  bool contains(DateTime value) {
    final date = DateTime(value.year, value.month, value.day);
    return !date.isBefore(from) && !date.isAfter(through);
  }
}

/// Display-only projection of an exact scale-10000 monetary integer.
///
/// Arithmetic and source-of-truth totals remain in the owning domain. This
/// type only applies the explicitly supplied display precision.
class ReportAmount {
  const ReportAmount({
    required this.scaled,
    required this.currencyCode,
    required this.fractionDigits,
  })  : assert(currencyCode.length == 3),
        assert(fractionDigits >= 0 && fractionDigits <= 4);

  final int scaled;
  final String currencyCode;
  final int fractionDigits;

  String get formatted {
    final divisor = BigInt.from(_powerOfTen(4 - fractionDigits));
    final magnitude = BigInt.from(scaled).abs();
    var rounded = magnitude ~/ divisor;
    final remainder = magnitude % divisor;
    if (remainder * BigInt.two >= divisor) {
      rounded += BigInt.one;
    }

    final sign = scaled < 0 && rounded != BigInt.zero ? '-' : '';
    if (fractionDigits == 0) return '$sign$rounded';

    final base = BigInt.from(_powerOfTen(fractionDigits));
    final whole = rounded ~/ base;
    final fraction = (rounded % base).toString().padLeft(
          fractionDigits,
          '0',
        );
    return '$sign$whole.$fraction';
  }

  static int _powerOfTen(int power) {
    var result = 1;
    for (var i = 0; i < power; i++) {
      result *= 10;
    }
    return result;
  }
}

/// User-facing balance wording; internal journal terminology is not exposed.
class ReportPartyBalance {
  const ReportPartyBalance(this.signedScaled);

  final int signedScaled;

  ReportPartyBalanceStatus get status {
    if (signedScaled == 0) return ReportPartyBalanceStatus.settled;
    return signedScaled > 0
        ? ReportPartyBalanceStatus.remainingForParty
        : ReportPartyBalanceStatus.remainingFromParty;
  }

  String label(ReportAmount Function(int scaled) amountFactory) {
    final signedAmount = amountFactory(signedScaled).formatted;
    final amount = signedAmount.startsWith('-')
        ? signedAmount.substring(1)
        : signedAmount;
    switch (status) {
      case ReportPartyBalanceStatus.settled:
        return 'مسدَّد (${amountFactory(0).formatted})';
      case ReportPartyBalanceStatus.remainingForParty:
        return 'متبقي له $amount';
      case ReportPartyBalanceStatus.remainingFromParty:
        return 'متبقي عليه $amount';
    }
  }
}

class ReportColumn {
  const ReportColumn({
    required this.key,
    required this.label,
    this.kind = ReportColumnKind.text,
  });

  final String key;
  final String label;
  final ReportColumnKind kind;
}

/// Immutable report metadata. Querying and persistence belong to feature
/// repositories, not to this presentation contract.
class ReportDefinition {
  ReportDefinition({
    required this.id,
    required this.title,
    required List<ReportColumn> columns,
  }) : columns = List.unmodifiable(columns) {
    if (id.trim().isEmpty || title.trim().isEmpty) {
      throw ArgumentError('Report id and title are required.');
    }
    if (this.columns.isEmpty) {
      throw ArgumentError('A report must define at least one column.');
    }
    final keys = this.columns.map((column) => column.key).toSet();
    if (keys.length != this.columns.length ||
        this.columns.any((column) => column.key.trim().isEmpty)) {
      throw ArgumentError('Report column keys must be non-empty and unique.');
    }
  }

  final String id;
  final String title;
  final List<ReportColumn> columns;
}
