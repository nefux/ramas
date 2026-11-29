import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/core/router.dart';
import 'package:ramas/data/app_error.dart';
import 'package:ramas/data/models.dart';
import 'package:ramas/data/repository.dart';
import 'package:ramas/main.dart';
import 'package:ramas/state/providers.dart';
import 'package:ramas/ui/components/brand.dart';
import 'package:ramas/ui/components/desk.dart';

class _RichNotUnderstoodRepo extends DemoRepository {
  @override
  Future<InterpretResult> interpretRich(String text, {String? context}) async {
    if (text.contains('25')) {
      return const InterpretResult(
        understood: true,
        rule: PlanRule(kind: RuleKind.savePct, value: 25),
        warnings: ['Asumimos que se aplica a cada cobro mensual.'],
      );
    }
    return const InterpretResult(
      understood: false,
      reason: 'No dijiste cuánto querés separar ni en qué moneda.',
      ask: '¿Qué porcentaje o monto fijo querés guardar cada vez que cobrás?',
      suggestions: [
        'Guardar el 30 % de lo que cobro en dólares',
        'Poner a rendir lo que no use en 7 días',
      ],
    );
  }

  @override
  Future<GoalInterpretResult> interpretGoal(
    String text,
  ) async => const GoalInterpretResult(
    understood: true,
    goalLabel: 'Viaje al sur',
    amountUsd: 3500,
    months: 14,
    summary:
        'Con tus cobros podés separar US\$250 por mes para llegar tranquilo.',
    usedAi: true,
    options: [
      GoalOptionModel(
        name: 'Ahorro escalonado IA',
        detail: 'Separás el 25 % de cada cobro hasta juntar US\$3.500.',
        rule: PlanRule(kind: RuleKind.saveGoal, value: 25, goal: 3500),
      ),
      GoalOptionModel(
        name: 'Compra mensual fija',
        detail: 'Comprás US\$250 por mes.',
        rule: PlanRule(kind: RuleKind.buyMonthly, value: 250),
      ),
    ],
  );
}

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  void desktop(WidgetTester t) {
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  testWidgets('asistente multi-turno funciona en modo demo desde Inicio', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    router.go('/inicio');
    await t.pumpAndSettle();

    // En modo demo (no-Belo) el botón del asistente también está visible.
    final chatBtn = find.byKey(const ValueKey('agent-bubble'));
    expect(chatBtn, findsOneWidget);
    await t.tap(chatBtn);
    await t.pumpAndSettle();

    expect(find.text('Cuenta simulada · Demo'), findsOneWidget);

    // Primer turno tocando una sugerencia.
    await t.tap(find.text('¿Cuánto tengo en dólares?'));
    await t.pumpAndSettle();
    expect(find.textContaining('USDT'), findsOneWidget);
    expect(find.text('Armar por objetivo'), findsOneWidget);

    // Segundo turno escribiendo en el campo de texto.
    await t.enterText(find.byType(TextField), '¿Cómo funciona Ramas?');
    await t.tap(find.byTooltip('Preguntar'));
    await t.pumpAndSettle();
    expect(find.textContaining('3 pasos simples'), findsOneWidget);

    // Nueva charla limpia la conversación (en teléfono muestra etiqueta corta "Nueva").
    await t.tap(find.byTooltip('Nueva charla'));
    await t.pumpAndSettle();
    expect(find.text('IDEAS PARA ARRANCAR'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('RichNote renderiza **negritas** e *itálicas* sin asteriscos', (
    t,
  ) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RichNote('Plan **activo** y *"Guardar el 20 %"*'),
        ),
      ),
    );
    final rich = t.widget<Text>(find.byType(Text));
    final plain = rich.textSpan!.toPlainText();
    expect(plain, 'Plan activo y "Guardar el 20 %"');
    expect(plain.contains('*'), isFalse);
  });

  testWidgets(
    'no entendido: muestra ask de la IA, deja reintentar inline y mantiene aside en paso 0',
    (t) async {
      desktop(t);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(_RichNotUnderstoodRepo()),
          ],
          child: const RamasApp(),
        ),
      );
      router.go('/plan/entendido', extra: 'sas');
      await t.pumpAndSettle();

      expect(find.text('No entendí tu plan'), findsOneWidget);
      expect(
        find.text(
          '¿Qué porcentaje o monto fijo querés guardar cada vez que cobrás?',
        ),
        findsOneWidget,
      );
      expect(find.text('Falta ajustar tu idea'), findsOneWidget);

      // El aside debe marcar el paso 0 como actual, no el paso 1.
      final timeline = t.widget<DeskTimeline>(find.byType(DeskTimeline));
      expect(timeline.steps[0].current, isTrue);
      expect(timeline.steps[1].current, isFalse);

      // Reintento inline con aclaración.
      await t.enterText(find.byType(TextField), 'guardar 25%');
      await t.pumpAndSettle();
      await t.tap(find.text('Reintentar'));
      await t.pumpAndSettle();

      expect(find.text('Así lo entendimos'), findsOneWidget);
      expect(
        find.text('Asumimos que se aplica a cada cobro mensual.'),
        findsOneWidget,
      );
      final timelineAfter = t.widget<DeskTimeline>(find.byType(DeskTimeline));
      expect(timelineAfter.steps[1].current, isTrue);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'objetivo permite Interpretar con IA y aplica opciones sugeridas',
    (t) async {
      phone(t);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(_RichNotUnderstoodRepo()),
          ],
          child: const RamasApp(),
        ),
      );
      router.go('/plan/objetivo');
      await t.pumpAndSettle();

      await t.enterText(
        find.byType(TextField),
        'Quiero viajar al sur el año que viene',
      );
      await t.pumpAndSettle();

      await t.tap(find.text('Interpretar con IA'));
      await t.pumpAndSettle();

      expect(
        find.text(
          'Con tus cobros podés separar US\$250 por mes para llegar tranquilo.',
        ),
        findsOneWidget,
      );
      expect(find.text('US\$3.500'), findsOneWidget);
      expect(find.text('14 meses'), findsOneWidget);
      await t.dragUntilVisible(
        find.text('Ahorro escalonado IA'),
        find.byType(ListView).first,
        const Offset(0, -200),
      );
      expect(find.text('Ahorro escalonado IA'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  test(
    'asistente en cuenta demo cae al respaldo local si el backend da timeout',
    () async {
      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(_TimeoutRepo()),
          isDemoProvider.overrideWithValue(true),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(agentMessagesProvider.notifier)
          .send('¿Cuánto tengo en dólares?');
      final chat = container.read(agentMessagesProvider);
      expect(chat.loading, isFalse);
      expect(chat.error, isNull);
      expect(chat.messages.length, 2);
      expect(chat.messages.last.role, 'assistant');
      expect(chat.messages.last.content, contains('USDT'));
    },
  );
}

class _TimeoutRepo implements Repository {
  @override
  Future<AgentReply> askAgent(
    String question, {
    List<AgentChatMessage> history = const [],
    String? screenContext,
  }) => Future.error(const AppError('Timeout', kind: AppErrorKind.timeout));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
