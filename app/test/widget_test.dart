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

  /// Finds the [Slider] inside the [Column] that contains [label].
  Finder sliderFor(String label) => find.descendant(
        of: find.ancestor(
          of: find.text(label),
          matching: find.byType(Column),
        ).first,
        matching: find.byType(Slider),
      );

  /// Taps at the position on a [Slider] that corresponds to [target].
  /// Accounts for the 12 px overlay-radius inset on each side of the track.
  Future<void> setSlider(WidgetTester t, Finder slider, double target) async {
    final w = t.widget<Slider>(slider);
    final frac = (target - w.min) / (w.max - w.min);
    final rect = t.getRect(slider);
    const inset = 12.0; // default RoundSliderOverlayShape radius
    final trackLeft = rect.left + inset;
    final trackWidth = rect.width - 2 * inset;
    await t.tapAt(Offset(trackLeft + trackWidth * frac, rect.center.dy));
    await t.pumpAndSettle();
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
      expect(find.textContaining('RESULTADO'), findsOneWidget);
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

  testWidgets(
    'límites editados se muestran en confirmación y quedan en el plan activo',
    (t) async {
      phone(t);
      await t.pumpWidget(const ProviderScope(child: RamasApp()));

      // ── 1. Abrir el editor desde un plan editable ──
      // planExamples[3] = 'Guardar US\$50 cada vez que me paguen'
      // → PlanRule(kind: saveFixed, value: 50, limit: 500, cushion: 200000)
      router.go('/plan/entendido', extra: r'Guardar US$50 cada vez que me paguen');
      await t.pumpAndSettle();
      expect(find.text('Así lo entendimos'), findsOneWidget);

      // ── 2. Editar «Límite por movimiento» a US$300 ──
      final limitSlider = sliderFor('Límite por movimiento');
      expect(limitSlider, findsOneWidget);
      await setSlider(t, limitSlider, 300);
      // The slider label should now show US$300.
      expect(find.text(r'US$300'), findsOneWidget);

      // ── 3. Editar «Nunca tocar (en pesos)» a $250.000 ──
      // The slider might be below the fold; scroll it into view first.
      await t.scrollUntilVisible(
        sliderFor('Nunca tocar (en pesos)'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      final cushionSlider = sliderFor('Nunca tocar (en pesos)');
      expect(cushionSlider, findsOneWidget);
      await setSlider(t, cushionSlider, 250000);
      expect(find.text(r'$250.000'), findsOneWidget);

      // ── 4. «Probar este plan» → pantalla de resultado ──
      await t.tap(find.text('Probar este plan'));
      await t.pumpAndSettle();
      expect(find.textContaining('RESULTADO'), findsOneWidget);

      // ── 5. «Activar mi plan» → abre hoja de confirmación ──
      await t.tap(find.text('Activar mi plan'));
      await t.pumpAndSettle();

      // ── 6. Verificar que la hoja muestra los valores editados ──
      // planRows: ('Límite por movimiento', money(300)) → 'US$300'
      //           ('Nunca tocar', '${ars(250000)} en pesos') → '$250.000 en pesos'
      expect(find.text('ACTIVAR'), findsOneWidget);
      expect(find.text(r'US$300'), findsWidgets);
      expect(find.text(r'$250.000 en pesos'), findsOneWidget);
      // Sanity: the defaults should NOT appear in the sheet.
      expect(find.text(r'US$500'), findsNothing);
      expect(find.text(r'$200.000 en pesos'), findsNothing);

      // ── 7. Confirmar la activación ──
      await t.tap(find.widgetWithText(FilledButton, 'Activar'));
      await t.pumpAndSettle();

      // ── 8. Verificar en «LO QUE TU AGENTE RESPETA» ──
      expect(find.text('LO QUE TU AGENTE RESPETA'), findsOneWidget);

      // The same edited values must appear in the active plan summary.
      expect(find.text(r'US$300'), findsWidgets);
      expect(find.text(r'$250.000 en pesos'), findsOneWidget);
      // And the defaults must not.
      expect(find.text(r'US$500'), findsNothing);
      expect(find.text(r'$200.000 en pesos'), findsNothing);
    },
  );
}
