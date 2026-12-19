import 'package:flutter/material.dart';

import '../application/catalog_service.dart';
import '../domain/catalog_models.dart';

class CatalogProductDialog extends StatefulWidget {
  const CatalogProductDialog({
    required this.service,
    required this.categories,
    this.product,
  });

  final CatalogService service;
  final List<CatalogCategory> categories;
  final CatalogProduct? product;

  @override
  State<CatalogProductDialog> createState() => _CatalogProductDialogState();
}

class _CatalogProductDialogState extends State<CatalogProductDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _unit;
  late final TextEditingController _barcode;
  late final TextEditingController _plu;
  String? _categoryId;
  List<String> _currencyCodes = [];
  String? _pricingCurrencyCode;
  bool _scale = false;
  bool _expiry = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _code = TextEditingController(text: p?.code ?? '');
    _name = TextEditingController(text: p?.name ?? '');
    _unit = TextEditingController(text: p?.baseUnitName ?? 'حبة');
    _barcode = TextEditingController();
    _plu = TextEditingController(text: p?.scalePluCode ?? '');
    _categoryId = p?.categoryId;
    _pricingCurrencyCode = p?.pricingCurrencyCode;
    _loadCurrencies();
    _scale = p?.isScaleItem ?? false;
    _expiry = p?.trackExpiry ?? false;
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _unit.dispose();
    _barcode.dispose();
    _plu.dispose();
    super.dispose();
  }

  Future<void> _loadCurrencies() async {
    try {
      final codes = await widget.service.listActiveCurrencyCodes();
      if (!mounted) return;
      setState(() {
        _currencyCodes = [...codes];
        final current = _pricingCurrencyCode;
        if (current != null && !_currencyCodes.contains(current)) {
          _currencyCodes.add(current);
        }
        if (_pricingCurrencyCode == null ||
            !_currencyCodes.contains(_pricingCurrencyCode)) {
          _pricingCurrencyCode = _currencyCodes.contains('YER')
              ? 'YER'
              : (_currencyCodes.isEmpty ? null : _currencyCodes.first);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _currencyCodes = []);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final old = widget.product;
      final product = CatalogProduct(
        id: old?.id,
        branchId: old?.branchId ?? widget.service.branchId,
        code: _code.text,
        name: _name.text,
        categoryId: _categoryId,
        isScaleItem: _scale,
        scalePluCode: _scale ? _plu.text.trim() : null,
        baseUnitName: _unit.text,
        trackExpiry: _expiry,
        pricingCurrencyCode: _pricingCurrencyCode,
        isActive: old?.isActive ?? true,
      );
      if (old == null) {
        await widget.service.createProduct(product, baseBarcode: _barcode.text);
      } else {
        await widget.service.updateProduct(product);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.product == null ? 'إضافة صنف' : 'تعديل الصنف'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _code,
                  decoration: const InputDecoration(labelText: 'كود الصنف'),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'أدخل الكود' : null,
                ),
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'اسم الصنف'),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'أدخل الاسم' : null,
                ),
                DropdownButtonFormField<String?>(
                  value: _categoryId,
                  decoration: const InputDecoration(labelText: 'التصنيف'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('بدون تصنيف'),
                    ),
                    ...widget.categories.map(
                      (category) => DropdownMenuItem<String?>(
                        value: category.id,
                        child: Text(category.name),
                      ),
                    ),
                  ],
                  onChanged: (value) => setState(() => _categoryId = value),
                ),
                if (_currencyCodes.isNotEmpty)
                  DropdownButtonFormField<String>(
                    value: _pricingCurrencyCode,
                    decoration: const InputDecoration(
                      labelText: 'عملة التسعير',
                      helperText: 'تُورّث هذه العملة إلى أسعار وحدات الصنف',
                    ),
                    items: _currencyCodes
                        .map((code) => DropdownMenuItem(
                              value: code,
                              child: Text(code),
                            ))
                        .toList(growable: false),
                    onChanged: (value) =>
                        setState(() => _pricingCurrencyCode = value),
                  ),
                TextFormField(
                  controller: _unit,
                  readOnly: widget.product != null,
                  decoration: const InputDecoration(
                    labelText: 'الوحدة الأساسية',
                    helperText: 'لتغييرها استخدم إدارة الوحدات والباركود',
                  ),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'أدخل الوحدة' : null,
                ),
                if (widget.product == null)
                  TextFormField(
                    controller: _barcode,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'باركود الوحدة الأساسية (اختياري)',
                    ),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('صنف موزون بالميزان'),
                  value: _scale,
                  onChanged: (v) => setState(() => _scale = v),
                ),
                if (_scale)
                  TextFormField(
                    controller: _plu,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'رمز PLU (4 أرقام)',
                    ),
                    validator: (v) =>
                        _scale && (v == null || !RegExp(r'^\d{4}$').hasMatch(v))
                            ? 'أدخل أربعة أرقام'
                            : null,
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تتبع الصلاحية والتشغيلة في المخزون'),
                  value: _expiry,
                  onChanged: (v) => setState(() => _expiry = v),
                ),
                const Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'تُدخل أسعار البيع والشراء لكل وحدة من شاشة الوحدات والباركود، وتُحفظ بدقة أربع منازل عشرية.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('حفظ'),
        ),
      ],
    );
  }
}
