import 'package:flutter/material.dart';

import '../data/inventory_repository.dart';

/// Arabic RTL inventory workspace. The host module registry/navigation owns
/// registering this screen; the feature screen receives the active branch.
// Keep tab queries stable across rebuilds; refresh explicitly through _reload().
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({
    required this.repository,
    required this.branchId,
    super.key,
  });

  final InventoryRepository repository;
  final String branchId;

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  late Future<List<WarehouseRecord>> _warehouses;
  late Future<List<StockBalance>> _balances;
  late Future<List<Map<String, Object?>>> _movements;
  final Map<String, Future<List<Map<String, Object?>>>> _expiryByWarehouse = {};

  @override
  void initState() {
    super.initState();
    print('[AGENT04-TRACE] initState enter');
    _reload();
    print('[AGENT04-TRACE] initState exit');
  }

  void _reload() {
    print('[AGENT04-TRACE] reload enter');
    _warehouses = widget.repository.listWarehouses(widget.branchId);
    print('[AGENT04-TRACE] warehouses future created');
    _balances = widget.repository.getBalances();
    print('[AGENT04-TRACE] balances future created');
    _movements = widget.repository.getMovementHistory(limit: 100);
    print('[AGENT04-TRACE] movements future created');
    _expiryByWarehouse.clear();
    print('[AGENT04-TRACE] reload exit');
  }

  Future<List<Map<String, Object?>>> _expiringBatches(String warehouseId) {
    return _expiryByWarehouse.putIfAbsent(
      warehouseId,
      () => widget.repository.getExpiringBatches(
        warehouseId: warehouseId,
        throughDate: DateTime.now().toUtc().add(const Duration(days: 30)),
      ),
    );
  }

  Future<void> _createWarehouse() async {
    final draft = await showDialog<_WarehouseDraft>(
      context: context,
      builder: (dialogContext) => _WarehouseFormDialog(
        onCancel: () => Navigator.pop(dialogContext),
        onSave: (draft) => Navigator.pop(dialogContext, draft),
      ),
    );
    if (draft == null) return;

    try {
      await widget.repository.createWarehouse(
        branchId: widget.branchId,
        code: draft.code,
        name: draft.name,
      );
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تمت إضافة المستودع')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('تعذر حفظ المستودع: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    print('[AGENT04-TRACE] screen build enter');
    final result = DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('إدارة المخزون'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: () => setState(_reload),
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'المستودعات', icon: Icon(Icons.warehouse_outlined)),
              Tab(text: 'الأرصدة', icon: Icon(Icons.inventory_2_outlined)),
              Tab(text: 'الصلاحية', icon: Icon(Icons.event_busy_outlined)),
              Tab(text: 'الحركات', icon: Icon(Icons.swap_vert)),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _warehouseTab(),
            _balanceTab(),
            _expiryTab(),
            _movementTab(),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _createWarehouse,
          icon: const Icon(Icons.add),
          label: const Text('مستودع جديد'),
        ),
      ),
    );
    print('[AGENT04-TRACE] screen build exit');
    return result;
  }

  Widget _warehouseTab() {
    print('[AGENT04-TRACE] warehouseTab widget created');
    return FutureBuilder<List<WarehouseRecord>>(
      future: _warehouses,
      builder: (context, snapshot) {
        print(
            '[AGENT04-TRACE] warehouse FutureBuilder state=${snapshot.connectionState} error=${snapshot.error}');
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return _message('تعذر تحميل المستودعات');
        }
        final rows = snapshot.data ?? const <WarehouseRecord>[];
        if (rows.isEmpty) return _message('لا توجد مستودعات لهذا الفرع');
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: rows.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final row = rows[index];
            return Card(
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.warehouse_outlined),
                ),
                title: Text(row.name),
                subtitle: Text(row.code),
                trailing: row.isSalesFloor
                    ? const Chip(label: Text('صالة بيع'))
                    : null,
              ),
            );
          },
        );
      },
    );
  }

  Widget _balanceTab() {
    print('[AGENT04-TRACE] balanceTab widget created');
    return FutureBuilder<List<StockBalance>>(
      future: _balances,
      builder: (context, snapshot) {
        print(
            '[AGENT04-TRACE] balances FutureBuilder state=${snapshot.connectionState} error=${snapshot.error}');
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) return _message('تعذر تحميل أرصدة المخزون');
        final rows = snapshot.data ?? const <StockBalance>[];
        if (rows.isEmpty) return _message('لا توجد أرصدة مخزنية حالياً');
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final row = rows[index];
            return Card(
              child: ListTile(
                title: Text('الصنف: ${row.productId}'),
                subtitle: Text('المستودع: ${row.warehouseId}'),
                trailing: Text(
                  row.quantityBase.toString(),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _expiryTab() {
    print('[AGENT04-TRACE] expiryTab widget created');
    return FutureBuilder<List<WarehouseRecord>>(
      future: _warehouses,
      builder: (context, snapshot) {
        print(
            '[AGENT04-TRACE] expiry warehouses FutureBuilder state=${snapshot.connectionState} error=${snapshot.error}');
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) return _message('تعذر تحميل تنبيهات الصلاحية');
        final warehouses = snapshot.data ?? const <WarehouseRecord>[];
        if (warehouses.isEmpty) return _message('أضف مستودعاً لعرض الصلاحية');
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final warehouse in warehouses)
              FutureBuilder<List<Map<String, Object?>>>(
                future: _expiringBatches(warehouse.id),
                builder: (context, batches) {
                  print(
                      '[AGENT04-TRACE] expiry batches FutureBuilder state=${batches.connectionState} error=${batches.error}');
                  if (batches.connectionState == ConnectionState.waiting) {
                    return const LinearProgressIndicator();
                  }
                  if (batches.hasError) {
                    return ListTile(
                      title: Text(warehouse.name),
                      subtitle: const Text('تعذر تحميل الدفعات'),
                    );
                  }
                  final rows = batches.data ?? const [];
                  return Card(
                    child: ExpansionTile(
                      title: Text(warehouse.name),
                      subtitle: Text('دفعات قريبة الانتهاء: ${rows.length}'),
                      children: [
                        for (final batch in rows)
                          ListTile(
                            title: Text('${batch['product_name']}'),
                            subtitle: Text(
                              'دفعة ${batch['batch_no'] ?? '—'} • انتهاء ${batch['expiry_date']}',
                            ),
                            trailing: Text('${batch['qty_base']}'),
                          ),
                      ],
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }

  Widget _movementTab() {
    print('[AGENT04-TRACE] movementTab widget created');
    return FutureBuilder<List<Map<String, Object?>>>(
      future: _movements,
      builder: (context, snapshot) {
        print(
            '[AGENT04-TRACE] movements FutureBuilder state=${snapshot.connectionState} error=${snapshot.error}');
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) return _message('تعذر تحميل سجل الحركات');
        final rows = snapshot.data ?? const [];
        if (rows.isEmpty) return _message('لا توجد حركات مخزنية مسجلة');
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: rows.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final row = rows[index];
            return ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: Text('${row['product_name']}'),
              subtitle: Text(
                '${row['movement_type']} • ${row['warehouse_name'] ?? '—'}',
              ),
              trailing: Text('${row['qty_base']}'),
            );
          },
        );
      },
    );
  }

  Widget _message(String value) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(value, textAlign: TextAlign.center),
        ),
      );
}

class _WarehouseDraft {
  const _WarehouseDraft({required this.code, required this.name});

  final String code;
  final String name;
}

class _WarehouseFormDialog extends StatefulWidget {
  const _WarehouseFormDialog({
    required this.onCancel,
    required this.onSave,
  });

  final VoidCallback onCancel;
  final ValueChanged<_WarehouseDraft> onSave;

  @override
  State<_WarehouseFormDialog> createState() => _WarehouseFormDialogState();
}

class _WarehouseFormDialogState extends State<_WarehouseFormDialog> {
  final _codeController = TextEditingController();
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _codeController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('إضافة مستودع'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _codeController,
            decoration: const InputDecoration(labelText: 'رمز المستودع'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'اسم المستودع'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: widget.onCancel,
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => widget.onSave(
            _WarehouseDraft(
              code: _codeController.text,
              name: _nameController.text,
            ),
          ),
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
