import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/features/inventory/data/inventory_repository.dart';
import 'package:supermarket_erp/features/inventory/presentation/inventory_screen.dart';

import 'full_schema_test_support.dart';

void main() {
  testWidgets(
    'static TabBarView completes its first frame',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DefaultTabController(
            length: 2,
            child: Scaffold(
              appBar: AppBar(
                  bottom: TabBar(tabs: [
                Tab(text: 'one'),
                Tab(text: 'two'),
              ])),
              body: TabBarView(children: [
                Text('first-page'),
                Text('second-page'),
              ]),
            ),
          ),
        ),
      );
      expect(find.text('first-page'), findsOneWidget);
    },
    timeout: const Timeout(Duration(seconds: 15)),
  );

  testWidgets(
    'full-schema SQLite FutureBuilder completes its first frame',
    (tester) async {
      final database = await openFullSchemaInventoryDatabase();
      addTearDown(database.close);
      final branchId = (await database.query(
        'branches',
        columns: ['id'],
        limit: 1,
      ))
          .single['id'] as String;
      final repository = InventoryRepository(database);
      final future = repository.listWarehouses(branchId);
      print('[AGENT04-DIAG-FB-01] before FutureBuilder pumpWidget');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FutureBuilder(
              future: future,
              builder: (context, snapshot) {
                print('[AGENT04-DIAG-FB-STATE] ${snapshot.connectionState}');
                return Text(snapshot.hasData
                    ? 'warehouse-count:${snapshot.data!.length}'
                    : 'warehouse-loading');
              },
            ),
          ),
        ),
      );
      print('[AGENT04-DIAG-FB-02] after FutureBuilder pumpWidget');
      expect(find.text('warehouse-loading'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('warehouse-count:2'), findsOneWidget);
    },
    timeout: const Timeout(Duration(seconds: 15)),
  );

  testWidgets(
    'Flutter test binding completes a minimal first frame',
    (tester) async {
      print('[AGENT04-ISOLATION-01] before minimal pumpWidget');
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: Text('binding-ready'))),
        ),
      );
      print('[AGENT04-ISOLATION-02] after minimal pumpWidget');
      expect(find.text('binding-ready'), findsOneWidget);
    },
    timeout: const Timeout(Duration(seconds: 15)),
  );

  testWidgets(
    'inventory workspace renders Arabic tabs and creates a warehouse',
    (tester) async {
      print('[AGENT04-UI-01] before database open');
      final database = await openFullSchemaInventoryDatabase();
      print('[AGENT04-UI-02] after database open');
      addTearDown(database.close);
      // The canonical schema fixture seeds the main branch with two warehouses.
      // Use an isolated empty branch so this UI test can assert the empty state
      // without deleting or mutating shared fixture data.
      const branchId = 'inventory-ui-empty-branch';
      await database.insert('branches', {
        'id': branchId,
        'code': 'INV-UI-EMPTY',
        'name': 'فرع اختبار واجهة المخزون',
      });
      final repository = InventoryRepository(database);
      print('[AGENT04-UI-03] repository created');

      print('[AGENT04-UI-04] before pumpWidget');
      tester.binding.addPostFrameCallback((_) {
        print('[AGENT04-TRACE] first post-frame callback executed');
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: InventoryScreen(repository: repository, branchId: branchId),
          ),
        ),
      );
      print('[AGENT04-UI-05] after pumpWidget');
      await _pumpInventoryFrames(tester);
      print('[AGENT04-UI-06] initial frames pumped');

      expect(find.text('إدارة المخزون'), findsOneWidget);
      expect(find.text('المستودعات'), findsOneWidget);
      expect(find.text('الأرصدة'), findsOneWidget);
      expect(find.text('الصلاحية'), findsOneWidget);
      expect(find.text('الحركات'), findsOneWidget);
      expect(find.text('لا توجد مستودعات لهذا الفرع'), findsOneWidget);

      print('[AGENT04-UI-07] before create warehouse tap');
      await tester.tap(find.text('مستودع جديد'));
      print('[AGENT04-UI-08] after create warehouse tap');
      await _pumpInventoryFrames(tester);
      print('[AGENT04-UI-09] before warehouse code entry');
      await tester.enterText(find.byType(TextField).at(0), 'UI-WH-01');
      print('[AGENT04-UI-10] after warehouse code entry');
      print('[AGENT04-UI-11] before warehouse name entry');
      await tester.enterText(find.byType(TextField).at(1), 'مستودع الواجهة');
      print('[AGENT04-UI-12] after warehouse name entry');
      print('[AGENT04-UI-13] before save tap');
      await tester.tap(find.text('حفظ'));
      print('[AGENT04-UI-14] after save tap');
      await _pumpInventoryFrames(tester);
      print('[AGENT04-UI-15] frames pumped after save');

      expect(find.text('مستودع الواجهة'), findsOneWidget);
      print('[AGENT04-UI-16] before repository warehouse read');
      expect(await repository.listWarehouses(branchId), hasLength(1));
      print('[AGENT04-UI-17] after repository warehouse read');
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}

Future<void> _pumpInventoryFrames(WidgetTester tester) async {
  // Pump a bounded number of frames; indeterminate progress indicators must
  // not make pumpAndSettle wait forever.
  for (var frame = 0; frame < 20; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
