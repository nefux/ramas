import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/core/router.dart';
import 'package:ramas/main.dart';
import 'package:ramas/state/seen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  void size(WidgetTester t, Size s) {
    t.view.physicalSize = s;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  testWidgets('primera vez: el tutorial aparece, se recorre y no vuelve', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    size(t, const Size(390, 844));
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    router.go('/inicio');
    await t.pumpAndSettle();

    expect(find.text('CÓMO FUNCIONA · 1 DE 4'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await t.tap(find.text('Siguiente'));
      await t.pumpAndSettle();
    }
    expect(find.text('Cada plan es una rama'), findsOneWidget);
    await t.tap(find.text('Empezar'));
    await t.pumpAndSettle();
    expect(find.text('CÓMO FUNCIONA · 1 DE 4'), findsNothing);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('ramas_seen'), contains(Seen.onboarding));

    // Se puede volver a abrir desde "Cómo funciona".
    await t.tap(find.byTooltip('Cómo funciona'));
    await t.pumpAndSettle();
    expect(find.text('CÓMO FUNCIONA · 1 DE 4'), findsOneWidget);
    await t.tap(find.text('Saltar'));
    await t.pumpAndSettle();
    expect(find.text('CÓMO FUNCIONA · 1 DE 4'), findsNothing);
  });

  testWidgets('escritorio: el tutorial es un diálogo y se maneja con flechas', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    size(t, const Size(1440, 900));
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    router.go('/inicio');
    await t.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(find.text('CÓMO FUNCIONA · 2 DE 4'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pumpAndSettle();
    expect(find.text('CÓMO FUNCIONA · 1 DE 4'), findsOneWidget);
  });

  testWidgets('los tips aparecen una vez y se cierran con Entendido', (
    t,
  ) async {
    // Tutorial ya visto, tips no.
    SharedPreferences.setMockInitialValues({
      'ramas_seen': [Seen.onboarding],
    });
    size(t, const Size(390, 844));
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    router.go('/planes');
    await t.pumpAndSettle();
    expect(find.textContaining('¿Qué es una rama?'), findsOneWidget);
    await t.tap(find.text('Entendido'));
    await t.pumpAndSettle();
    expect(find.textContaining('¿Qué es una rama?'), findsNothing);

    router.go('/aprobar');
    await t.pumpAndSettle();
    expect(find.textContaining('Revisá qué se mueve'), findsOneWidget);
  });

  testWidgets('primeros pasos: se tildan solos y se pueden ocultar', (t) async {
    SharedPreferences.setMockInitialValues({
      'ramas_seen': [Seen.onboarding, Seen.tipResultado],
    });
    size(t, const Size(390, 844));
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    router.go('/inicio');
    await t.pumpAndSettle();
    expect(find.text('PRIMEROS PASOS · 1 DE 4'), findsOneWidget);

    // Probar un plan lo tilda.
    router.go('/plan/resultado');
    await t.pumpAndSettle();
    router.go('/inicio');
    await t.pumpAndSettle();
    expect(find.text('PRIMEROS PASOS · 2 DE 4'), findsOneWidget);

    await t.tap(find.text('Ocultar'));
    await t.pumpAndSettle();
    expect(find.textContaining('PRIMEROS PASOS'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    // Lo que ya estaba visto no se pierde al marcar algo nuevo.
    expect(
      prefs.getStringList('ramas_seen'),
      containsAll([Seen.onboarding, Seen.tipResultado, Seen.stepPlan]),
    );
  });

  testWidgets('después de registrarse: elegir un camino deja Inicio detrás', (
    t,
  ) async {
    size(t, const Size(390, 844));
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    router.go('/empezar');
    await t.pumpAndSettle();
    await t.tap(find.text('Quiero juntar para algo'));
    await t.pumpAndSettle();
    expect(find.text('¿Para qué querés juntar plata?'), findsOneWidget);
    await t.tap(find.byTooltip('Volver'));
    await t.pumpAndSettle();
    expect(find.text('HOLA · TU PLATA'), findsOneWidget);
  });
}
