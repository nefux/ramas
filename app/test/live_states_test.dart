import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/data/app_error.dart';
import 'package:ramas/data/models.dart';
import 'package:ramas/data/repository.dart';
import 'package:ramas/state/providers.dart';
import 'package:ramas/state/seen.dart';
import 'package:ramas/ui/components/states.dart';
import 'package:ramas/ui/screens/aprobar_screen.dart';
import 'package:ramas/ui/screens/historial_screen.dart';
import 'package:ramas/ui/screens/inicio_screen.dart';
import 'package:ramas/ui/screens/plan_objetivo_screen.dart';
import 'package:ramas/ui/screens/plan_opciones_screen.dart';
import 'package:ramas/ui/screens/planes_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cuenta real recién creada (`mode: 'live'`, saldos en $0, sin plan ni cobros).
class LiveEmptyRepository extends DemoRepository {
  @override
  Future<Account> account() async => const Account(
    pesos: 0,
    dolares: 0,
    rendimiento: 0,
    mode: 'live',
    username: 'ana_ramas',
  );

  @override
  Future<Profile> profile() async =>
      const Profile(income: 0, incomeEvery: 'una vez por mes', spend: 0);

  @override
  Future<ActivePlan?> plan() async => null;

  @override
  Future<List<PlanVersion>> pastPlans() async => const [];

  @override
  Future<List<Proposal>> proposals() async => const [];

  @override
  Future<List<HistoryItem>> history() async => const [];
}

/// Repositorio que nunca responde (mantiene los estados de carga / skeletons).
class PendingRepository extends DemoRepository {
  final _acc = Completer<Account>();
  final _plan = Completer<ActivePlan?>();
  final _props = Completer<List<Proposal>>();
  final _hist = Completer<List<HistoryItem>>();
  final _prof = Completer<Profile>();

  @override
  Future<Account> account() => _acc.future;
  @override
  Future<ActivePlan?> plan() => _plan.future;
  @override
  Future<List<Proposal>> proposals() => _props.future;
  @override
  Future<List<HistoryItem>> history() => _hist.future;
  @override
  Future<Profile> profile() => _prof.future;
}

class _OfflineNotifier extends DataSourceNotifier {
  @override
  DataSource build() => const DataSource(DataMode.api);
}

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'ramas_seen': [
        Seen.onboarding,
        Seen.tipResultado,
        Seen.tipAprobar,
        Seen.tipRamas,
      ],
    });
  });

  testWidgets('skeletons visibles mientras cargan las pantallas', (t) async {
    phone(t);
    final pending = PendingRepository();
    for (final screen in const [
      InicioScreen(),
      PlanesScreen(),
      AprobarScreen(),
      HistorialScreen(),
    ]) {
      await t.pumpWidget(
        ProviderScope(
          overrides: [repositoryProvider.overrideWithValue(pending)],
          child: MaterialApp(home: screen),
        ),
      );
      await t.pump();
      expect(
        find.byType(Skeleton),
        findsOneWidget,
        reason: screen.runtimeType.toString(),
      );
      expect(find.byType(SkeletonBox), findsWidgets);
    }
  });

  testWidgets('cuenta live en \$0: oculta simulador y cubre estados vacíos', (
    t,
  ) async {
    phone(t);
    final live = LiveEmptyRepository();

    await t.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(live)],
        child: const MaterialApp(home: InicioScreen()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('SIMULAR'), findsNothing);
    expect(find.text('sin saldo'), findsOneWidget);
    expect(find.text('ARMÁ TU PLAN'), findsOneWidget);

    await t.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(live)],
        child: const MaterialApp(home: AprobarScreen()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('MODO DEMO'), findsNothing);
    expect(find.text('Todo al día'), findsOneWidget);
    expect(find.text('Armar mi primer plan'), findsOneWidget);

    await t.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(live)],
        child: const MaterialApp(home: PlanesScreen()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Aún no tenés un plan'), findsOneWidget);

    await t.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(live)],
        child: const MaterialApp(home: HistorialScreen()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Todavía no hay movimientos'), findsOneWidget);

    await t.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(live)],
        child: const MaterialApp(home: PlanSugeridosScreen()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Te damos ideas iniciales'), findsOneWidget);

    await t.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(live)],
        child: const MaterialApp(home: PlanObjetivoScreen()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('CAMINOS POSIBLES'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('sin conexión en modo API deja pasar a la cuenta de ejemplo', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(
      ProviderScope(
        overrides: [dataSourceProvider.overrideWith(_OfflineNotifier.new)],
        child: MaterialApp(
          home: Scaffold(
            body: ErrorState(
              error: const AppError(
                'No pudimos conectarnos.',
                kind: AppErrorKind.offline,
              ),
              onRetry: () {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Seguir con la cuenta de ejemplo'), findsOneWidget);
    await t.tap(find.text('Seguir con la cuenta de ejemplo'));
    await t.pumpAndSettle();

    final container = ProviderScope.containerOf(
      t.element(find.byType(ErrorState)),
    );
    expect(container.read(dataSourceProvider).isFallback, isTrue);
  });
}
