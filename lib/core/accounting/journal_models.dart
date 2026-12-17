import 'money.dart';

enum JournalSide { debit, credit }

class JournalLineDraft {
  const JournalLineDraft({
    required this.accountId,
    required this.side,
    required this.amount,
    this.partyId,
    this.memo,
  });

  final String accountId;
  final JournalSide side;
  final Money amount;
  final String? partyId;
  final String? memo;
}

class JournalDraft {
  JournalDraft({
    required this.entryDate,
    required this.description,
    required List<JournalLineDraft> lines,
    this.branchId,
    this.sourceType,
    this.sourceId,
  }) : lines = List.unmodifiable(lines);

  final DateTime entryDate;
  final String description;
  final String? branchId;
  final String? sourceType;
  final String? sourceId;
  final List<JournalLineDraft> lines;
}

class JournalValidationException implements Exception {
  const JournalValidationException(this.message);

  final String message;

  @override
  String toString() => 'JournalValidationException: $message';
}
