import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/core/router.dart';
import 'package:ramas/data/api_repository.dart';
import 'package:ramas/data/app_error.dart';
import 'package:ramas/data/models.dart';
import 'package:ramas/data/repository.dart';
import 'package:ramas/main.dart';
import 'package:ramas/state/providers.dart';

/// Repo de ejemplo con belo controlable desde el test.
class FakeBeloRepo extends DemoRepository {
  FakeBeloRepo({
    this.connected = false,
    this.hasTokens = false,
    this.mode = 'demo',
  });
  bool connected, hasTokens;
  String mode;
  String? connectedTag;
  int syncs = 0, disconnects = 0, authUrls = 0;
  Object? approveError;

  @override
  Future<Account> account() async {
    final a = await super.account();
    return Account(
      pesos: a.pesos,
      dolares: a.dolares,
      rendimiento: a.rendimiento,
      rate: a.rate,
      mode: mode,
      belotag: connected ? connectedTag : null,
    );
  }

  @override
  Future<BeloStatus> beloStatus() async => BeloStatus(
    available: true,
    connected: connected,
    hasTokens: hasTokens,
    belotag: connectedTag,
  );

  @override
  Future<String> beloAuthUrl() async {
    authUrls++;
    return 'https://belo.example/authorize';
  }

  @override
  Future<void> beloConnect({String? belotag}) async {
    connected = true;
    mode = 'belo';
    connectedTag = belotag;
  }

  @override
  Future<BeloSync> beloSync() async {
    syncs++;
    return const BeloSync('Traje tus saldos de belo.', proposalsCreated: 0);
  }

  @override
  Future<void> beloDisconnect() async {
    disconnects++;
    connected = false;
    hasTokens = false;
    mode = 'live';
  }

  @override
  Future<AgentReply> askAgent(
    String question, {
    List<AgentChatMessage> history = const [],
    String? screenContext,
  }) async => const AgentReply(
    'Tenés **US\$500** en dólares.',
    agentUsed: true,
    mode: 'belo',
    tools: [('belo_get_balances', true, '12 monedas consultadas')],
  );

  @override
  Future<void> approve(String id) async {
    if (approveError != null) throw approveError!;
    return super.approve(id);
  }
}

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  Future<void> open(WidgetTester t, Repository repo, String path) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(repo)],
        child: const RamasApp(),
      ),
    );
    router.go(path);
    await t.pumpAndSettle();
  }

  test('modos: solo demo tiene simulador; belo se lee del backend', () {
    final belo = accountFromJson({
      'pesos': 1,
      'dolares': 2,
      'rendimiento': 3,
      'mode': 'belo',
      'belotag': '@ana',
    });
    expect(belo.isBelo, isTrue);
    expect(belo.isDemo, isFalse);
    expect(belo.belotag, '@ana');
    expect(accountFromJson({'mode': 'live'}).isDemo, isFalse);
    expect(accountFromJson({'mode': 'cualquiera'}).isDemo, isTrue);
  });

  testWidgets('sin la integración en el servidor: explica y no rompe', (
    t,
  ) async {
    phone(t);
    await open(t, DemoRepository(), '/belo');
    expect(
      find.text('Conectar belo todavía no está disponible'),
      findsOneWidget,
    );
  });

  testWidgets(
    'conectar: pide consentimiento, espera la autorización y conecta',
    (t) async {
      phone(t);
      final repo = FakeBeloRepo();
      await open(t, repo, '/belo');

      await t.enterText(find.byType(TextFormField), 'ana_perez');
      await t.tap(find.text('Conectar con belo'));
      await t.pumpAndSettle();
      expect(find.textContaining('marcá que estás de acuerdo'), findsOneWidget);

      await t.tap(find.byType(Checkbox));
      await t.tap(find.text('Conectar con belo'));
      // La espera tiene un indicador que gira: se avanza el tiempo a mano.
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(repo.authUrls, 1);
      expect(find.text('Esperando que autorices en belo…'), findsOneWidget);

      // Autorizó en belo: la app lo detecta y termina de conectar.
      repo.hasTokens = true;
      await t.tap(find.text('Ya autoricé'));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.pumpAndSettle();
      expect(repo.connectedTag, '@ana_perez');
      expect(repo.syncs, 1);
      expect(find.text('Traje tus saldos de belo.'), findsOneWidget);
    },
  );

  testWidgets('si ya autorizó antes, conecta sin abrir belo', (t) async {
    phone(t);
    final repo = FakeBeloRepo(hasTokens: true);
    await open(t, repo, '/belo');
    await t.tap(find.byType(Checkbox));
    await t.tap(find.text('Conectar con belo'));
    await t.pumpAndSettle();
    expect(repo.authUrls, 0);
    expect(repo.connected, isTrue);
    expect(find.textContaining('está conectado'), findsWidgets);
  });

  testWidgets('conectado: sincroniza y desconecta con confirmación', (t) async {
    phone(t);
    final repo = FakeBeloRepo(connected: true, mode: 'belo')
      ..connectedTag = '@ana';
    await open(t, repo, '/belo');
    expect(find.text('belo conectado'), findsOneWidget);

    await t.tap(find.text('Sincronizar ahora'));
    await t.pumpAndSettle();
    expect(repo.syncs, 1);

    await t.tap(find.text('Desconectar belo'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Desconectar'));
    await t.pumpAndSettle();
    expect(repo.disconnects, 1);
    expect(find.text('Conectar con belo'), findsOneWidget);
  });

  testWidgets('vuelta de belo con error: muestra el motivo como texto', (
    t,
  ) async {
    phone(t);
    await open(
      t,
      FakeBeloRepo(),
      '/belo?estado=error&motivo=belo%20no%20autoriz%C3%B3',
    );
    expect(find.text('belo no autorizó'), findsOneWidget);
  });

  testWidgets('después del registro se ofrece belo como opcional', (t) async {
    phone(t);
    await open(t, FakeBeloRepo(), '/empezar');
    expect(find.text('Conectá tu belo'), findsOneWidget);
    expect(find.text('Opcional'.toUpperCase()), findsOneWidget);
    await t.tap(find.text('Conectar belo'));
    await t.pumpAndSettle();
    expect(find.text('Ahora no, más tarde'), findsOneWidget);
  });

  testWidgets('modo belo: insignia, agente y sin simulador', (t) async {
    phone(t);
    final repo = FakeBeloRepo(connected: true, mode: 'belo')
      ..connectedTag = '@ana';
    await open(t, repo, '/inicio');
    expect(find.text('BELO'), findsOneWidget);
    expect(find.text('SIMULAR'), findsNothing);

    await t.tap(find.byKey(const ValueKey('agent-bubble')));
    await t.pumpAndSettle();
    await t.tap(find.text('¿Cuánto tengo en dólares?'));
    await t.pumpAndSettle();
    expect(find.textContaining('US\$500'), findsOneWidget);
    expect(find.text('12 monedas consultadas'), findsOneWidget);
  });

  testWidgets('aprobar en belo pendiente: ofrece abrir belo', (t) async {
    phone(t);
    final repo = FakeBeloRepo(connected: true, mode: 'belo')
      ..approveError = const AppError(
        'Aprobá la operación en la app de belo y volvé a tocar Aprobar.',
        kind: AppErrorKind.conflict,
        status: 409,
        code: 'awaiting_approval',
        link: 'https://belo.example/approve',
      );
    await open(t, repo, '/aprobar');
    await t.tap(find.widgetWithText(FilledButton, 'Aprobar'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('Aprobá la operación en la app de belo'),
      findsOneWidget,
    );
    expect(find.text('Abrir belo'), findsOneWidget);
  });
}
