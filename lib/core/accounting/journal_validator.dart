import 'journal_models.dart';
import 'money.dart';

class JournalTotals {
  const JournalTotals({
    required this.debit,
    required this.credit,
  });

  final Money debit;
  final Money credit;

  bool get isBalanced => debit == credit;
}

class JournalDraftValidator {
  const JournalDraftValidator();

  JournalTotals validate(JournalDraft draft) {
    if (draft.lines.length < 2) {
      throw const JournalValidationException(
        'A journal must contain at least two lines.',
      );
    }

    var debit = Money.zero;
    var credit = Money.zero;
    for (final line in draft.lines) {
      if (line.accountId.trim().isEmpty) {
        throw const JournalValidationException('Account is required.');
      }
      if (line.amount.scaled <= 0) {
        throw const JournalValidationException(
          'Every journal line must have a positive amount.',
        );
      }
      if (line.side == JournalSide.debit) {
        debit += line.amount;
      } else {
        credit += line.amount;
      }
    }

    final totals = JournalTotals(debit: debit, credit: credit);
    if (!totals.isBalanced) {
      throw const JournalValidationException(
        'Journal totals do not balance.',
      );
    }
    return totals;
  }
}
