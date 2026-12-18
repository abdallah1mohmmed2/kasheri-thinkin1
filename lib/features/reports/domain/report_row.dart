/// Immutable presentation row projected from an authoritative report record.
///
/// Values are preserved as supplied. This model performs no arithmetic,
/// currency conversion, quantity rounding, or accounting interpretation.
class ReportRow {
  ReportRow({required this.definitionId, required Map<String, Object?> values})
      : values = Map<String, Object?>.unmodifiable(values) {
    if (definitionId.trim().isEmpty) {
      throw ArgumentError.value(definitionId, 'definitionId');
    }
  }

  final String definitionId;
  final Map<String, Object?> values;

  Object? operator [](String key) => values[key];
}
