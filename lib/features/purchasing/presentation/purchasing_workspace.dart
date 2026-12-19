import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/database/branch_session_service.dart';
import '../../../core/widgets/templates/entity_list_template.dart';
import '../data/purchase_invoice_draft_items_repository.dart';
import '../data/purchase_invoice_draft_repository.dart';
import '../data/supplier_repository.dart';

/// Purchasing UI requires a validated active branch session; it never guesses
/// the current branch or silently falls back to a global/default branch.
class PurchasingWorkspace extends StatefulWidget {
  const PurchasingWorkspace({
    required this.database,
    required this.session,
    super.key,
  });

  final Database database;
  final BranchSessionContext session;

  @override
  State<PurchasingWorkspace> createState() => _PurchasingWorkspaceState();
}

class _PurchasingWorkspaceState extends State<PurchasingWorkspace>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late final SupplierRepository _suppliers;
  late final PurchaseInvoiceDraftRepository _drafts;
  late final PurchaseInvoiceDraftItemsRepository _items;
  String _supplierSearch = '';
  String _draftSearch = '';
  bool _loading = true;
  String? _error;
  List<Supplier> _supplierRows = [];
  List<PurchaseInvoiceDraft> _draftRows = [];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _suppliers = SupplierRepository(widget.database, session: widget.session);
    _drafts = PurchaseInvoiceDraftRepository(widget.database,
        session: widget.session);
    _items = PurchaseInvoiceDraftItemsRepository(widget.database,
        session: widget.session);
    _reload();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await BranchSessionService(widget.database).validate(widget.session);
      await _items.ensureSchema();
      final suppliers = await _suppliers.list(
        branchId: widget.session.branchId,
        search: _supplierSearch,
      );
      final drafts = await _drafts.list(
        branchId: widget.session.branchId,
        search: _draftSearch,
      );
      if (!mounted) return;
      setState(() {
        _supplierRows = suppliers;
        _draftRows = drafts;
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

  Future<void> _addSupplier() async {
    final result = await showDialog<_SupplierInput>(
      context: context,
      builder: (_) => const _SupplierDialog(),
    );
    if (result == null) return;
    try {
      await BranchSessionService(widget.database).validate(widget.session);
      await _suppliers.create(
        branchId: widget.session.branchId,
        name: result.name,
        code: result.code,
        phone: result.phone,
        address: result.address,
        paymentDueDays: result.paymentDueDays,
      );
      await _reload();
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _addDraft() async {
    if (_supplierRows.where((item) => item.isActive).isEmpty) {
      _showError('أضف مورداً نشطاً قبل إنشاء فاتورة الشراء.');
      return;
    }
    final result = await showDialog<_DraftInput>(
      context: context,
      builder: (_) => _DraftDialog(
        suppliers: _supplierRows.where((item) => item.isActive).toList(),
      ),
    );
    if (result == null) return;
    try {
      await BranchSessionService(widget.database).validate(widget.session);
      await _drafts.create(
        branchId: widget.session.branchId,
        invoiceNo: result.invoiceNo,
        supplierId: result.supplierId,
        invoiceDate: result.invoiceDate,
        supplierInvoiceNo: result.supplierInvoiceNo,
        notes: result.notes,
      );
      await _reload();
      if (mounted) _tabs.animateTo(1);
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _openDraft(PurchaseInvoiceDraft draft) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _DraftDetailsPage(
          database: widget.database,
          session: widget.session,
          draft: draft,
          items: _items,
        ),
      ),
    );
    await _reload();
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error.toString())));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('المشتريات')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 42),
                const SizedBox(height: 12),
                const Text(
                  'تعذر فتح المشتريات دون جلسة فرع صالحة',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _reload,
                  child: const Text('إعادة المحاولة'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة المشتريات'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(icon: Icon(Icons.people_outline), text: 'الموردون'),
            Tab(icon: Icon(Icons.receipt_long_outlined), text: 'مسودات الشراء'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          EntityListTemplate<Supplier>(
            title: 'الموردون',
            searchHint: 'ابحث بالاسم أو الرمز أو الهاتف',
            searchValue: _supplierSearch,
            onSearch: (value) {
              _supplierSearch = value;
              _reload();
            },
            items: _supplierRows,
            addLabel: 'مورد جديد',
            onAdd: _addSupplier,
            itemBuilder: (context, supplier) => Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.storefront)),
                title: Text(supplier.name),
                subtitle: Text(
                  [
                    if (supplier.code != null) 'الرمز: ${supplier.code}',
                    if (supplier.phone != null) 'الهاتف: ${supplier.phone}',
                    'مدة السداد: ${supplier.paymentDueDays} يوم',
                  ].join(' • '),
                ),
                trailing: Chip(
                  label: Text(supplier.isActive ? 'نشط' : 'غير نشط'),
                ),
              ),
            ),
          ),
          EntityListTemplate<PurchaseInvoiceDraft>(
            title: 'مسودات فواتير الشراء',
            searchHint: 'ابحث برقم الفاتورة',
            searchValue: _draftSearch,
            onSearch: (value) {
              _draftSearch = value;
              _reload();
            },
            items: _draftRows,
            addLabel: 'فاتورة جديدة',
            onAdd: _addDraft,
            emptyMessage: 'لا توجد مسودات شراء لهذا الفرع.',
            itemBuilder: (context, draft) => Card(
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.description_outlined),
                ),
                title: Text(draft.invoiceNo),
                subtitle: Text(
                  'تاريخ الفاتورة: ${draft.invoiceDate} • ${draft.currencyCode}',
                ),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => _openDraft(draft),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SupplierInput {
  const _SupplierInput(
    this.name,
    this.code,
    this.phone,
    this.address,
    this.paymentDueDays,
  );
  final String name;
  final String? code;
  final String? phone;
  final String? address;
  final int paymentDueDays;
}

