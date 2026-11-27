import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/core/router.dart';
import 'package:ramas/main.dart';

void main() {
  testWidgets('bienvenida navega a inicio', (t) async {
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    await t.pumpAndSettle();
    await t.tap(find.text('Probar con cuenta de ejemplo'));
    await t.pumpAndSettle();
    expect(find.text('Inicio'), findsWidgets);
  });

  testWidgets('aprobar una propuesta la pasa al historial', (t) async {
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    await t.pumpAndSettle();
    router.go('/aprobar'); // el router es global: el test anterior ya navegó
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Aprobar'));
    await t.pumpAndSettle();
    expect(
      find.text('Nada por aprobar. Te avisamos cuando llegue un cobro.'),
      findsOneWidget,
    );
  });
}
