import '../domain/report_models.dart';
import '../domain/report_row.dart';
import 'sqlite_report_queries.dart';

/// Projects query records into the exact columns declared by a report.
///
/// This is a structural mapping only: it does not calculate totals, derive
/// balances, convert currencies, format money, or round quantities.
class ReportRowMapper {
  const ReportRowMapper();

  List<ReportRow> mapRecords({
    required ReportDefinition definition,
    required Iterable<ReportRecord> records,
  }) {
    return List<ReportRow>.unmodifiable(records.map((record) {
      final values = <String, Object?>{};
      for (final column in definition.columns) {
        if (!record.values.containsKey(column.key)) {
          throw StateError(
            'Report ${definition.id} is missing source column: ${column.key}',
          );
        }
        values[column.key] = record[column.key];
      }
      return ReportRow(definitionId: definition.id, values: values);
    }));
  }
}