class _SupplierDialog extends StatefulWidget {
  const _SupplierDialog();

  @override
  State<_SupplierDialog> createState() => _SupplierDialogState();
}

class _SupplierDialogState extends State<_SupplierDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _code = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _days = TextEditingController(text: '30');

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _phone.dispose();
    _address.dispose();
    _days.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('إضافة مورد'),
        content: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _field(_name, 'اسم المورد', required: true),
                _field(_code, 'رمز المورد'),
                _field(_phone, 'رقم الهاتف'),
                _field(_address, 'العنوان'),
                _field(
                  _days,
                  'مدة السداد بالأيام',
                  keyboard: TextInputType.number,
                  required: true,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(
                context,
                _SupplierInput(
                  _name.text.trim(),
                  _blank(_code.text),
                  _blank(_phone.text),
                  _blank(_address.text),
                  int.parse(_days.text),
                ),
              );
            },
            child: const Text('حفظ المورد'),
          ),
        ],
      );

  Widget _field(
    TextEditingController controller,
    String label, {
    bool required = false,
    TextInputType? keyboard,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboard,
        decoration: InputDecoration(labelText: label),
        validator: (value) {
          if (required && (value == null || value.trim().isEmpty)) {
            return 'هذا الحقل مطلوب';
          }
          if (identical(controller, _days) &&
              int.tryParse(value ?? '') == null) {
            return 'أدخل عدداً صحيحاً';
          }
          if (identical(controller, _days) && int.parse(value!) < 0) {
            return 'لا يمكن أن تكون المدة سالبة';
          }
          return null;
        },
      ),
    );
  }
}

class _DraftInput {
  const _DraftInput(
    this.invoiceNo,
    this.supplierId,
    this.invoiceDate,
    this.supplierInvoiceNo,
    this.notes,
  );
  final String invoiceNo;
  final String supplierId;
  final String invoiceDate;
  final String? supplierInvoiceNo;
  final String? notes;
}

class _DraftDialog extends StatefulWidget {
  const _DraftDialog({required this.suppliers});
  final List<Supplier> suppliers;

  @override
  State<_DraftDialog> createState() => _DraftDialogState();
}

class _DraftDialogState extends State<_DraftDialog> {
  final _form = GlobalKey<FormState>();
  final _number = TextEditingController();
  final _supplierInvoice = TextEditingController();
  final _notes = TextEditingController();
  late String _supplierId;
  DateTime _date = DateTime.now();

