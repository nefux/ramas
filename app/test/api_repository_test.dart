import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/data/api_repository.dart';
import 'package:ramas/data/app_error.dart';
import 'package:ramas/data/models.dart';

/// Servidor falso: responde según método + ruta y guarda lo que recibió.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.routes);
  final Map<String, (int, Object?) Function(RequestOptions)> routes;
  final calls = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(o);
    final key = '${o.method} ${o.uri.path}';
    final handler = routes[key];
    if (handler == null) {
      throw DioException.connectionError(
        requestOptions: o,
        reason: 'sin ruta $key',
      );
    }
    final (status, body) = handler(o);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _proposal = {
  'id': 'p_1',
  'title': r'Llegó tu cobro de US$1.200',
  'action': r'Guardar US$360 en dólares',
  'done_title': r'Guardaste US$360 en dólares',
  'rejected_title': r'No guardaste US$360',
  'lines': [
    {
      'label': 'Queda en pesos',
      'sub': 'para tus gastos',
      'amount': 840.0,
      'main': false,
    },
    {'label': 'A dólares', 'sub': 'tu plan', 'amount': 360.0, 'main': true},
  ],
  'reason': 'Tu plan dice: **guardar el 30 %**.',
  'rate': 1280.0,
  'expires_at': '2026-11-29T12:00:00Z',
  'd_pesos': -360.0,
  'd_dolares': 360.0,
  'd_rend': 0,
};

const _simulation = {
  'simulation_hash': 'abc123',
  'months': ['jun', 'jul'],
  'hecho': [1000, 1100],
  'con_plan': [1040, 1160],
  'scenarios': [
    {'label': 'Si el dólar sube', 'delta': 30},
  ],
};

(ApiRepository, FakeAdapter) build(
  Map<String, (int, Object?) Function(RequestOptions)> routes, {
  TokenSource? token,
}) {
  final adapter = FakeAdapter(routes);
  final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api'))
    ..httpClientAdapter = adapter;
  return (
    ApiRepository(dio: dio, token: token ?? ({refresh = false}) async => 'jwt'),
    adapter,
  );
}

