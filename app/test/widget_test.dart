import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/main.dart';

void main() {
  testWidgets('bienvenida navega a inicio', (t) async {
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    await t.pumpAndSettle();
    await t.tap(find.text('Probar con cuenta de ejemplo'));
    await t.pumpAndSettle();
    expect(find.text('Inicio'), findsWidgets);
  });
}
