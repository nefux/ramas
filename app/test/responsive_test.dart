import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/core/router.dart';
import 'package:ramas/main.dart';
import 'package:ramas/ui/components/desk.dart';

/// Un tamaño por clase de ventana de Material 3.
const sizes = {
  'teléfono': Size(390, 844),
  'tablet parada': Size(768, 1024),
  'tablet acostada': Size(1024, 768),
  'laptop': Size(1440, 900),
  'monitor 2560': Size(2560, 1440),
};

const routes = [
  '/',
  '/inicio',
  '/planes',
  '/aprobar',
  '/historial',
  '/plan/nuevo',
  '/plan/entendido',
  '/plan/resultado',
  '/plan/rama',
  '/plan/sugeridos',
  '/plan/personalizar',
  '/plan/objetivo',
];

void main() {
  for (final MapEntry(key: name, value: size) in sizes.entries) {
    testWidgets('todas las pantallas se arman sin desbordes · $name', (
      t,
    ) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(const ProviderScope(child: RamasApp()));
      for (final r in routes) {
        router.go(r);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: '$r en $name');
      }
    });
  }

  testWidgets('teléfono: barra abajo; tablet: riel; laptop: riel con nombres', (
    t,
  ) async {
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(const ProviderScope(child: RamasApp()));

    t.view.physicalSize = const Size(390, 844);
    router.go('/inicio');
    await t.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    t.view.physicalSize = const Size(768, 1024);
    await t.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(
      t.widget<NavigationRail>(find.byType(NavigationRail)).extended,
      isFalse,
    );

    t.view.physicalSize = const Size(1440, 900);
    await t.pumpAndSettle();
    expect(
      t.widget<NavigationRail>(find.byType(NavigationRail)).extended,
      isTrue,
    );
    // Laptop: navegar desde el riel.
    await t.tap(find.text('Historial'));
    await t.pumpAndSettle();
    expect(find.text('Todo lo que hizo tu agente'), findsOneWidget);
  });

  testWidgets('el panel de escritorio solo aparece en pantallas anchas', (
    t,
  ) async {
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(const ProviderScope(child: RamasApp()));

    t.view.physicalSize = const Size(390, 844);
    router.go('/inicio');
    await t.pumpAndSettle();
    expect(find.text('ÚLTIMOS MOVIMIENTOS'), findsNothing);

    t.view.physicalSize = const Size(1440, 900);
    await t.pumpAndSettle();
    expect(find.text('ÚLTIMOS MOVIMIENTOS'), findsOneWidget);
    expect(find.text('TU PLAN'), findsOneWidget);

    // Historial: los filtros pasan al panel (no hay chips repetidos).
    router.go('/historial');
    await t.pumpAndSettle();
    expect(find.text('MOSTRAR'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
  });

  testWidgets(
    'escritorio: elegir una propuesta de la lista muestra su detalle',
    (t) async {
      addTearDown(t.view.reset);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1440, 900);
      await t.pumpWidget(const ProviderScope(child: RamasApp()));
      router.go('/inicio');
      await t.pumpAndSettle();
      // Dos propuestas: la inicial y una por un cobro nuevo del simulador.
      await t.tap(find.text('SIMULAR'));
      await t.pumpAndSettle();
      await t.tap(find.text('Entra mi cobro'));
      await t.pumpAndSettle();
      router.go('/aprobar');
      await t.pumpAndSettle();
      expect(find.text('PENDIENTES · 2'), findsOneWidget);
      expect(find.text('1 DE 2'), findsOneWidget);
      await t.tap(find.byType(DeskTile).at(1));
      await t.pumpAndSettle();
      expect(find.text('2 DE 2'), findsOneWidget);
    },
  );
}