void main() {
  test('lee la cuenta y manda el JWT', () async {
    final (repo, fake) = build({
      'GET /api/account': (_) => (
        200,
        {
          'pesos': 788.0,
          'dolares': 871.0,
          'rendimiento': 415.0,
          'rate': 1280.0,
          'mode': 'demo',
        },
      ),
    });
    final a = await repo.account();
    expect(a.total, 2074);
    expect(a.rate, 1280);
    expect(a.isDemo, isTrue);
    expect(fake.calls.single.headers['Authorization'], 'Bearer jwt');
  });

  test('lee cuenta live con username y check de disponibilidad', () async {
    final (repo, _) = build({
      'GET /api/account': (_) => (
        200,
        {
          'pesos': 0,
          'dolares': 0,
          'rendimiento': 0,
          'rate': 1280,
          'mode': 'live',
          'username': 'ana_ramas',
        },
      ),
    });
    final live = await repo.account();
    expect(live.isDemo, isFalse);
    expect(live.username, 'ana_ramas');
    expect(live.total, 0);

    final adapter = FakeAdapter({
      'GET /api/auth/username-available': (o) =>
          o.queryParameters['username'] == 'ana_ramas'
          ? (
              200,
              {
                'username': 'ana_ramas',
                'available': false,
                'reason': 'Ese nombre de usuario ya está en uso.',
              },
            )
          : (200, {'username': 'nueva', 'available': true, 'reason': null}),
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api'))
      ..httpClientAdapter = adapter;
    final taken = await checkUsernameAvailable('ana_ramas', dio: dio);
    expect(taken?.available, isFalse);
    expect(taken?.reason, contains('en uso'));

    final free = await checkUsernameAvailable('nueva', dio: dio);
    expect(free?.available, isTrue);

    // Sin conexión: devuelve null en vez de lanzar error.
    final offlineDio = Dio(BaseOptions(baseUrl: 'https://api.test/api'))
      ..httpClientAdapter = FakeAdapter({});
    expect(await checkUsernameAvailable('nueva', dio: offlineDio), isNull);
  });

  test('traduce propuestas, historial y planes', () async {
    final (repo, _) = build({
      'GET /api/proposals': (_) => (
        200,
        {
          'proposals': [_proposal],
        },
      ),
      'GET /api/history': (_) => (
        200,
        {
          'items': [
            {
              'id': 'h1',
              'day': '3 nov',
              'time': '09:20',
              'title': 'Guardaste',
              'sub': 'De tu cobro',
              'amount': 360.0,
              'status': 'done',
              'icon': 'guardar',
              'why': 'Tu plan',
              'kv': [
                {'key': 'Cuánto', 'value': r'US$360'},
              ],
              'tech': 'op',
            },
          ],
        },
      ),
      'GET /api/plans/active': (_) => (
        200,
        {
          'plan': {
            'rule': {
              'kind': 'save_goal',
              'value': 25.0,
              'limit': 500.0,
              'cushion': 200000.0,
              'goal': 3000.0,
            },
            'since': '1 oct',
            'paused': true,
          },
        },
      ),
      'GET /api/plans/past': (_) => (
        200,
        {
          'past_plans': [
            {
              'rule': {'kind': 'save_pct', 'value': 20},
              'since': '1 jun',
              'until': '30 sep',
            },
          ],
        },
      ),
    });
    final p = (await repo.proposals()).single;
    expect(p.amount, 360);
    expect(p.lines.first.$1, 'Queda en pesos');
    expect(p.expiresAt.isUtc, isFalse);

    final h = (await repo.history()).single;
    expect(h.status, HistoryStatus.done);
    expect(h.icon, HistoryIcon.guardar);
    expect(h.kv.single, ('Cuánto', r'US$360'));

    final plan = await repo.plan();
    expect(plan!.paused, isTrue);
    expect(
      plan.rule,
      const PlanRule(kind: RuleKind.saveGoal, value: 25, goal: 3000),
    );
    expect((await repo.pastPlans()).single.until, '30 sep');
  });

  test('sin plan activo devuelve null', () async {
    final (repo, _) = build({
      'GET /api/plans/active': (_) => (200, {'plan': null}),
    });
    expect(await repo.plan(), isNull);
  });

  test('activar usa el simulation_hash de la simulación', () async {
    final (repo, fake) = build({
      'POST /api/plans/simulate': (_) => (200, _simulation),
      'POST /api/plans/activate': (_) => (200, {'plan': null}),
    });
    final r = await repo.testPlan(PlanRule.demo);
    expect(r.ganancia, 60);
    expect(r.baselineLabel, 'Lo que hiciste');
    expect(r.dataSource, 'Cuenta de ejemplo · jun–nov');
    expect(r.rateSource, 'Dólar MEP · jun–nov');
    await repo.activate(PlanRule.demo);
    final body = fake.calls.last.data as Map;
    expect(body['simulation_hash'], 'abc123');
    expect((body['rule'] as Map)['kind'], 'save_pct');
  });

  test(
    'simulación conserva baseline_label, data_source y rate_source',
    () async {
      final (repo, _) = build({
        'POST /api/plans/simulate': (_) => (
          200,
          {
            ..._simulation,
            'baseline_label': 'Tus movimientos reales',
            'data_source': 'Extracto Banesco · jun–nov',
            'rate_source': 'Dólar oficial · jun–nov',
          },
        ),
      });
      final r = await repo.testPlan(PlanRule.demo);
      expect(r.baselineLabel, 'Tus movimientos reales');
      expect(r.dataSource, 'Extracto Banesco · jun–nov');
      expect(r.rateSource, 'Dólar oficial · jun–nov');
    },
  );

  test('activar sin simular antes, simula primero', () async {
    final (repo, fake) = build({
      'POST /api/plans/simulate': (_) => (200, _simulation),
      'POST /api/plans/activate': (_) => (200, {'plan': null}),
    });
    await repo.activate(PlanRule.demo);
    expect(fake.calls.map((c) => c.uri.path), [
      '/api/plans/simulate',
      '/api/plans/activate',
    ]);
  });

  test('aprobar manda idempotency_key', () async {
    final (repo, fake) = build({
      'POST /api/proposals/p_1/approve': (_) =>
          (200, {'status': 'executed', 'message': 'Listo'}),
    });
    await repo.approve('p_1');
    expect(
      (fake.calls.single.data as Map)['idempotency_key'],
      startsWith('p_1-'),
    );
  });

  test('un 409 llega con el mensaje del backend', () async {
    final (repo, _) = build({
      'POST /api/proposals/p_1/approve': (_) => (
        409,
        {
          'status': 'expired',
          'message': 'Esta propuesta venció. No se movió plata.',
        },
      ),
    });
    await expectLater(
      repo.approve('p_1'),
      throwsA(
        isA<AppError>()
            .having((e) => e.kind, 'kind', AppErrorKind.conflict)
            .having((e) => e.message, 'message', contains('venció')),
      ),
    );
  });

  test('sin conexión: error offline con mensaje simple', () async {
    final (repo, _) = build({});
    await expectLater(
      repo.account(),
      throwsA(
        isA<AppError>()
            .having((e) => e.kind, 'kind', AppErrorKind.offline)
            .having((e) => e.isConnection, 'isConnection', isTrue),
      ),
    );
  });

  test('un 401 pide un token nuevo y reintenta una vez', () async {
    var refreshed = false;
    final (repo, fake) = build(
      {
        'GET /api/account': (o) => o.headers['Authorization'] == 'Bearer nuevo'
            ? (200, {'pesos': 1, 'dolares': 2, 'rendimiento': 3, 'rate': 1000})
            : (401, {'detail': 'Tu sesión venció.'}),
      },
      token: ({refresh = false}) async {
        if (refresh) refreshed = true;
        return refreshed ? 'nuevo' : 'viejo';
      },
    );
    final a = await repo.account();
    expect(a.total, 6);
    expect(refreshed, isTrue);
    expect(fake.calls.length, 2);
  });

  test(
    'interpretar: no entendido → null; sin servidor → parser local',
    () async {
      final (repo, _) = build({
        'POST /api/plans/interpret': (_) => (
          200,
          {'understood': false, 'rule': null, 'ask': '¿Cuánto querés guardar?'},
        ),
      });
      expect(await repo.interpret('hola'), isNull);

      final (offline, _) = build({});
      expect(
        await offline.interpret('Guardar el 30 % de lo que cobro en dólares'),
        PlanRule.demo,
      );
    },
  );

  test('eventos del simulador devuelven el mensaje del backend', () async {
    final (repo, fake) = build({
      'POST /api/events/income': (_) =>
          (200, {'message': 'Llegó tu cobro.', 'proposals_created': 1}),
      'POST /api/events/rate': (_) => (
        200,
        {'message': 'El dólar subió.', 'rate': 1344, 'proposals_created': 0},
      ),
      'POST /api/events/tick': (_) => (
        200,
        {
          'message': 'Pasaron 7 días.',
          'proposals_expired': 0,
          'proposals_created': 0,
        },
      ),
    });
    expect(await repo.income(1200), 'Llegó tu cobro.');
    expect(await repo.rateChange(.05), 'El dólar subió.');
    expect(await repo.tick(7), 'Pasaron 7 días.');
    expect((fake.calls[0].data as Map)['amount_usd'], 1200);
    expect((fake.calls[1].data as Map)['delta_pct'], .05);
  });

  test('interpretRich lee warnings, reason, ask y suggestions; offline hace fallback', () async {
    final (repo, fake) = build({
      'POST /api/plans/interpret': (o) {
        final body = o.data as Map;
        if (body['text'] == 'algo raro') {
          return (
            200,
            {
              'understood': false,
              'rule': null,
              'reason': 'No especificaste porcentaje ni monto.',
              'ask': '¿Cuánto querés guardar de cada cobro?',
              'suggestions': [
                'Guardar el 30 % de lo que cobro en dólares',
                r'Guardar US$50 cada vez que me paguen',
              ],
            },
          );
        }
        return (
          200,
          {
            'understood': true,
            'rule': {
              'kind': 'save_pct',
              'value': 25,
              'limit': 500,
              'cushion': 200000,
              'goal': 0,
            },
            'warnings': ['Asumimos que es sobre tus cobros mensuales.'],
          },
        );
      },
    });

    final bad = await repo.interpretRich('algo raro', context: 'Inicio');
    expect(bad.understood, isFalse);
    expect(bad.rule, isNull);
    expect(bad.reason, contains('porcentaje'));
    expect(bad.ask, contains('Cuánto querés guardar'));
    expect(bad.suggestions.length, 2);
    expect((fake.calls.first.data as Map)['context'], 'Inicio');

    final good = await repo.interpretRich('guardar 25%');
    expect(good.understood, isTrue);
    expect(good.rule?.value, 25);
    expect(good.warnings, ['Asumimos que es sobre tus cobros mensuales.']);

    final (offline, _) = build({});
    final fallbackBad = await offline.interpretRich('comprar una bici');
    expect(fallbackBad.understood, isFalse);
    expect(fallbackBad.suggestions, isNotEmpty);
  });

  test(
    'interpretGoal lee opciones de IA y hace fallback local sin servidor',
    () async {
      final (repo, fake) = build({
        'POST /api/goals/interpret': (_) => (
          200,
          {
            'understood': true,
            'goal_label': 'Viaje a Bariloche',
            'amount_usd': 2000,
            'months': 8,
            'summary': 'Necesitás US\$250 por mes para llegar en 8 meses.',
            'warning': null,
            'ask': null,
            'used_ai': true,
            'options': [
              {
                'name': 'Ahorro mensual',
                'detail': 'Guardás el 25 % de cada cobro.',
                'rule': {'kind': 'save_goal', 'value': 25, 'goal': 2000},
              },
            ],
          },
        ),
      });

      final g = await repo.interpretGoal(
        'Juntar 2000 dolares en 8 meses para Bariloche',
      );
      expect(g.understood, isTrue);
      expect(g.goalLabel, 'Viaje a Bariloche');
      expect(g.amountUsd, 2000);
      expect(g.months, 8);
      expect(g.usedAi, isTrue);
      expect(g.options.single.rule.kind, RuleKind.saveGoal);
      expect((fake.calls.single.data as Map)['text'], contains('Bariloche'));

      final (offline, _) = build({});
      final local = await offline.interpretGoal(
        'Juntar US\$3.000 en 10 meses para viajar',
      );
      expect(local.understood, isTrue);
      expect(local.amountUsd, 3000);
      expect(local.months, 10);
      expect(local.usedAi, isFalse);
      expect(local.options.length, 3);
    },
  );

  test('askAgent manda history y screen_context y parsea mode, actions y suggestions', () async {
    final (repo, fake) = build({
      'POST /api/agent/ask': (_) => (
        200,
        {
          'reply': 'Tenés **US\$871** en dólares.',
          'agent_used': true,
          'mode': 'belo',
          'tools_used': [
            {'tool': 'belo_get_balances', 'ok': true, 'summary': '6 monedas'},
          ],
          'actions': [
            {
              'label': 'Armar por objetivo',
              'kind': 'navigate',
              'payload': {'path': '/plan/objetivo'},
            },
          ],
          'suggestions': ['¿Qué tengo en vaults?'],
        },
      ),
    });

    final r = await repo.askAgent(
      '¿Y en dólares?',
      history: [AgentChatMessage(role: 'user', content: 'Hola')],
      screenContext: 'Inicio',
    );
    expect(r.mode, 'belo');
    expect(r.agentUsed, isTrue);
    expect(r.tools.single.$3, '6 monedas');
    expect(r.actions.single.label, 'Armar por objetivo');
    expect(r.actions.single.payload['path'], '/plan/objetivo');
    expect(r.suggestions, ['¿Qué tengo en vaults?']);

    final sent = fake.calls.single.data as Map;
    expect(sent['screen_context'], 'Inicio');
    expect((sent['history'] as List).single['role'], 'user');
  });
}
