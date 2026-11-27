import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/core/router.dart';
import 'package:ramas/main.dart';

void main() {
  // Tamaño de teléfono: a 800x600 la app se encuadra en el marco de 400x560.
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  testWidgets('bienvenida navega a inicio', (t) async {
    phone(t);
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    await t.pumpAndSettle();
    await t.tap(find.text('Probar con cuenta de ejemplo'));
    await t.pumpAndSettle();
    expect(find.text('Inicio'), findsWidgets);
  });

  testWidgets('aprobar una propuesta la pasa al historial', (t) async {
    phone(t);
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

  testWidgets('activar un plan pide confirmación y lleva a Planes', (t) async {
    phone(t);
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    router.go('/plan/resultado');
    await t.pumpAndSettle();
    await t.tap(find.text('Activar mi plan'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Activar'));
    await t.pumpAndSettle();
    expect(find.text('LO QUE TU AGENTE RESPETA'), findsOneWidget);
  });

  testWidgets('doble toque en Aprobar aprueba una sola vez', (t) async {
    phone(t);
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    router.go('/aprobar');
    await t.pumpAndSettle();
    final btn = find.widgetWithText(FilledButton, 'Aprobar');
    await t.tap(btn);
    await t.tap(btn, warnIfMissed: false);
    await t.pumpAndSettle(); // un segundo approve lanzaría StateError
    expect(
      find.text('Nada por aprobar. Te avisamos cuando llegue un cobro.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'plan de punta a punta: escribir → entendido → editar → resultado',
    (t) async {
      phone(t);
      await t.pumpWidget(const ProviderScope(child: RamasApp()));
      router.go('/plan/nuevo');
      await t.pumpAndSettle();
      await t.tap(find.text('Guardar US\$50 cada vez que me paguen'));
      await t.pumpAndSettle();
      await t.tap(find.text('Entender mi plan'));
      await t.pumpAndSettle();
      expect(find.text('Así lo entendimos'), findsOneWidget);
      expect(find.text('Cada vez que cobrás'), findsOneWidget);
      // Sube el monto arrastrando el slider y prueba el plan editado.
      await t.drag(find.byType(Slider).first, const Offset(60, 0));
      await t.pumpAndSettle();
      await t.tap(find.text('Probar este plan'));
      await t.pumpAndSettle();
      expect(find.textContaining('cada vez que me paguen'), findsOneWidget);
      expect(find.textContaining('PASO 3 DE 3'), findsOneWidget);
    },
  );

  testWidgets('texto que no se entiende ofrece ejemplos', (t) async {
    phone(t);
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    router.go('/plan/entendido', extra: 'comprar una moto');
    await t.pumpAndSettle();
    expect(find.text('No entendí tu plan'), findsOneWidget);
    expect(find.text('Probar este plan'), findsNothing);
  });
}