  @override
  void initState() {
    super.initState();
    _supplierId = widget.suppliers.first.id;
    _number.text = 'PUR-${DateTime.now().millisecondsSinceEpoch}';
  }

  @override
  void dispose() {
    _number.dispose();
    _supplierInvoice.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('مسودة فاتورة شراء جديدة'),
        content: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _number,
                  decoration: const InputDecoration(
                    labelText: 'رقم الفاتورة الداخلي',
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'رقم الفاتورة مطلوب'
                      : null,
                ),
                DropdownButtonFormField<String>(
                  value: _supplierId,
                  decoration: const InputDecoration(labelText: 'المورد'),
                  items: widget.suppliers
                      .map(
                        (s) =>
                            DropdownMenuItem(value: s.id, child: Text(s.name)),
                      )
                      .toList(),
                  onChanged: (value) =>
                      setState(() => _supplierId = value ?? _supplierId),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تاريخ الفاتورة'),
                  subtitle: Text(_date.toIso8601String().substring(0, 10)),
                  trailing: const Icon(Icons.calendar_month),
                  onTap: () async {
                    final value = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      initialDate: _date,
                    );
                    if (value != null) setState(() => _date = value);
                  },
                ),
                TextFormField(
                  controller: _supplierInvoice,
                  decoration: const InputDecoration(
                    labelText: 'رقم فاتورة المورد (اختياري)',
                  ),
                ),
                TextFormField(
                  controller: _notes,
                  decoration: const InputDecoration(labelText: 'ملاحظات'),
                  maxLines: 2,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(
                context,
                _DraftInput(
                  _number.text.trim(),
                  _supplierId,
                  _date.toIso8601String().substring(0, 10),
                  _blank(_supplierInvoice.text),
                  _blank(_notes.text),
                ),
              );
            },
            child: const Text('حفظ المسودة'),
          ),
        ],
      );
}

class _DraftDetailsPage extends StatefulWidget {
  const _DraftDetailsPage({
    required this.database,
    required this.session,
    required this.draft,
    required this.items,
  });
  final Database database;
  final BranchSessionContext session;
  final PurchaseInvoiceDraft draft;
  final PurchaseInvoiceDraftItemsRepository items;

  @override
  State<_DraftDetailsPage> createState() => _DraftDetailsPageState();
}

