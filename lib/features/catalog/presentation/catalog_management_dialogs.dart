import 'package:flutter/material.dart';

import '../../../core/database/scaled_money_codec.dart';
import '../application/catalog_service.dart';
import '../domain/catalog_models.dart';

class CatalogCategoryDialog extends StatefulWidget {
  const CatalogCategoryDialog({required this.service});

  final CatalogService service;

  @override
  State<CatalogCategoryDialog> createState() => _CatalogCategoryDialogState();
}

class _CatalogCategoryDialogState extends State<CatalogCategoryDialog> {
  final _name = TextEditingController();
  List<CatalogCategory> _categories = [];
  String? _parentId;
  String? _editingId;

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

  void _editCategory(CatalogCategory category) {
    setState(() {
      _editingId = category.id;
      _name.text = category.name;
      _parentId = category.parentId;
    });
  }

  Future<void> _archiveCategory(String id) async {
    try {
      await widget.service.archiveCategory(id);
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _add() async {
    try {
      await widget.service.saveCategory(
        CatalogCategory(
          id: _editingId ?? DateTime.now().microsecondsSinceEpoch.toString(),
          name: _name.text,
          parentId: _parentId,
        ),
      );
      setState(() {
        _name.clear();
        _parentId = null;
        _editingId = null;
      });
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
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
                    .map(
                      (c) => ListTile(
                        dense: true,
                        title: Text(c.name),
                        subtitle: Text(
                          c.parentId == null ? 'رئيسي' : 'تصنيف فرعي',
                        ),
                        trailing: Wrap(
                          children: [
                            IconButton(
                              tooltip: 'تعديل التصنيف',
                              onPressed: () => _editCategory(c),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              tooltip: 'إيقاف التصنيف',
                              onPressed: () => _archiveCategory(c.id),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ),
                    )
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
        if (_editingId != null)
          TextButton(
            onPressed: () => setState(() {
              _editingId = null;
              _name.clear();
              _parentId = null;
            }),
            child: const Text('إلغاء التعديل'),
          ),
        FilledButton(
          onPressed: _add,
          child: Text(_editingId == null ? 'إضافة' : 'حفظ التعديل'),
        ),
      ],
    );
  }
}

class CatalogUnitDialog extends StatefulWidget {
  const CatalogUnitDialog({required this.service, required this.product});

  final CatalogService service;
  final CatalogProduct product;

  @override
  State<CatalogUnitDialog> createState() => _CatalogUnitDialogState();
}

class _CatalogUnitDialogState extends State<CatalogUnitDialog> {
  List<CatalogUnit> _units = [];
  final _name = TextEditingController();
  final _factor = TextEditingController(text: '1');
  final _barcode = TextEditingController();
  final _retailPrice = TextEditingController();
  final _wholesalePrice = TextEditingController();
  final _purchasePrice = TextEditingController();
  bool _defaultSale = false;
  bool _baseUnit = false;
  String? _editingUnitId;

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
    _retailPrice.dispose();
    _wholesalePrice.dispose();
    _purchasePrice.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await widget.service.listUnits(widget.product.id);
    if (mounted) setState(() => _units = rows);
  }

  void _editUnit(CatalogUnit unit) {
    setState(() {
      _editingUnitId = unit.id;
      _name.text = unit.unitName;
      _factor.text = unit.conversionFactor.toString();
      _barcode.text = unit.barcode ?? '';
      _retailPrice.text = ScaledMoneyCodec.format(unit.retailPriceScaled ?? 0);
      _wholesalePrice.text =
          ScaledMoneyCodec.format(unit.wholesalePriceScaled ?? 0);
      _purchasePrice.text =
          ScaledMoneyCodec.format(unit.purchasePriceScaled ?? 0);
      _baseUnit = unit.isBaseUnit;
      _defaultSale = unit.isDefaultSale;
    });
  }

  Future<void> _add() async {
    final factor = double.tryParse(_factor.text);
    if (factor == null) return;
    try {
      int? scaled(TextEditingController controller) {
        final value = controller.text.trim();
        return value.isEmpty ? null : ScaledMoneyCodec.toScaled(value);
      }

      await widget.service.saveUnit(
        CatalogUnit(
          id: _editingUnitId,
          productId: widget.product.id,
          unitName: _name.text,
          conversionFactor: factor,
          barcode: _barcode.text,
          isBaseUnit: _baseUnit,
          isDefaultSale: _defaultSale,
          retailPriceScaled: scaled(_retailPrice),
          wholesalePriceScaled: scaled(_wholesalePrice),
          purchasePriceScaled: scaled(_purchasePrice),
        ),
      );
      setState(() {
        _editingUnitId = null;
        _name.clear();
        _factor.text = '1';
        _barcode.clear();
        _retailPrice.clear();
        _wholesalePrice.clear();
        _purchasePrice.clear();
        _baseUnit = false;
        _defaultSale = false;
      });
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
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
                onTap: () => _editUnit(unit),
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
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'معامل التحويل إلى الوحدة الأساسية',
              ),
            ),
            TextField(
              controller: _barcode,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'الباركود (اختياري)',
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                'الأسعار بعملة الصنف: ${widget.product.pricingCurrencyCode ?? 'غير محددة'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            TextField(
              controller: _retailPrice,
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true, signed: true),
              decoration:
                  const InputDecoration(labelText: 'سعر البيع بالتجزئة'),
            ),
            TextField(
              controller: _wholesalePrice,
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true, signed: true),
              decoration: const InputDecoration(labelText: 'سعر البيع بالجملة'),
            ),
            TextField(
              controller: _purchasePrice,
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true, signed: true),
              decoration: const InputDecoration(labelText: 'سعر الشراء'),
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
        if (_editingUnitId != null)
          TextButton(
            onPressed: () => setState(() {
              _editingUnitId = null;
              _name.clear();
              _factor.text = '1';
              _barcode.clear();
              _retailPrice.clear();
              _wholesalePrice.clear();
              _purchasePrice.clear();
              _baseUnit = false;
              _defaultSale = false;
            }),
            child: const Text('إلغاء التعديل'),
          ),
        FilledButton(
          onPressed: _add,
          child: Text(_editingUnitId == null ? 'إضافة وحدة' : 'حفظ الوحدة'),
        ),
      ],
    );
  }
}
