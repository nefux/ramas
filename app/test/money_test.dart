import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/core/money.dart';

void main() {
  test('dólares siempre con US\$', () {
    expect(money(2074), r'US$2.074');
    expect(money(184, signed: true), r'+US$184');
    expect(money(-48), r'−US$48');
    expect(money(1234567), r'US$1.234.567');
    expect(money(2.4, signed: true), r'+US$2,40');
    expect(money(0, signed: true), r'US$0');
  });

  test('pesos con \$ y sin decimales', () {
    expect(ars(1075200), r'$1.075.200');
    expect(ars(1280.4), r'$1.280');
  });
}
