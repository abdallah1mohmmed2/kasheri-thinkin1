import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/core/accounting/journal_models.dart';
import 'package:supermarket_erp/core/accounting/journal_validator.dart';
import 'package:supermarket_erp/core/accounting/money.dart';

void main() {
  final validator = JournalDraftValidator();

  JournalDraft draft(List<JournalLineDraft> lines) => JournalDraft(
        entryDate: DateTime.utc(2026, 1, 1),
        description: 'Test',
        lines: lines,
      );

  test('accepts balanced journals with multiple lines', () {
    final result = validator.validate(draft([
      JournalLineDraft(
        accountId: 'cash',
        side: JournalSide.debit,
        amount: Money.parse('10.2500'),
      ),
      JournalLineDraft(
        accountId: 'receivables',
        side: JournalSide.debit,
        amount: Money.parse('2.0000'),
      ),
      JournalLineDraft(
        accountId: 'revenue',
        side: JournalSide.credit,
        amount: Money.parse('12.2500'),
      ),
    ]));

    expect(result.isBalanced, isTrue);
    expect(result.debit.scaled, 122500);
    expect(result.credit.scaled, 122500);
  });

  test('rejects unbalanced journals', () {
    expect(
      () => validator.validate(draft([
        JournalLineDraft(
          accountId: 'cash',
          side: JournalSide.debit,
          amount: Money.parse('10'),
        ),
        JournalLineDraft(
          accountId: 'revenue',
          side: JournalSide.credit,
          amount: Money.parse('9.99'),
        ),
      ])),
      throwsA(isA<JournalValidationException>()),
    );
  });

  test('rejects one-line and zero-value journals', () {
    expect(
      () => validator.validate(draft([
        JournalLineDraft(
          accountId: 'cash',
          side: JournalSide.debit,
          amount: Money.parse('1'),
        ),
      ])),
      throwsA(isA<JournalValidationException>()),
    );

    expect(
      () => validator.validate(draft([
        JournalLineDraft(
          accountId: 'cash',
          side: JournalSide.debit,
          amount: Money.zero,
        ),
        JournalLineDraft(
          accountId: 'revenue',
          side: JournalSide.credit,
          amount: Money.zero,
        ),
      ])),
      throwsA(isA<JournalValidationException>()),
    );
  });
}
