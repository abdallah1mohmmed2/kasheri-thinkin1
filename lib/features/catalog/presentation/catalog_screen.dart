import 'package:flutter/material.dart';

import '../application/catalog_service.dart';
import '../domain/catalog_models.dart';
import 'catalog_management_dialogs.dart';
import 'catalog_product_dialog.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({required this.service, this.reader, super.key});

  final CatalogService service;
  final CatalogReader? reader;

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final _searchController = TextEditingController();
  List<CatalogProduct> _products = [];
  List<CatalogCategory> _categories = [];
  bool _loading = true;
  String? _error;
  String _categoryFilter = '';
  String _statusFilter = 'all';

  List<CatalogProduct> get _visibleProducts {
    return _products.where((product) {
      if (_statusFilter == 'active' && !product.isActive) return false;
      if (_statusFilter == 'inactive' && product.isActive) return false;
      return true;
    }).toList(growable: false);
  }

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
      final catalogReader = widget.reader ?? widget.service;
      final results = await Future.wait([
        catalogReader.searchProducts(
          _searchController.text,
          categoryId: _categoryFilter.isEmpty ? null : _categoryFilter,
          activeOnly: false,
          limit: 500,
        ),
        catalogReader.listCategories(),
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
      builder: (_) => CatalogProductDialog(
        service: widget.service,
        categories: _categories,
        product: product,
      ),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _manageCategories() async {
    await showDialog<void>(
      context: context,
      builder: (_) => CatalogCategoryDialog(service: widget.service),
    );
    if (mounted) await _load();
  }

  Future<void> _manageUnits(CatalogProduct product) async {
    await showDialog<void>(
      context: context,
      builder: (_) =>
          CatalogUnitDialog(service: widget.service, product: product),
    );
    if (mounted) await _load();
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
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error.toString())));
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleProducts;
    final activeCount = _products.where((item) => item.isActive).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة الأصناف'),
        actions: [
          IconButton(
            tooltip: 'إدارة التصنيفات',
            onPressed: _manageCategories,
            icon: const Icon(Icons.category_outlined),
          ),
          IconButton(
            tooltip: 'تحديث القائمة',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editProduct(),
        icon: const Icon(Icons.add),
        label: const Text('صنف جديد'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _load(),
                    decoration: InputDecoration(
                      hintText: 'ابحث بالاسم أو الكود أو الباركود',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        tooltip: 'مسح البحث',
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
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 230,
                        child: DropdownButtonFormField<String>(
                          value: _categoryFilter,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'التصنيف',
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Text('كل التصنيفات'),
                            ),
                            ..._categories.map(
                              (category) => DropdownMenuItem(
                                value: category.id,
                                child: Text(
                                  category.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                          onChanged: (value) {
                            setState(() => _categoryFilter = value ?? '');
                            _load();
                          },
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('الكل'),
                        selected: _statusFilter == 'all',
                        onSelected: (_) =>
                            setState(() => _statusFilter = 'all'),
                      ),
                      ChoiceChip(
                        label: const Text('النشطة'),
                        selected: _statusFilter == 'active',
                        onSelected: (_) =>
                            setState(() => _statusFilter = 'active'),
                      ),
                      ChoiceChip(
                        label: const Text('المتوقفة'),
                        selected: _statusFilter == 'inactive',
                        onSelected: (_) =>
                            setState(() => _statusFilter = 'inactive'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Wrap(
                        spacing: 20,
                        runSpacing: 6,
                        children: [
                          _CatalogMetric(
                            label: 'إجمالي النتائج',
                            value: _products.length,
                          ),
                          _CatalogMetric(label: 'نشطة', value: activeCount),
                          _CatalogMetric(
                            label: 'متوقفة',
                            value: _products.length - activeCount,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_error != null)
                    ListTile(
                      leading:
                          const Icon(Icons.error_outline, color: Colors.red),
                      title: Text(_error!),
                      trailing: IconButton(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : visible.isEmpty
                            ? _CatalogEmptyState(
                                hasSearch: _searchController.text.isNotEmpty ||
                                    _categoryFilter.isNotEmpty ||
                                    _statusFilter != 'all',
                                onClear: () {
                                  _searchController.clear();
                                  setState(() {
                                    _categoryFilter = '';
                                    _statusFilter = 'all';
                                  });
                                  _load();
                                },
                              )
                            : RefreshIndicator(
                                onRefresh: _load,
                                child: ListView.separated(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.only(bottom: 88),
                                  itemCount: visible.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(height: 6),
                                  itemBuilder: (context, index) {
                                    final product = visible[index];
                                    final matching = _categories.where(
                                      (item) => item.id == product.categoryId,
                                    );
                                    final category = matching.isEmpty
                                        ? null
                                        : matching.first;
                                    return Card(
                                      child: ListTile(
                                        contentPadding:
                                            const EdgeInsetsDirectional.only(
                                          start: 14,
                                          end: 6,
                                          top: 4,
                                          bottom: 4,
                                        ),
                                        leading: CircleAvatar(
                                          child: Icon(
                                            product.isScaleItem
                                                ? Icons.scale_outlined
                                                : Icons.inventory_2_outlined,
                                          ),
                                        ),
                                        title: Text(
                                          product.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        subtitle: Text(
                                          'الكود: ${product.code} • الوحدة: '
                                          '${product.baseUnitName}'
                                          '${category == null ? '' : ' • ${category.name}'}'
                                          '${product.isActive ? ' • نشط' : ' • متوقف'}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        trailing: Wrap(
                                          spacing: 0,
                                          children: [
                                            IconButton(
                                              tooltip: 'الوحدات والباركود',
                                              onPressed: () =>
                                                  _manageUnits(product),
                                              icon: const Icon(
                                                Icons.qr_code_2,
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'تعديل',
                                              onPressed: () =>
                                                  _editProduct(product),
                                              icon: const Icon(
                                                Icons.edit_outlined,
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: product.isActive
                                                  ? 'إيقاف'
                                                  : 'تفعيل',
                                              onPressed: () =>
                                                  _toggleProduct(product),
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
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CatalogMetric extends StatelessWidget {
  const _CatalogMetric({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Text(
      '$label: $value',
      style: Theme.of(context).textTheme.bodyMedium,
    );
  }
}

class _CatalogEmptyState extends StatelessWidget {
  const _CatalogEmptyState({
    required this.hasSearch,
    required this.onClear,
  });

  final bool hasSearch;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 56),
        Icon(
          hasSearch ? Icons.search_off : Icons.inventory_2_outlined,
          size: 52,
          color: Theme.of(context).colorScheme.outline,
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(
            hasSearch ? 'لا توجد أصناف مطابقة للفلاتر' : 'لا توجد أصناف بعد',
          ),
        ),
        if (hasSearch)
          Center(
            child: TextButton(
              onPressed: onClear,
              child: const Text('مسح الفلاتر'),
            ),
          ),
      ],
    );
  }
}
