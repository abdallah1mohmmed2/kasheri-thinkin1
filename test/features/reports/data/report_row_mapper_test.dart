import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/features/reports/data/report_row_mapper.dart';
import 'package:supermarket_erp/features/reports/data/sqlite_report_queries.dart';
import 'package:supermarket_erp/features/reports/domain/report_models.dart';
import 'package:supermarket_erp/features/reports/domain/report_row.dart';

void main() {
  const mapper = ReportRowMapper();

  test('projects declared columns and preserves source values', () {
    final definition = ReportDefinition(
      id: 'sales',
      title: 'تقرير المبيعات',
      columns: const [
        ReportColumn(key: 'invoice_no', label: 'رقم الفاتورة'),
        ReportColumn(
          key: 'line_count',
          label: 'عدد البنود',
          kind: ReportColumnKind.quantity,
        ),
        ReportColumn(key: 'currency_code', label: 'العملة'),
        ReportColumn(
          key: 'amount_scaled',
          label: 'الإجمالي',
          kind: ReportColumnKind.money,
        ),
      ],
    );
    final source = ReportRecord({
      'invoice_no': 'S-1',
      'line_count': 3,
      'currency_code': 'YER',
      'amount_scaled': 123456,
      'internal_id': 'not-for-display',
    });

    final rows = mapper.mapRecords(
      definition: definition,
      records: [source],
    );

    expect(rows, hasLength(1));
    expect(rows.single.definitionId, 'sales');
    expect(
      rows.single.values,
      {
        'invoice_no': 'S-1',
        'line_count': 3,
        'currency_code': 'YER',
        'amount_scaled': 123456,
      },
    );
    expect(rows.single['amount_scaled'], 123456);
    expect(rows.single.values.containsKey('internal_id'), isFalse);
    expect(
      () => rows.single.values['invoice_no'] = 'changed',
      throwsUnsupportedError,
    );
  });

  test('preserves explicit nulls and rejects absent source columns', () {
    final definition = ReportDefinition(
      id: 'returns',
      title: 'تقرير المرتجعات',
      columns: const [ReportColumn(key: 'party_name', label: 'الطرف')],
    );
    final row = mapper.mapRecords(
      definition: definition,
      records: [
        ReportRecord({'party_name': null})
      ],
    ).single;
    expect(row['party_name'], isNull);

    expect(
      () => mapper.mapRecords(
        definition: definition,
        records: [
          ReportRecord({'party_id': 'party-1'})
        ],
      ),
      throwsStateError,
    );
  });

  test('returns an immutable empty result for no records', () {
    final definition = ReportDefinition(
      id: 'empty',
      title: 'فارغ',
      columns: const [ReportColumn(key: 'id', label: 'المعرف')],
    );
    final rows = mapper.mapRecords(definition: definition, records: []);
    expect(rows, isEmpty);
    expect(
      () => rows.add(ReportRow(definitionId: 'empty', values: {'id': 1})),
      throwsUnsupportedError,
    );
    expect(
      () => rows[0] = ReportRow(definitionId: 'empty', values: {'id': 2}),
      throwsUnsupportedError,
    );
  });
}
