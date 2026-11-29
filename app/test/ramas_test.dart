import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/core/router.dart';
import 'package:ramas/data/models.dart';
import 'package:ramas/data/plan_parser.dart';
import 'package:ramas/data/repository.dart';
import 'package:ramas/data/suggestions.dart';
import 'package:ramas/main.dart';
import 'package:ramas/state/providers.dart';
import 'package:ramas/ui/screens/plan_nuevo_screen.dart';
import 'package:ramas/ui/screens/plan_objetivo_screen.dart';
import 'package:ramas/ui/screens/plan_resultado_screen.dart';

void main() {
  test('entiende compra por cotización, compra periódica y meta', () {
    expect(
      parsePlan('Comprar dólares si baja de 1.200'),
      const PlanRule(kind: RuleKind.buyOnRate, value: 1200),
    );
    expect(
      parsePlan(r'Comprar US$100 todos los meses'),
      const PlanRule(kind: RuleKind.buyMonthly, value: 100),
    );
    expect(
      parsePlan(r'Juntar US$3.000 guardando el 25 %'),
      const PlanRule(kind: RuleKind.saveGoal, value: 25, goal: 3000),
    );
  });

  test('"guardar hasta la meta" deja de sumar al llegar', () async {
    final repo = DemoRepository();
    // 25 % de US$1.200 = US$300 por mes: la meta de US$600 se cumple en 2 meses.
    final r = await repo.testPlan(
      const PlanRule(kind: RuleKind.saveGoal, value: 25, goal: 600),
    );
    // Después de juntar la meta no compra más (lo ya guardado sigue al dólar).
    expect(r.steps.take(2).every((s) => s.usdMoved == 300), isTrue);
    expect(r.steps.skip(2).every((s) => s.usdMoved == 0), isTrue);
    expect(r.usdMoved, 600);
    expect(r.steps[2].action, contains('Meta cumplida'));
  });

  test('activar un plan guarda el anterior como rama pasada', () async {
    final repo = DemoRepository();
    final before = (await repo.pastPlans()).length;
    await repo.activate(const PlanRule(kind: RuleKind.buyMonthly, value: 100));
    final past = await repo.pastPlans();
    expect(past.length, before + 1);
    expect(past.first.rule, PlanRule.demo); // el más reciente primero
  });

  test('opciones por objetivo: 3 caminos y aviso si no alcanza', () {
    const p = Profile(income: 1200, incomeEvery: 'una vez por mes', spend: 840);
    final (ok, noWarning) = goalOptions('Un viaje', 2400, 12, p);
    expect(ok.length, 3);
    expect(noWarning, isNull);
    final (_, warning) = goalOptions('Algo grande', 10000, 6, p);
    expect(warning, isNotNull);
  });

  test('sugerencias con números calculados del perfil', () {
    const p = Profile(income: 1200, incomeEvery: 'una vez por mes', spend: 840);
    final s = suggestedPlans(p);
    expect(s.first.rule, const PlanRule(kind: RuleKind.savePct, value: 25));
    expect(s[1].rule.goal, 2500); // 3 meses de gastos, redondeado
    expect(s[2].rule.value, 180); // la mitad de lo que sobra
  });

  test(
    'cuenta sin ingresos (live en \$0): sugerencias y objetivo no rompen',
    () {
      const empty = Profile(
        income: 0,
        incomeEvery: 'una vez por mes',
        spend: 0,
      );
      expect(empty.hasIncome, isFalse);
      final s = suggestedPlans(empty);
      expect(s.length, 5);
      expect(s.first.rule.value, 20);

      final (opts, warning) = goalOptions(
        'Fondo de emergencia',
        2500,
        8,
        empty,
      );
      expect(opts.length, 3);
      expect(warning, isNull);
    },
  );

  test('parseGoalText extrae monto, meses e intención de texto libre', () {
    final p1 = parseGoalText(
      'Quiero juntar US\$3.000 en 10 meses para un viaje',
    );
    expect(p1?.amount, 3000);
    expect(p1?.months, 10);
    expect(p1?.goal, 'Quiero juntar US\$3.000 en 10 meses para un viaje');

    final p2 = parseGoalText('Proteger mis ahorros del dólar en 1 año');
    expect(p2?.goal, 'Protegerme del dólar');
    expect(p2?.months, 12);
    expect(p2?.amount, isNull);

    expect(parseGoalText('   '), isNull);
  });

  group('pantallas', () {
    void phone(WidgetTester t) {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
    }

    testWidgets('rama desde un plan pasado se compara con la original', (
      t,
    ) async {
      phone(t);
      await t.pumpWidget(const ProviderScope(child: RamasApp()));
      router.go('/planes');
      await t.pumpAndSettle();
      await t.dragUntilVisible(
        find.text('Crear rama desde acá'),
        find.byType(ListView).first,
        const Offset(0, -200),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Crear rama desde acá'));
      await t.pumpAndSettle();
      expect(find.textContaining('Sale de: tu plan del 1 jun'), findsOneWidget);
      await t.drag(find.byType(Slider).first, const Offset(80, 0));
      await t.pumpAndSettle();
      await t.tap(find.text('Probar y comparar con la original'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('RAMAS LADO A LADO'));
      expect(find.text('RAMAS LADO A LADO'), findsOneWidget);
    });

    testWidgets('el ojo oculta y muestra los montos', (t) async {
      phone(t);
      await t.pumpWidget(const ProviderScope(child: RamasApp()));
      router.go('/inicio');
      await t.pumpAndSettle();
      expect(find.text('US\$2.074'), findsOneWidget);
      final sem = t.ensureSemantics();
      await t.tap(find.byTooltip('Ocultar montos'));
      await t.pumpAndSettle();
      // El real desaparece; lo desenfocado es un número falso del mismo largo.
      expect(find.text('US\$2.074'), findsNothing);
      expect(find.text('US\$8.888'), findsOneWidget);
      expect(find.bySemanticsLabel('Monto oculto'), findsWidgets);
      await t.tap(find.byTooltip('Mostrar montos'));
      await t.pumpAndSettle();
      expect(find.text('US\$2.074'), findsOneWidget);
      sem.dispose();
    });

    testWidgets('no sé por dónde empezar: nosotros ponemos los números', (
      t,
    ) async {
      phone(t);
      await t.pumpWidget(const ProviderScope(child: RamasApp()));
      router.go('/inicio');
      await t.pumpAndSettle();
      await t.tap(find.text('No sé por dónde empezar'));
      await t.pumpAndSettle();
      expect(find.text('Te sugerimos los números'), findsOneWidget);
      await t.tap(find.text('Guardar el 25 % de lo que cobro en dólares'));
      await t.pumpAndSettle();
      expect(find.text('Estos son los números'), findsOneWidget);
      await t.tap(find.text('Probar este plan'));
      await t.pumpAndSettle();
      expect(find.textContaining('RESULTADO'), findsOneWidget);
    });

    testWidgets('ya sé lo que quiero: elegís el tipo y ponés tus números', (
      t,
    ) async {
      phone(t);
      await t.pumpWidget(const ProviderScope(child: RamasApp()));
      router.go('/inicio');
      await t.pumpAndSettle();
      await t.tap(find.text('Ya sé lo que quiero'));
      await t.pumpAndSettle();
      // En teléfono los tipos de plan están debajo de escribir.
      await t.scrollUntilVisible(
        find.text('Comprar dólares todos los meses'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(PlanNuevoScreen),
              matching: find.byType(Scrollable),
            )
            .last,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Comprar dólares todos los meses'));
      await t.pumpAndSettle();
      expect(find.text('Poné tus números'), findsOneWidget);
      await t.drag(find.byType(Slider).first, const Offset(60, 0));
      await t.pumpAndSettle();
      await t.tap(find.text('Probar este plan'));
      await t.pumpAndSettle();
      expect(find.textContaining('RESULTADO'), findsOneWidget);
      expect(
        find.text('RAMAS LADO A LADO'),
        findsNothing,
      ); // no se compara con un valor genérico
    });

    testWidgets('Inicio ofrece 3 caminos según lo que querés', (t) async {
      phone(t);
      await t.pumpWidget(const ProviderScope(child: RamasApp()));
      for (final (card, lands) in [
        ('Ya sé lo que quiero', 'CONTALO CON TUS PALABRAS'),
        ('Quiero juntar para algo', '¿Para qué querés juntar plata?'),
        ('No sé por dónde empezar', 'Te sugerimos los números'),
      ]) {
        router.go('/inicio');
        await t.pumpAndSettle();
        await t.tap(find.text(card));
        await t.pumpAndSettle();
        expect(find.text(lands), findsOneWidget, reason: card);
      }
      // Los links viejos a "Personalizá" siguen funcionando.
      router.go('/plan/personalizar');
      await t.pumpAndSettle();
      expect(find.text('O ELEGÍ UN TIPO DE PLAN'), findsOneWidget);
    });

    testWidgets('objetivo arma opciones, pasa por paso 2 y las compara', (
      t,
    ) async {
      phone(t);
      await t.pumpWidget(const ProviderScope(child: RamasApp()));
      router.go('/plan/objetivo');
      await t.pumpAndSettle();
      expect(find.text('CAMINOS POSIBLES'), findsOneWidget);

      // Elegir el segundo camino ("Compra periódica") y pasar al paso 2.
      await t.dragUntilVisible(
        find.text('Compra periódica'),
        find.byType(ListView).first,
        const Offset(0, -200),
      );
      await t.tap(find.text('Compra periódica'));
      await t.pumpAndSettle();

      await t.tap(find.text('Ajustar este camino'));
      await t.pumpAndSettle();
      expect(find.text('Paso 2 de 3 · Tu objetivo'), findsOneWidget);
      expect(find.text('Ajustá los números'), findsOneWidget);
      expect(find.text('Límite por movimiento'), findsOneWidget);
      expect(find.text('Nunca tocar (en pesos)'), findsOneWidget);

      // Ajustar un valor y continuar al resultado comparando con las demás opciones.
      await t.drag(find.byType(Slider).first, const Offset(40, 0));
      await t.pumpAndSettle();
      await t.tap(find.text('Probar y comparar opciones'));
      await t.pumpAndSettle();

      await t.ensureVisible(find.text('RAMAS LADO A LADO'));
      expect(find.text('RAMAS LADO A LADO'), findsOneWidget);
    });

    testWidgets('objetivo permite texto libre y ajusta monto y plazo', (
      t,
    ) async {
      phone(t);
      await t.pumpWidget(const ProviderScope(child: RamasApp()));
      router.go('/plan/objetivo');
      await t.pumpAndSettle();

      await t.enterText(
        find.byType(TextField),
        'Juntar US\$4.000 en 10 meses para cambiar la compu',
      );
      await t.pumpAndSettle();
      expect(
        find.text('Usamos US\$4.000 en 10 meses · ajustá abajo si querés.'),
        findsOneWidget,
      );
      expect(find.text('US\$4.000'), findsOneWidget);
      expect(find.text('10 meses'), findsOneWidget);
    });

    testWidgets(
      'resultado muestra baseline, fuente de datos y cotización dinámicos',
      (t) async {
        phone(t);
        final repo = _CustomSimRepo();
        await t.pumpWidget(
          ProviderScope(
            overrides: [repositoryProvider.overrideWithValue(repo)],
            child: const MaterialApp(home: PlanResultadoScreen(PlanRule.demo)),
          ),
        );
        await t.pumpAndSettle();
        expect(find.textContaining('Tus movimientos reales'), findsWidgets);
        expect(
          find.textContaining(
            'Extracto belo · jun–nov · Dólar MEP oficial · jun–nov.',
          ),
          findsOneWidget,
        );
      },
    );
  });
}

class _CustomSimRepo extends DemoRepository {
  @override
  Future<PlanResult> testPlan(PlanRule r) async => const PlanResult(
    months: ['jun', 'jul', 'ago', 'sep', 'oct', 'nov'],
    hecho: [1000, 1100, 1200, 1300, 1400, 1500],
    conPlan: [1040, 1160, 1280, 1400, 1520, 1650],
    scenarios: [('El dólar sube 10 %', 50)],
    baselineLabel: 'Tus movimientos reales',
    dataSource: 'Extracto belo · jun–nov',
    rateSource: 'Dólar MEP oficial · jun–nov',
  );
}
