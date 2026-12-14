import 'package:flutter/material.dart';

import '../domain/sale_amounts.dart';
import '../domain/sale_cart.dart';
import '../domain/sale_draft.dart';

/// A catalog result supplied by the owning catalog feature.
/// The POS screen does not invent product prices or query a parallel catalog.
final class PosProductOption {
  const PosProductOption({
    required this.name,
    required this.line,
  });

  final String name;
  final SaleCartLine line;
}

typedef PosProductSearch = Future<List<PosProductOption>> Function(String query);

/// Editable POS front end backed by the immutable sale-session domain.
///
/// This screen deliberately stops at an in-memory draft. Final invoice
/// persistence, tender posting, inventory deduction, and receipt printing
/// belong to the shared transaction/feature contracts and are not simulated.
class SaleScreen extends StatefulWidget {
  const SaleScreen({
    required this.searchProducts,
    this.currencyCode = 'YER',
    super.key,
  });

  final PosProductSearch searchProducts;
  final String currencyCode;

  @override
  State<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends State<SaleScreen> {
  late SaleDraft _draft;
  final _searchController = TextEditingController();
  final _customerController = TextEditingController();
  final _discountController = TextEditingController(text: '0');
  List<PosProductOption> _results = const [];
  bool _searching = false;
  String? _searchError;
  String? _editError;

  @override
  void initState() {
    super.initState();
    _draft = SaleDraft(currencyCode: widget.currencyCode);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _customerController.dispose();
    _discountController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) {
      setState(() {
        _results = const [];
        _searchError = 'أدخل اسم الصنف أو الباركود للبحث.';
      });
      return;
    }

    setState(() {
      _searching = true;
      _searchError = null;
      _results = const [];
    });
    try {
      final results = await widget.searchProducts(query);
      if (!mounted) return;
      setState(() {
        _results = results;
        _searchError = results.isEmpty ? 'لا توجد أصناف مطابقة.' : null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searchError = 'تعذر البحث عن الأصناف. تحقق من مصدر الكتالوج.';
      });
    } finally {
      if (mounted) {
        setState(() => _searching = false);
      }
    }
  }

  void _addProduct(PosProductOption product) {
    setState(() {
      try {
        _draft = _draft.addLine(product.line);
        _editError = null;
      } on Object catch (error) {
        _editError = error.toString();
      }
    });
  }

  void _setCustomer(String value) {
    setState(() {
      _draft = _draft.setCustomer(value);
    });
  }

  void _applyDiscount() {
    try {
      final discount = SaleMoney.parse(_discountController.text);
      setState(() {
        _draft = _draft.setDocumentDiscount(discount);
        _editError = null;
      });
    } on Object catch (error) {
      setState(() => _editError = error.toString());
    }
  }

  void _changeQuantity(SaleCartLine line, int delta) {
    final nextQuantity = line.quantityScaled + delta * SaleMoney.scale;
    setState(() {
      try {
        if (nextQuantity <= 0) {
          _draft = _draft.removeLine(line.identity);
        } else {
          _draft = _draft.updateLineQuantity(line.identity, nextQuantity);
        }
        _editError = null;
      } on Object catch (error) {
        _editError = error.toString();
      }
    });
  }

  SaleMoney get _grossTotal {
    var total = SaleMoney.zero;
    for (final line in _draft.cart.lines) {
      total += line.gross;
    }
    return total;
  }

  SaleMoney get _lineDiscounts {
    var total = SaleMoney.zero;
    for (final line in _draft.cart.lines) {
      total += line.discount;
    }
    return total;
  }

  SaleMoney get _draftTotal =>
      _grossTotal - _lineDiscounts - _draft.documentDiscount;

  String _money(SaleMoney value) =>
      '${value.toDecimalString()} ${_draft.currencyCode}';

  @override
  Widget build(BuildContext context) {
    final lines = _draft.cart.lines;
    return Scaffold(
      appBar: AppBar(
        title: const Text('نقطة البيع'),
        actions: [
          IconButton(
            tooltip: 'مسح المسودة',
            onPressed: lines.isEmpty
                ? null
                : () {
                    setState(() {
                      _draft = _draft.clearCart();
                      _discountController.text = '0';
                      _editError = null;
                    });
                  },
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 850;
            final content = _buildContent();
            if (!wide) return content;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 3, child: content),
                SizedBox(
                  width: 340,
                  child: _buildSummary(),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildContent() {
    final lines = _draft.cart.lines;
    return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _customerController,
            decoration: const InputDecoration(
              labelText: 'رقم/معرّف العميل (اختياري أثناء المسودة)',
              prefixIcon: Icon(Icons.person_outline),
              border: OutlineInputBorder(),
            ),
            onChanged: _setCustomer,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(),
                  decoration: const InputDecoration(
                    labelText: 'اسم الصنف أو الباركود',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _searching ? null : _search,
                child: _searching
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('بحث'),
              ),
            ],
          ),
          if (_searchError != null) ...[
            const SizedBox(height: 8),
            Text(
              _searchError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (_results.isNotEmpty) ...[
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  for (final product in _results)
                    ListTile(
                      title: Text(product.name),
                      subtitle: Text(
                        '${_money(product.line.unitPrice)} / ${product.line.unitName}',
                      ),
                      trailing: const Icon(Icons.add_circle_outline),
                      onTap: () => _addProduct(product),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'بنود الفاتورة (${lines.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (lines.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('ابحث عن صنف لإضافته إلى السلة.')),
              ),
            )
          else
            Card(
              child: Column(
                children: [
                  for (final line in lines)
                    ListTile(
                      title: Text(line.productId),
                      subtitle: Text(
                        '${SaleMoney.fromScaled(line.quantityScaled).toDecimalString()} ${line.unitName} × ${_money(line.unitPrice)}',
                      ),
                      leading: IconButton(
                        tooltip: 'تقليل الكمية',
                        onPressed: () => _changeQuantity(line, -1),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_money(line.net)),
                          IconButton(
                            tooltip: 'زيادة الكمية',
                            onPressed: () => _changeQuantity(line, 1),
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _discountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'خصم الفاتورة',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _applyDiscount(),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: _applyDiscount,
              child: const Text('تطبيق الخصم'),
            ),
          ),
          if (_editError != null)
            Text(
              _editError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 16),
          _buildSummary(),
        ],
      );
  }

  Widget _buildSummary() => Card(
        margin: const EdgeInsets.all(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _summaryRow('الإجمالي قبل الخصم', _money(_grossTotal)),
              _summaryRow('خصومات البنود', _money(_lineDiscounts)),
              _summaryRow('خصم الفاتورة', _money(_draft.documentDiscount)),
              const Divider(),
              _summaryRow('إجمالي المسودة', _money(_draftTotal), strong: true),
              const SizedBox(height: 8),
              const Text(
                'لم تُحفظ الفاتورة ولم تُسجّل دفعات أو حركة مخزون. الاعتماد النهائي ينتظر ربط المعاملة المشتركة.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
          ),
        ),
      );

  Widget _summaryRow(String label, String value, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontWeight: strong ? FontWeight.bold : null),
              ),
            ),
            Text(
              value,
              style: TextStyle(fontWeight: strong ? FontWeight.bold : null),
            ),
          ],
        ),
      );
}
