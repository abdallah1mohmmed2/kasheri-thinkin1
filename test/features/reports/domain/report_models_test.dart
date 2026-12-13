import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/features/reports/domain/report_models.dart';

void main() {
  group('ReportDateRange', () {
    test('includes both calendar boundaries and ignores time', () {
      final range = ReportDateRange(
        from: DateTime(2026, 12, 1, 23, 59),
        through: DateTime(2026, 12, 3, 0, 1),
      );

      expect(range.contains(DateTime(2026, 12, 1)), isTrue);
      expect(range.contains(DateTime(2026, 12, 3, 23, 59)), isTrue);
      expect(range.contains(DateTime(2026, 11, 30, 23, 59)), isFalse);
      expect(range.contains(DateTime(2026, 12, 4)), isFalse);
    });

    test('rejects a reversed range', () {
      expect(
        () => ReportDateRange(
          from: DateTime(2026, 12, 4),
          through: DateTime(2026, 12, 3),
        ),
        throwsArgumentError,
      );
    });
  });

  group('ReportAmount', () {
    test('formats scaled integers at configured precision', () {
      expect(
        const ReportAmount(
          scaled: 123456,
          currencyCode: 'YER',
          fractionDigits: 2,
        ).formatted,
        '12.35',
      );
      expect(
        const ReportAmount(
          scaled: 123456,
          currencyCode: 'YER',
          fractionDigits: 4,
        ).formatted,
        '12.3456',
      );
      expect(
        const ReportAmount(
          scaled: 123456,
          currencyCode: 'YER',
          fractionDigits: 0,
        ).formatted,
        '12',
      );
    });

    test('rounds half away from zero and avoids negative zero', () {
      expect(
        const ReportAmount(
          scaled: 12500,
          currencyCode: 'YER',
          fractionDigits: 0,
        ).formatted,
        '1',
      );
      expect(
        const ReportAmount(
          scaled: -5000,
          currencyCode: 'YER',
          fractionDigits: 0,
        ).formatted,
        '-1',
      );
      expect(
        const ReportAmount(
          scaled: -1,
          currencyCode: 'YER',
          fractionDigits: 0,
        ).formatted,
        '0',
      );
    });

    test('handles signed 64-bit magnitude without integer overflow', () {
      expect(
        const ReportAmount(
          scaled: -9223372036854775808,
          currencyCode: 'YER',
          fractionDigits: 4,
        ).formatted,
        '-922337203685477.5808',
      );
    });
  });

  group('ReportPartyBalance', () {
    ReportAmount amount(int scaled) => ReportAmount(
          scaled: scaled,
          currencyCode: 'YER',
          fractionDigits: 2,
        );

    test('uses approved Arabic party-balance wording', () {
      expect(
        const ReportPartyBalance(125000).label(amount),
        'متبقي له 12.50',
      );
      expect(
        const ReportPartyBalance(-125000).label(amount),
        'متبقي عليه 12.50',
      );
      expect(
        const ReportPartyBalance(0).label(amount),
        'مسدَّد (0.00)',
      );
    });
  });

  group('ReportDefinition', () {
    test('keeps columns immutable and rejects duplicate keys', () {
      final columns = [
        const ReportColumn(
          key: 'date',
          label: 'التاريخ',
          kind: ReportColumnKind.date,
        ),
      ];
      final definition = ReportDefinition(
        id: 'sales',
        title: 'تقرير المبيعات',
        columns: columns,
      );
      columns.clear();

      expect(definition.columns, hasLength(1));
      expect(
        () => ReportDefinition(
          id: 'sales',
          title: 'تقرير المبيعات',
          columns: const [
            ReportColumn(key: 'total', label: 'الإجمالي'),
            ReportColumn(key: 'total', label: 'الإجمالي'),
          ],
        ),
        throwsArgumentError,
      );
    });
  });
}
