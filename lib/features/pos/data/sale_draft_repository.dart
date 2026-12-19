import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/branch_session_service.dart';
import '../../../core/database/database_transaction_runner.dart';
import '../../../core/database/scaled_money_store.dart';
import '../domain/sale_amounts.dart';
import '../domain/sale_draft.dart';

/// Persists an editable POS draft as a HELD invoice.
///
/// This is intentionally not a sale-posting service: it does not create tender
/// rows, deduct stock, post journals, or create a receivable. Those effects
/// belong to the coordinated sale-posting transaction once Agent 04/06 ports
/// are available.
class SaleDraftRepository {
  SaleDraftRepository({
    required DatabaseTransactionRunner transactionRunner,
  }) : _transactionRunner = transactionRunner;

  final DatabaseTransactionRunner _transactionRunner;
  static const _uuid = Uuid();
  static const _requestPath = '/pos/sales/held-drafts';

  Future<SavedSaleDraft> saveHeldDraft({
    required BranchSessionContext session,
    required SaleDraft draft,
    required String invoiceNo,
    required String requestId,
    String? shiftId,
  }) async {
    final normalizedInvoiceNo = invoiceNo.trim();
    final normalizedRequestId = requestId.trim();
    if (normalizedInvoiceNo.isEmpty || normalizedRequestId.isEmpty) {
      throw ArgumentError('Invoice number and request ID are required.');
    }
    if (draft.isEmpty) {
      throw StateError('An empty sale draft cannot be saved.');
    }
    if (draft.payments.isNotEmpty) {
      throw StateError(
        'Tender rows are not persisted for held drafts; add payments when the sale-posting workflow is available.',
      );
    }

    final totals = _calculateDraftTotals(draft);
    final invoiceId = _uuid.v4();
    final payload = _canonicalPayload(
      session: session,
      draft: draft,
      invoiceNo: normalizedInvoiceNo,
      shiftId: shiftId,
    );
    final payloadHash =
        sha256.convert(utf8.encode(jsonEncode(payload))).toString();
    final idempotencyKey =
        'pos-held:${session.branchId}:${session.userId}:$normalizedRequestId';

    return _transactionRunner.run<SavedSaleDraft>(
      session: session,
      action: 'SALE_DRAFT_SAVED',
      entityType: 'sales_invoices',
      // The entity ID is unknown until idempotency lookup completes. Keep the
      // immutable audit payload explicit instead of recording a phantom ID.
      requestId: normalizedRequestId,
      newData: {
        'invoice_no': normalizedInvoiceNo,
        'status': 'HELD',
        'line_count': draft.cart.lineCount,
        'currency_code': draft.currencyCode,
        'net_total_scaled': totals.netTotal,
      },
      operation: (txn) async {
        final previous = await txn.query(
          'idempotency_keys',
          where: 'key = ?',
          whereArgs: [idempotencyKey],
          limit: 1,
        );
        if (previous.isNotEmpty) {
          final row = previous.single;
          if (row['user_id'] != session.userId ||
              row['request_path'] != _requestPath ||
              row['request_hash'] != payloadHash) {
            throw StateError(
              'The request ID was already used with a different sale draft.',
            );
          }
          final response = row['response_body'] as String?;
          if (response == null || response.isEmpty) {
            throw StateError(
              'The previous draft request has no saved result.',
            );
          }
          final decoded = jsonDecode(response) as Map<String, dynamic>;
          return SavedSaleDraft(
            invoiceId: decoded['invoice_id'] as String,
            invoiceNo: decoded['invoice_no'] as String,
            wasAlreadySaved: true,
          );
        }

        final existingInvoice = await txn.query(
          'sales_invoices',
          columns: ['id'],
          where: 'invoice_no = ?',
          whereArgs: [normalizedInvoiceNo],
          limit: 1,
        );
        if (existingInvoice.isNotEmpty) {
          throw StateError('Invoice number is already in use.');
        }

        await txn.insert('sales_invoices', {
          'id': invoiceId,
          'branch_id': session.branchId,
          'invoice_no': normalizedInvoiceNo,
          'client_uuid': invoiceId,
          'shift_id': shiftId,
          'cashier_user_id': session.userId,
          'party_id': draft.customerId,
          'price_mode': 'RETAIL',
          'currency_code': draft.currencyCode,
          'exchange_rate': 1,
          'status': 'HELD',
          'subtotal': 0,
          'discount_amount': 0,
          'net_total': 0,
          'paid_total': 0,
          // Held drafts have no posted receivable until Agent 06 validates
          // and posts the sale. Do not manufacture a party-ledger balance.
          'remaining_alayh': 0,
          'change_given': 0,
          'notes': draft.notes,
        });

        await ScaledMoneyStore.write(
          txn,
          table: 'sales_invoices',
          primaryKey: {'id': invoiceId},
          column: 'subtotal',
          valueScaled: totals.subtotal,
          currencyCode: draft.currencyCode,
        );
        await ScaledMoneyStore.write(
          txn,
          table: 'sales_invoices',
          primaryKey: {'id': invoiceId},
          column: 'discount_amount',
          valueScaled: totals.discount,
          currencyCode: draft.currencyCode,
        );
        await ScaledMoneyStore.write(
          txn,
          table: 'sales_invoices',
          primaryKey: {'id': invoiceId},
          column: 'net_total',
          valueScaled: totals.netTotal,
          currencyCode: draft.currencyCode,
        );
        for (final field in const [
          'paid_total',
          'remaining_alayh',
          'change_given',
          'loyalty_discount',
        ]) {
          await ScaledMoneyStore.write(
            txn,
            table: 'sales_invoices',
            primaryKey: {'id': invoiceId},
            column: field,
            valueScaled: 0,
            currencyCode: draft.currencyCode,
          );
        }

        for (final line in draft.cart.lines) {
          final lineId = _uuid.v4();
          await txn.insert('sales_invoice_items', {
            'id': lineId,
            'invoice_id': invoiceId,
            'product_id': line.productId,
            'unit_id': line.unitId,
            'unit_name': line.unitName,
            'qty': _scaledDecimal(line.quantityScaled),
            'conversion_factor': _scaledDecimal(line.conversionFactorScaled),
            'base_qty': _scaledDecimal(line.baseQuantityScaled),
            'unit_price': 0,
            'unit_cost': 0,
            'line_discount': 0,
            'line_total': 0,
            'is_scale_weighed': 0,
            'scanned_barcode': line.scannedBarcode,
            'promo_discount': 0,
          });
          await ScaledMoneyStore.write(
            txn,
            table: 'sales_invoice_items',
            primaryKey: {'id': lineId},
            column: 'unit_price',
            valueScaled: line.unitPrice.scaled,
            currencyCode: draft.currencyCode,
          );
          await ScaledMoneyStore.write(
            txn,
            table: 'sales_invoice_items',
            primaryKey: {'id': lineId},
            column: 'unit_cost',
            valueScaled: line.unitCostSnapshot.scaled,
            currencyCode: draft.currencyCode,
          );
          await ScaledMoneyStore.write(
            txn,
            table: 'sales_invoice_items',
            primaryKey: {'id': lineId},
            column: 'line_discount',
            valueScaled: line.discount.scaled,
            currencyCode: draft.currencyCode,
          );
          await ScaledMoneyStore.write(
            txn,
            table: 'sales_invoice_items',
            primaryKey: {'id': lineId},
            column: 'line_total',
            valueScaled: line.net.scaled,
            currencyCode: draft.currencyCode,
          );
          await ScaledMoneyStore.write(
            txn,
            table: 'sales_invoice_items',
            primaryKey: {'id': lineId},
            column: 'promo_discount',
            valueScaled: 0,
            currencyCode: draft.currencyCode,
          );
        }

        final response = jsonEncode({
          'invoice_id': invoiceId,
          'invoice_no': normalizedInvoiceNo,
        });
        await txn.insert('idempotency_keys', {
          'key': idempotencyKey,
          'user_id': session.userId,
          'request_method': 'POST',
          'request_path': _requestPath,
          'request_hash': payloadHash,
          'response_status': 201,
          'response_body': response,
        });

        return SavedSaleDraft(
          invoiceId: invoiceId,
          invoiceNo: normalizedInvoiceNo,
          wasAlreadySaved: false,
        );
      },
    );
  }

