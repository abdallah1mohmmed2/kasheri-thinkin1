import 'package:flutter/material.dart';

import '../application/catalog_service.dart';
import '../domain/catalog_models.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({
    required this.service,
    super.key,
  });

  final CatalogService service;

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final _searchController = TextEditingController();
  List<CatalogProduct> _products = [];
  List<CatalogCategory> _categories = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.service.searchProducts(_searchController.text),
        widget.service.listCategories(),
      ]);
      if (!mounted) return;
      setState(() {
        _products = results[0] as List<CatalogProduct>;
        _categories = results[1] as List<CatalogCategory>;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _editProduct([CatalogProduct? product]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ProductDialog(
        service: widget.service,
        categories: _categories,
        product: product,
      ),
    );
    if (saved == true) _load();
  }

  Future<void> _manageCategories() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _CategoryDialog(service: widget.service),
    );
    _load();
  }

  Future<void> _manageUnits(CatalogProduct product) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _UnitDialog(service: widget.service, product: product),
    );
    _load();
  }

  Future<void> _toggleProduct(CatalogProduct product) async {
    try {
      await widget.service.setProductActive(product.id, !product.isActive);
      await _load();
    } catch (error) {
      _showError(error);
    }
  }

  void _showError(Object error) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.toString())),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة الأصناف'),
        actions: [
          IconButton(
            tooltip: 'إدارة التصنيفات',
            onPressed: _manageCategories,
            icon: const Icon(Icons.category_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editProduct(),
        icon: const Icon(Icons.add),
        label: const Text('صنف جديد'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _load(),
                  decoration: InputDecoration(
                    hintText: 'ابحث بالاسم أو الكود أو الباركود',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      onPressed: () {
                        _searchController.clear();
                        _load();
                      },
                      icon: const Icon(Icons.clear),
                    ),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                if (_error != null)
                  ListTile(
                    leading: const Icon(Icons.error_outline, color: Colors.red),
                    title: Text(_error!),
                    trailing: IconButton(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                    ),
                  ),
                if (_loading)
                  const Expanded(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_products.isEmpty)
                  const Expanded(
                    child: Center(child: Text('لا توجد أصناف مطابقة للبحث')),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      itemCount: _products.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final product = _products[index];
                        final matchingCategories = _categories.where(
                          (item) => item.id == product.categoryId,
                        );
                        final category = matchingCategories.isEmpty
                            ? null
                            : matchingCategories.first;
                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              child: Icon(
                                product.isScaleItem
                                    ? Icons.scale_outlined
                                    : Icons.inventory_2_outlined,
                              ),
                            ),
                            title: Text(product.name),
                            subtitle: Text(
                              'الكود: ${product.code} • الوحدة: '
                              '${product.baseUnitName}'
                              '${category == null ? '' : ' • ${category.name}'}',
                            ),
                            isThreeLine: false,
                            trailing: Wrap(
                              spacing: 0,
                              children: [
                                IconButton(
                                  tooltip: 'الوحدات والباركود',
                                  onPressed: () => _manageUnits(product),
                                  icon: const Icon(Icons.qr_code_2),
                                ),
                                IconButton(
                                  tooltip: 'تعديل',
                                  onPressed: () => _editProduct(product),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: product.isActive ? 'إيقاف' : 'تفعيل',
                                  onPressed: () => _toggleProduct(product),
                                  icon: Icon(
                                    product.isActive
                                        ? Icons.pause_circle_outline
                                        : Icons.play_circle_outline,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 64),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductDialog extends StatefulWidget {
  const _ProductDialog({
    required this.service,
    required this.categories,
    this.product,
  });

  final CatalogService service;
  final List<CatalogCategory> categories;
  final CatalogProduct? product;

  @override
  State<_ProductDialog> createState() => _ProductDialogState();
}

class _ProductDialogState extends State<_ProductDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _unit;
  late final TextEditingController _barcode;
  late final TextEditingController _plu;
  String? _categoryId;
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
        pricingCurrencyCode: old?.pricingCurrencyCode,
        isActive: old?.isActive ?? true,
      );
      if (old == null) {
        await widget.service.createProduct(
          product,
          baseBarcode: _barcode.text,
        );
      } else {
        await widget.service.updateProduct(product);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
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
                    validator: (v) => _scale &&
                            (v == null || !RegExp(r'^\d{4}$').hasMatch(v))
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
                    'حقول الأسعار ستُفعّل بعد اعتماد أعمدة الأموال المقيسة في ترحيل قاعدة البيانات.',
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

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({required this.service});

  final CatalogService service;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  final _name = TextEditingController();
  List<CatalogCategory> _categories = [];
  String? _parentId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await widget.service.listCategories();
    if (mounted) setState(() => _categories = rows);
  }

  Future<void> _add() async {
    try {
      await widget.service.saveCategory(
        CatalogCategory(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          name: _name.text,
          parentId: _parentId,
        ),
      );
      _name.clear();
      _parentId = null;
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تصنيفات الأصناف'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'اسم التصنيف'),
            ),
            DropdownButtonFormField<String?>(
              value: _parentId,
              decoration: const InputDecoration(labelText: 'التصنيف الأب'),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('تصنيف رئيسي'),
                ),
                ..._categories.map(
                  (c) => DropdownMenuItem<String?>(
                    value: c.id,
                    child: Text(c.name),
                  ),
                ),
              ],
              onChanged: (value) => setState(() => _parentId = value),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: _categories
                    .map((c) => ListTile(
                          dense: true,
                          title: Text(c.name),
                          subtitle: Text(c.parentId == null
                              ? 'رئيسي'
                              : 'تصنيف فرعي'),
                        ))
                    .toList(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إغلاق'),
        ),
        FilledButton(onPressed: _add, child: const Text('إضافة')),
      ],
    );
  }
}

class _UnitDialog extends StatefulWidget {
  const _UnitDialog({required this.service, required this.product});

  final CatalogService service;
  final CatalogProduct product;

  @override
  State<_UnitDialog> createState() => _UnitDialogState();
}

class _UnitDialogState extends State<_UnitDialog> {
  List<CatalogUnit> _units = [];
  final _name = TextEditingController();
  final _factor = TextEditingController(text: '1');
  final _barcode = TextEditingController();
  bool _defaultSale = false;
  bool _baseUnit = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _factor.dispose();
    _barcode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await widget.service.listUnits(widget.product.id);
    if (mounted) setState(() => _units = rows);
  }

  Future<void> _add() async {
    final factor = double.tryParse(_factor.text);
    if (factor == null) return;
    try {
      await widget.service.saveUnit(
        CatalogUnit(
          productId: widget.product.id,
          unitName: _name.text,
          conversionFactor: factor,
          barcode: _barcode.text,
          isBaseUnit: _baseUnit,
          isDefaultSale: _defaultSale,
        ),
      );
      _name.clear();
      _factor.text = '1';
      _barcode.clear();
      _baseUnit = false;
      _defaultSale = false;
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('الوحدات والباركود — ${widget.product.name}'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ..._units.map(
              (unit) => ListTile(
                dense: true,
                title: Text(unit.unitName),
                subtitle: Text(
                  'التحويل: ${unit.conversionFactor} • '
                  '${unit.barcode ?? 'بدون باركود'}'
                  '${unit.isBaseUnit ? ' • أساسية' : ''}',
                ),
                trailing: unit.isBaseUnit
                    ? const Icon(Icons.lock_outline)
                    : IconButton(
                        tooltip: 'إيقاف الوحدة',
                        onPressed: () async {
                          try {
                            await widget.service.archiveUnit(unit.id);
                            await _load();
                          } catch (error) {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(error.toString())),
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.delete_outline),
                      ),
              ),
            ),
            const Divider(),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'اسم الوحدة'),
            ),
            TextField(
              controller: _factor,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'معامل التحويل إلى الوحدة الأساسية',
              ),
            ),
            TextField(
              controller: _barcode,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'الباركود (اختياري)'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('جعلها الوحدة الأساسية (معامل التحويل 1)'),
              value: _baseUnit,
              onChanged: (value) => setState(() {
                _baseUnit = value ?? false;
                if (_baseUnit) _factor.text = '1';
              }),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('وحدة البيع الافتراضية'),
              value: _defaultSale,
              onChanged: (value) =>
                  setState(() => _defaultSale = value ?? false),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إغلاق'),
        ),
        FilledButton(onPressed: _add, child: const Text('إضافة وحدة')),
      ],
    );
  }
}