class _DraftDetailsPageState extends State<_DraftDetailsPage> {
  List<PurchaseInvoiceDraftItem> _rows = [];
  Map<String, String> _products = {};
  int _total = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      await BranchSessionService(widget.database).validate(widget.session);
      final rows = await widget.items.list(
        branchId: widget.session.branchId,
        invoiceId: widget.draft.id,
      );
      final productRows = rows.isEmpty
          ? <Map<String, Object?>>[]
          : await widget.database.query(
              'products',
              columns: ['id', 'name'],
              where: 'id IN (${List.filled(rows.length, '?').join(',')})',
              whereArgs: rows.map((item) => item.productId).toList(),
            );
      final products = {
        for (final p in productRows) p['id'] as String: p['name'] as String,
      };
      final total = await widget.items.totalScaled(
        branchId: widget.session.branchId,
        invoiceId: widget.draft.id,
      );
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _products = products;
        _total = total;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _addItem() async {
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => _AddDraftItemDialog(
        database: widget.database,
        branchId: widget.session.branchId,
        invoiceId: widget.draft.id,
        repository: widget.items,
        session: widget.session,
      ),
    );
    if (added == true) await _reload();
  }

  Future<void> _editItem(PurchaseInvoiceDraftItem item) async {
    final updated = await showDialog<bool>(
      context: context,
      builder: (_) => _AddDraftItemDialog(
        database: widget.database,
        branchId: widget.session.branchId,
        invoiceId: widget.draft.id,
        repository: widget.items,
        session: widget.session,
        existingItem: item,
      ),
    );
    if (updated == true) await _reload();
  }

  Future<void> _removeItem(PurchaseInvoiceDraftItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف صنف المسودة'),
        content: const Text('هل تريد حذف هذا الصنف من مسودة الشراء؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await BranchSessionService(widget.database).validate(widget.session);
      await widget.items.remove(
        branchId: widget.session.branchId,
        invoiceId: widget.draft.id,
        itemId: item.id,
      );
      await _reload();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('الفاتورة ${widget.draft.invoiceNo}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : Column(
                  children: [
                    Expanded(
                      child: _rows.isEmpty
                          ? const Center(child: Text('لم تتم إضافة أصناف بعد'))
                          : ListView.builder(
                              padding: const EdgeInsets.all(16),
                              itemCount: _rows.length,
                              itemBuilder: (context, index) {
                                final item = _rows[index];
                                return Card(
                                  child: ListTile(
                                    title: Text(
                                      _products[item.productId] ??
                                          item.productId,
                                    ),
                                    subtitle: Text(
                                      '${_scaled(item.quantityScaled)} ${item.unitName} × ${_scaled(item.unitCostScaled)}',
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(_scaled(item.lineTotalScaled)),
                                        IconButton(
                                          tooltip: 'تعديل الصنف',
                                          onPressed: () => _editItem(item),
                                          icon: const Icon(Icons.edit_outlined),
                                        ),
                                        IconButton(
                                          tooltip: 'حذف الصنف',
                                          onPressed: () => _removeItem(item),
                                          icon:
                                              const Icon(Icons.delete_outline),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                    SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'إجمالي المسودة: ${_scaled(_total)}',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            FilledButton.icon(
                              onPressed: _addItem,
                              icon: const Icon(Icons.add),
                              label: const Text('إضافة صنف'),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'هذه مسودة فقط؛ لا يوجد ترحيل مالي أو استلام مخزني.',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _AddDraftItemDialog extends StatefulWidget {
  const _AddDraftItemDialog({
    required this.database,
    required this.branchId,
    required this.invoiceId,
    required this.repository,
    required this.session,
    this.existingItem,
  });
  final Database database;
  final String branchId;
  final String invoiceId;
  final PurchaseInvoiceDraftItemsRepository repository;
  final BranchSessionContext session;
  final PurchaseInvoiceDraftItem? existingItem;

  @override
  State<_AddDraftItemDialog> createState() => _AddDraftItemDialogState();
}

class _AddDraftItemDialogState extends State<_AddDraftItemDialog> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController(text: '1');
  final _cost = TextEditingController(text: '0');
  final _discount = TextEditingController(text: '0');
  final _batch = TextEditingController();
  final _expiry = TextEditingController();
  List<Map<String, Object?>> _products = [];
  String? _productId;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingItem;
    if (existing != null) {
      _quantity.text = _scaled(existing.quantityScaled);
      _cost.text = _scaled(existing.unitCostScaled);
      _discount.text = _scaled(existing.discountAmountScaled);
      _batch.text = existing.batchNo ?? '';
      _expiry.text = existing.expiryDate ?? '';
    }
    _loadProducts();
  }

  @override
  void dispose() {
    _quantity.dispose();
    _cost.dispose();
    _discount.dispose();
    _batch.dispose();
    _expiry.dispose();
    super.dispose();
  }

  Future<void> _loadProducts() async {
    final rows = await widget.database.query(
      'products',
      columns: ['id', 'name', 'base_unit_name'],
      where:
          '(branch_id = ? OR branch_id IS NULL) AND is_active = 1 AND deleted_at IS NULL',
      whereArgs: [widget.branchId],
      orderBy: 'name COLLATE NOCASE',
    );
    if (!mounted) return;
    setState(() {
      _products = rows;
      final existingProduct = widget.existingItem?.productId;
      _productId = rows.any((row) => row['id'] == existingProduct)
          ? existingProduct
          : (rows.isEmpty ? null : rows.first['id'] as String);
      _loading = false;
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _productId == null) return;
    setState(() => _saving = true);
    try {
      await BranchSessionService(widget.database).validate(widget.session);
      final product = _products.firstWhere((p) => p['id'] == _productId);
      final existing = widget.existingItem;
      if (existing == null) {
        await widget.repository.add(
          branchId: widget.branchId,
          invoiceId: widget.invoiceId,
          productId: _productId!,
          unitName: product['base_unit_name'] as String,
          quantityScaled: _parseScaled(_quantity.text),
          conversionFactorScaled: 10000,
          unitCostScaled: _parseScaled(_cost.text),
          discountAmountScaled: _parseScaled(_discount.text),
          batchNo: _blank(_batch.text),
          expiryDate: _blank(_expiry.text),
        );
      } else {
        await widget.repository.update(
          branchId: widget.branchId,
          invoiceId: widget.invoiceId,
          itemId: existing.id,
          productId: existing.productId,
          unitName: existing.unitName,
          quantityScaled: _parseScaled(_quantity.text),
          bonusQuantityScaled: existing.bonusQuantityScaled,
          conversionFactorScaled: existing.conversionFactorScaled,
          unitCostScaled: _parseScaled(_cost.text),
          discountAmountScaled: _parseScaled(_discount.text),
          unitId: existing.unitId,
          batchNo: _blank(_batch.text),
          expiryDate: _blank(_expiry.text),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.existingItem == null
            ? 'إضافة صنف إلى المسودة'
            : 'تعديل صنف المسودة'),
        content: _loading
            ? const SizedBox(
                height: 100,
                child: Center(child: CircularProgressIndicator()),
              )
            : _products.isEmpty
                ? const Text('لا توجد أصناف نشطة في هذا الفرع.')
                : Form(
                    key: _form,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DropdownButtonFormField<String>(
                            value: _productId,
                            decoration:
                                const InputDecoration(labelText: 'الصنف'),
                            items: _products
                                .map(
                                  (p) => DropdownMenuItem(
                                    value: p['id'] as String,
                                    child: Text(p['name'] as String),
                                  ),
                                )
                                .toList(),
                            onChanged: widget.existingItem == null
                                ? (v) => setState(() => _productId = v)
                                : null,
                          ),
                          _numberField(_quantity, 'الكمية'),
                          _numberField(_cost, 'تكلفة الوحدة'),
                          _numberField(_discount, 'الخصم'),
                          TextFormField(
                            controller: _batch,
                            decoration: const InputDecoration(
                              labelText: 'رقم التشغيلة (اختياري)',
                            ),
                          ),
                          TextFormField(
                            controller: _expiry,
                            decoration: const InputDecoration(
                              labelText: 'الانتهاء YYYY-MM-DD',
                            ),
                            validator: (v) => v != null &&
                                    v.trim().isNotEmpty &&
                                    DateTime.tryParse(v.trim()) == null
                                ? 'صيغة التاريخ غير صحيحة'
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: _saving || _loading || _products.isEmpty ? null : _save,
            child: Text(
              _saving
                  ? 'جارٍ الحفظ...'
                  : (widget.existingItem == null ? 'إضافة' : 'حفظ التعديل'),
            ),
          ),
        ],
      );

  Widget _numberField(TextEditingController controller, String label) =>
      TextFormField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
        validator: (value) {
          try {
            final parsed = _parseScaled(value ?? '');
            if (identical(controller, _quantity) ? parsed <= 0 : parsed < 0) {
              return 'القيمة غير صالحة';
            }
          } catch (_) {
            return 'أدخل رقماً حتى أربع منازل عشرية';
          }
          return null;
        },
      );
}

String? _blank(String value) {
  final result = value.trim();
  return result.isEmpty ? null : result;
}

/// Parses decimal text directly to scale 10,000 without floating point.
int _parseScaled(String value) {
  final trimmed = value.trim();
  final match = RegExp(r'^(\d+)(?:\.(\d{1,4}))?').firstMatch(trimmed);
  if (match == null || match.end != trimmed.length) {
    throw const FormatException('Invalid scaled number');
  }
  final whole = BigInt.parse(match.group(1)!);
  final fraction = (match.group(2) ?? '').padRight(4, '0');
  final scaled = whole * BigInt.from(10000) +
      BigInt.parse(fraction.isEmpty ? '0' : fraction);
  if (scaled > BigInt.from(0x7fffffffffffffff)) {
    throw const FormatException('Scaled value exceeds SQLite INTEGER');
  }
  return scaled.toInt();
}

String _scaled(int value) {
  final whole = value ~/ 10000;
  final fraction = (value % 10000).toString().padLeft(4, '0');
  return fraction == '0000'
      ? '$whole'
      : '$whole.${fraction.replaceFirst(RegExp(r'0+$'), '')}';
}
