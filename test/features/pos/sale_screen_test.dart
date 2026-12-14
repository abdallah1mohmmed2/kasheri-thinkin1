import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/features/pos/domain/sale_amounts.dart';
import 'package:supermarket_erp/features/pos/domain/sale_cart.dart';
import 'package:supermarket_erp/features/pos/presentation/sale_screen.dart';

void main() {
  SaleCartLine line() => SaleCartLine(
        productId: 'item-1',
        unitId: 'piece',
        unitName: 'حبة',
        quantityScaled: SaleMoney.scale,
        conversionFactorScaled: SaleMoney.scale,
        unitPrice: SaleMoney.parse('12.50'),
        unitCostSnapshot: SaleMoney.parse('8'),
      );

  testWidgets(
    'searches injected catalog and adds a product to the draft',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var searchedQuery = '';
      await tester.pumpWidget(
        MaterialApp(
          home: SaleScreen(
            searchProducts: (query) async {
              searchedQuery = query;
              return [PosProductOption(name: 'صنف تجريبي', line: line())];
            },
          ),
        ),
      );

      await tester.enterText(find.byType(TextField).at(1), '123456');
      await tester.tap(find.text('بحث'));
      await tester.pumpAndSettle();

      expect(searchedQuery, '123456');
      expect(find.text('صنف تجريبي'), findsOneWidget);

      await tester.tap(find.text('صنف تجريبي'));
      await tester.pumpAndSettle();

      expect(find.text('بنود الفاتورة (1)'), findsOneWidget);
      expect(find.textContaining('12.5000 YER'), findsWidgets);
      expect(
        find.text(
          'لم تُحفظ الفاتورة ولم تُسجّل دفعات أو حركة مخزون. الاعتماد النهائي ينتظر ربط المعاملة المشتركة.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'shows catalog errors without adding fake results',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SaleScreen(
            searchProducts: (_) async =>
                throw StateError('catalog unavailable'),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField).first, 'milk');
      await tester.tap(find.text('بحث'));
      await tester.pumpAndSettle();

      expect(
        find.text('تعذر البحث عن الأصناف. تحقق من مصدر الكتالوج.'),
        findsOneWidget,
      );
      expect(find.text('بنود الفاتورة (0)'), findsOneWidget);
    },
  );
}
