import 'sale_amounts.dart';

/// Tender method accepted by schema v8's sales_payments table.
enum SalePaymentMethod {
  cash,
  wallet;

  String get databaseValue => switch (this) {
        SalePaymentMethod.cash => 'CASH',
        SalePaymentMethod.wallet => 'WALLET',
      };
}

/// Validated payment row data before it is persisted by the POS repository.
///
/// This class deliberately contains no SQLite dependency. The repository must
/// persist the validated fields using the shared database transaction.
final class SalePayment {
  SalePayment._({
    required this.method,
    required this.cashAccountId,
    required this.amount,
    required this.currencyCode,
    required this.exchangeRate,
    required this.walletReceiptNumber,
  });

  factory SalePayment({
    required SalePaymentMethod method,
    required String cashAccountId,
    required SaleMoney amount,
    required String currencyCode,
    required SaleMoney exchangeRate,
    String? walletReceiptNumber,
  }) {
    final accountId = cashAccountId.trim();
    if (accountId.isEmpty) {
      throw const SalePaymentException(
        'A cash account is required for every payment.',
      );
    }
    if (amount.scaled <= 0) {
      throw const SalePaymentException('Payment amount must be positive.');
    }
    if (exchangeRate.scaled <= 0) {
      throw const SalePaymentException('Exchange rate must be positive.');
    }

    final currency = currencyCode.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw const SalePaymentException('Currency code must contain 3 letters.');
    }

    final receipt = walletReceiptNumber?.trim();
    if (method == SalePaymentMethod.wallet) {
      if (receipt == null || receipt.length < 6) {
        throw const SalePaymentException(
          'Wallet payments require a receipt number of at least 6 characters.',
        );
      }
    } else if (receipt != null && receipt.isNotEmpty) {
      throw const SalePaymentException(
        'A wallet receipt number is only valid for wallet payments.',
      );
    }

    return SalePayment._(
      method: method,
      cashAccountId: accountId,
      amount: amount,
      currencyCode: currency,
      exchangeRate: exchangeRate,
      walletReceiptNumber: method == SalePaymentMethod.wallet ? receipt : null,
    );
  }

  final SalePaymentMethod method;
  final String cashAccountId;
  final SaleMoney amount;
  final String currencyCode;
  final SaleMoney exchangeRate;
  final String? walletReceiptNumber;

  /// The amount in invoice currency is calculated by the domain caller using
  /// the configured currency conversion/rounding policy. This value is the
  /// exact amount entered in the payment's own currency.
  Map<String, Object?> toDatabaseValues({required String invoiceId}) => {
        'invoice_id': invoiceId,
        'method': method.databaseValue,
        'cash_account_id': cashAccountId,
        'amount': amount.scaled,
        'currency_code': currencyCode,
        'exchange_rate': exchangeRate.scaled,
        'wallet_receipt_no': walletReceiptNumber,
      };
}

final class SalePaymentException implements Exception {
  const SalePaymentException(this.message);

  final String message;

  @override
  String toString() => message;
}
