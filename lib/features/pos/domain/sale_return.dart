import 'sale_amounts.dart';

/// A return draft always references the exact original invoice line.
/// Schema v8 currently lacks this reference in sales_return_items, so this
/// domain contract must not be persisted until Agent 01 coordinates migration.
final class SaleReturnLine {
  SaleReturnLine({
    required this.originalInvoiceLineId,
    required this.productId,
    required this.soldQuantityScaled,
    required this.previouslyReturnedQuantityScaled,
    required this.requestedQuantityScaled,
    required this.originalLineNetTotal,
    required this.previouslyRefundedTotal,
    required this.restock,
  }) {
    if (originalInvoiceLineId.trim().isEmpty || productId.trim().isEmpty) {
      throw const SaleReturnException(
        'Original invoice line and product are required.',
      );
    }
    if (soldQuantityScaled <= 0 ||
        previouslyReturnedQuantityScaled < 0 ||
        requestedQuantityScaled <= 0 ||
        previouslyReturnedQuantityScaled > soldQuantityScaled) {
      throw const SaleReturnException('Invalid sold or returned quantity.');
    }
    if (requestedQuantityScaled >
        soldQuantityScaled - previouslyReturnedQuantityScaled) {
      throw const SaleReturnException(
        'Return quantity exceeds the unreturned quantity.',
      );
    }
    if (originalLineNetTotal.isNegative || previouslyRefundedTotal.isNegative) {
      throw const SaleReturnException('Return amounts cannot be negative.');
    }
    if (previouslyRefundedTotal > originalLineNetTotal) {
      throw const SaleReturnException(
        'Previous refunds exceed the original line total.',
      );
    }
    final expectedPreviousRefund = originalLineNetTotal.multiplyByRatio(
      previouslyReturnedQuantityScaled,
      soldQuantityScaled,
    );
    if (previouslyRefundedTotal != expectedPreviousRefund) {
      throw const SaleReturnException(
        'Previous refunded amount does not match the original sale-line allocation.',
      );
    }
  }

  final String originalInvoiceLineId;
  final String productId;
  final int soldQuantityScaled;
  final int previouslyReturnedQuantityScaled;
  final int requestedQuantityScaled;
  final SaleMoney originalLineNetTotal;
  final SaleMoney previouslyRefundedTotal;
  final bool restock;

  int get cumulativeReturnedQuantityScaled =>
      previouslyReturnedQuantityScaled + requestedQuantityScaled;

  /// Difference-of-cumulative-rounding prevents repeated partial returns from
  /// losing or creating money through independent per-return rounding.
  SaleMoney get refundAmount {
    final cumulativeRefund = originalLineNetTotal.multiplyByRatio(
      cumulativeReturnedQuantityScaled,
      soldQuantityScaled,
    );
    final amount = cumulativeRefund - previouslyRefundedTotal;
    if (amount.isNegative) {
      throw const SaleReturnException('Calculated refund is negative.');
    }
    return amount;
  }
}

final class SaleReturnDraft {
  SaleReturnDraft(List<SaleReturnLine> lines)
      : lines = List.unmodifiable(lines) {
    if (lines.isEmpty) {
      throw const SaleReturnException('A return must contain at least one line.');
    }
    final ids = lines.map((line) => line.originalInvoiceLineId).toSet();
    if (ids.length != lines.length) {
      throw const SaleReturnException(
        'An original invoice line can appear only once in a return draft.',
      );
    }
  }

  final List<SaleReturnLine> lines;

  SaleMoney get total => lines.fold(
        SaleMoney.zero,
        (sum, line) => sum + line.refundAmount,
      );
}

final class SaleReturnException implements Exception {
  const SaleReturnException(this.message);

  final String message;

  @override
  String toString() => message;
}
