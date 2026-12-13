import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/features/pos/domain/sale_amounts.dart';
import 'package:supermarket_erp/features/pos/domain/sale_cart.dart';

SaleCartLine line({
  String product = 'p1',
  String? unit = 'each',
  int quantity = 10000,
  String price = '2.0000',
  String cost = '1.0000',
  String discount = '0.0000',
}) =>
    SaleCartLine(
      productId: product,
      unitId: unit,
      unitName: 'حبة',
      quantityScaled: quantity,
      conversionFactorScaled: 10000,
      unitPrice: SaleMoney.parse(price),
      unitCostSnapshot: SaleMoney.parse(cost),
      discount: SaleMoney.parse(discount),
    );

void main() {
  group('SaleCart', () {
    test('adds matching product/unit lines and preserves distinct units', () {
      final cart = SaleCart.empty().add(line()).add(line(quantity: 20000));
      final split = cart.add(line(unit: 'box'));

      expect(cart.lineCount, 1);
      expect(cart.lines.single.quantityScaled, 30000);
      expect(split.lineCount, 2);
    });

    test('does not merge same product/unit with a different cost snapshot', () {
      final cart = SaleCart.empty().add(line());
      expect(
        () => cart.add(line(cost: '1.2500')),
        throwsA(isA<SaleCartException>()),
      );
    });

    test('updates and removes lines immutably', () {
      final original = SaleCart.empty().add(line());
      final updated = original.updateQuantity('p1::each', 25000);
      final removed = updated.remove('p1::each');

      expect(original.lines.single.quantityScaled, 10000);
      expect(updated.lines.single.quantityScaled, 25000);
      expect(removed.isEmpty, isTrue);
    });

    test('calculates cart totals with scaled integer quantity', () {
      final cart = SaleCart.empty().add(line(quantity: 25000));
      final totals = cart.totals(
        documentDiscount: SaleMoney.parse('0.5000'),
        payments: [SaleMoney.parse('4.5000')],
        hasCustomer: false,
      );

      expect(totals.subtotal, SaleMoney.parse('5.0000'));
      expect(totals.netTotal, SaleMoney.parse('4.5000'));
      expect(totals.isPaid, isTrue);
    });

    test('rejects zero quantity and invalid discount', () {
      expect(() => line(quantity: 0), throwsA(isA<SaleCartException>()));
      expect(
        () => line(discount: '2.0001'),
        throwsA(isA<SaleCartException>()),
      );
    });

    test('converts quantity to base units without floating point', () {
      final carton = SaleCartLine(
        productId: 'p1',
        unitId: 'carton',
        unitName: 'كرتون',
        quantityScaled: 15000,
        conversionFactorScaled: 120000,
        unitPrice: SaleMoney.parse('10'),
        unitCostSnapshot: SaleMoney.parse('7'),
      );

      expect(carton.baseQuantityScaled, 180000);
    });
  });
}
