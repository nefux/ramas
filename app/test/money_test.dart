import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/core/money.dart';

void main() {
  test('formato de dinero', () {
    expect(money(2074), r'$2.074');
    expect(money(184, signed: true), r'+$184');
    expect(money(-48), r'−$48');
    expect(money(1234567), r'$1.234.567');
    expect(money(2.4, signed: true), r'+$2,40');
  });
}
