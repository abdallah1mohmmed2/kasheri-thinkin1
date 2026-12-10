import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/app.dart';

void main() {
  testWidgets('renders the Arabic dashboard shell', (tester) async {
    await tester.pumpWidget(const SupermarketErpApp());

    expect(find.text('نظام إدارة السوبرماركت'), findsOneWidget);
    expect(find.text('لوحة التحكم'), findsOneWidget);
    expect(find.text('نقطة البيع'), findsOneWidget);
    expect(find.text('المخزون'), findsOneWidget);
  });
}
