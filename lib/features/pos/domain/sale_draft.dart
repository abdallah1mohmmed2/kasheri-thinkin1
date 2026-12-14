import 'sale_amounts.dart';
import 'sale_cart.dart';
import 'sale_payment.dart';

/// An editable POS sale session. This is an in-memory domain draft only;
/// it does not claim that an invoice has been persisted or posted.
final class SaleDraft {
  static const Object _unchanged = Object();
  SaleDraft._({
    required this.cart,
    required this.currencyCode,
    required this.customerId,
    required this.documentDiscount,
    required this.payments,
    required this.notes,
  });

  factory SaleDraft({
    required String currencyCode,
    String? customerId,
  }) {
    final currency = currencyCode.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw const SaleDraftException('Currency code must contain 3 letters.');
    }
    return SaleDraft._(
      cart: SaleCart.empty(),
      currencyCode: currency,
      customerId: _normalizeOptional(customerId),
      documentDiscount: SaleMoney.zero,
      payments: const [],
      notes: null,
    );
  }

  final SaleCart cart;
  final String currencyCode;
  final String? customerId;
  final SaleMoney documentDiscount;
  final List<SalePayment> payments;
  final String? notes;

  bool get isEmpty => cart.isEmpty;

  SaleTotals get totals => cart.totals(
        documentDiscount: documentDiscount,
        payments: payments.map((payment) => payment.amount).toList(
              growable: false,
            ),
        hasCustomer: customerId != null,
      );

  SaleDraft addLine(SaleCartLine line) => _copy(cart: cart.add(line));

  SaleDraft updateLineQuantity(String identity, int quantityScaled) =>
      _copy(cart: cart.updateQuantity(identity, quantityScaled));

  SaleDraft removeLine(String identity) => _copy(cart: cart.remove(identity));

  SaleDraft clearCart() => _copy(
        cart: cart.clear(),
        documentDiscount: SaleMoney.zero,
        payments: const [],
      );

  SaleDraft setCustomer(String? value) =>
      _copy(customerId: _normalizeOptional(value));

  SaleDraft setDocumentDiscount(SaleMoney value) {
    if (value.isNegative) {
      throw const SaleDraftException('Document discount cannot be negative.');
    }
    final next = _copy(documentDiscount: value);
    // Validate the discount immediately when the cart already has lines.
    if (!next.cart.isEmpty) {
      next.totals;
    } else if (!value.isZero) {
      throw const SaleDraftException(
        'A document discount requires at least one sale line.',
      );
    }
    return next;
  }

  SaleDraft addPayment(SalePayment payment) {
    if (payment.currencyCode != currencyCode ||
        payment.exchangeRate != SaleMoney.fromScaled(SaleMoney.scale)) {
      throw const SaleDraftException(
        'Draft payments must use the invoice currency at a 1:1 rate until currency conversion is supplied by the shared finance contract.',
      );
    }
    final nextPayments = List<SalePayment>.of(payments)..add(payment);
    final next = _copy(payments: List.unmodifiable(nextPayments));
    if (!next.cart.isEmpty) {
      next.totals;
    }
    return next;
  }

  SaleDraft removePaymentAt(int index) {
    if (index < 0 || index >= payments.length) {
      throw RangeError.index(index, payments, 'index');
    }
    final nextPayments = List<SalePayment>.of(payments)..removeAt(index);
    return _copy(payments: List.unmodifiable(nextPayments));
  }

  SaleDraft setNotes(String? value) => _copy(notes: _normalizeOptional(value));

  SaleDraft _copy({
    SaleCart? cart,
    Object? customerId = _unchanged,
    SaleMoney? documentDiscount,
    List<SalePayment>? payments,
    Object? notes = _unchanged,
  }) =>
      SaleDraft._(
        cart: cart ?? this.cart,
        currencyCode: currencyCode,
        customerId: identical(customerId, _unchanged)
            ? this.customerId
            : customerId as String?,
        documentDiscount: documentDiscount ?? this.documentDiscount,
        payments: payments ?? this.payments,
        notes: identical(notes, _unchanged) ? this.notes : notes as String?,
      );

  static String? _normalizeOptional(String? value) {
    final normalized = value?.trim();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }
}

final class SaleDraftException implements Exception {
  const SaleDraftException(this.message);

  final String message;

  @override
  String toString() => message;
}
