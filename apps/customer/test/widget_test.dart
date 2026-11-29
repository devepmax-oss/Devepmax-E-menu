import 'package:devepmax_customer/core/format.dart';
import 'package:devepmax_customer/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('el dinero se muestra en dólares', () {
    expect(formatMoney(12.5), r'$12.50');
    expect(parseMoney('3.99'), 3.99);
    expect(parseMoney(null), 0);
  });

  test('buscar sin acentos', () {
    expect(fold('Jalapeño Ácido'), 'jalapeno acido');
  });
}