  static _DraftTotals _calculateDraftTotals(SaleDraft draft) {
    var subtotal = SaleMoney.zero;
    var lineDiscounts = SaleMoney.zero;
    for (final line in draft.cart.lines) {
      subtotal += line.gross;
      lineDiscounts += line.discount;
    }
    final discount = lineDiscounts + draft.documentDiscount;
    final net = subtotal - discount;
    if (net.isNegative) {
      throw StateError('Draft total cannot be negative.');
    }
    return _DraftTotals(
      subtotal: subtotal.scaled,
      discount: discount.scaled,
      netTotal: net.scaled,
    );
  }

  static Map<String, Object?> _canonicalPayload({
    required BranchSessionContext session,
    required SaleDraft draft,
    required String invoiceNo,
    required String? shiftId,
  }) =>
      {
        'branch_id': session.branchId,
        'user_id': session.userId,
        'invoice_no': invoiceNo,
        'shift_id': shiftId,
        'currency_code': draft.currencyCode,
        'customer_id': draft.customerId,
        'document_discount_scaled': draft.documentDiscount.scaled,
        'notes': draft.notes,
        'lines': [
          for (final line in draft.cart.lines)
            {
              'product_id': line.productId,
              'unit_id': line.unitId,
              'unit_name': line.unitName,
              'quantity_scaled': line.quantityScaled,
              'conversion_factor_scaled': line.conversionFactorScaled,
              'unit_price_scaled': line.unitPrice.scaled,
              'unit_cost_scaled': line.unitCostSnapshot.scaled,
              'discount_scaled': line.discount.scaled,
              'barcode': line.scannedBarcode,
            },
        ],
      };

  static String _scaledDecimal(int value) {
    final sign = value < 0 ? '-' : '';
    final absoluteValue = value.abs();
    final whole = absoluteValue ~/ 10000;
    final fraction = (absoluteValue % 10000).toString().padLeft(4, '0');
    return '$sign$whole.$fraction';
  }
}

class SavedSaleDraft {
  const SavedSaleDraft({
    required this.invoiceId,
    required this.invoiceNo,
    required this.wasAlreadySaved,
  });

  final String invoiceId;
  final String invoiceNo;
  final bool wasAlreadySaved;
}

class _DraftTotals {
  const _DraftTotals({
    required this.subtotal,
    required this.discount,
    required this.netTotal,
  });

  final int subtotal;
  final int discount;
  final int netTotal;
}
