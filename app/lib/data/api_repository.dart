import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, AuthRetryableFetchException, Supabase;

import '../core/env.dart';
import 'app_error.dart';
import 'goal_parser.dart';
import 'models.dart';
import 'plan_parser.dart';
import 'repository.dart';

/// Da el JWT de la sesión. Con [refresh] fuerza uno nuevo (tras un 401).
typedef TokenSource = Future<String?> Function({bool refresh});

/// Sesión de Supabase: si no hay, entra con una cuenta anónima de ejemplo.
Future<String?> supabaseToken({bool refresh = false}) async {
  final auth = Supabase.instance.client.auth;
  try {
    var session = auth.currentSession;
    if (session != null && (refresh || session.isExpired)) {
      try {
        session = (await auth.refreshSession()).session;
      } on AuthException {
        session = null; // refresh vencido: arrancamos una sesión nueva
      }
    }
    session ??= (await auth.signInAnonymously()).session;
    return session?.accessToken;
  } on AuthRetryableFetchException {
    throw const AppError(
      'No pudimos conectarnos. Revisá tu conexión a internet.',
      kind: AppErrorKind.offline,
    );
  } on AuthException {
    throw const AppError(
      'No pudimos iniciar tu sesión. Probá de nuevo en unos segundos.',
      kind: AppErrorKind.session,
    );
  }
}

/// URL base absoluta: en web, `/api` se resuelve contra el dominio de la app.
String resolveApiBase(String base) {
  if (base.startsWith('http')) return base;
  return kIsWeb ? Uri.base.resolve(base).toString() : base;
}

/// [Repository] contra el backend FastAPI (`docs/api.md`). Flutter no recalcula dinero:
/// solo traduce JSON a modelos.
class ApiRepository implements Repository {
  ApiRepository({Dio? dio, TokenSource? token}) : _dio = dio ?? Dio() {
    _dio.options
      ..baseUrl = _dio.options.baseUrl.isEmpty
          ? resolveApiBase(Env.apiBase)
          : _dio.options.baseUrl
      ..connectTimeout = const Duration(seconds: 10)
      ..sendTimeout = kIsWeb ? null : const Duration(seconds: 15)
      ..receiveTimeout = const Duration(seconds: 25)
      ..contentType = Headers.jsonContentType
      ..responseType = ResponseType.json;
    _dio.interceptors.add(_AuthInterceptor(_dio, token ?? supabaseToken));
  }

  final Dio _dio;

  /// `simulation_hash` de cada regla simulada: hace falta para activarla.
  final _hashes = <PlanRule, String>{};

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, dynamic>? query,
  }) => _send(() => _dio.get<Object>(path, queryParameters: query));

  Future<Map<String, dynamic>> _post(
    String path, [
    Object? body,
    Options? options,
  ]) => _send(
    () => _dio.post<Object>(path, data: body ?? const {}, options: options),
  );

  /// belo + IA pueden tardar (el backend corta a los 15 s en chat): margen de 25 s.
  static final _slow = Options(receiveTimeout: const Duration(seconds: 25));

  Future<Map<String, dynamic>> _send(
    Future<Response<Object>> Function() call,
  ) async {
    try {
      final data = (await call()).data;
      if (data is Map<String, dynamic>) return data;
      throw const AppError(
        'El servidor respondió algo inesperado. Probá de nuevo.',
        kind: AppErrorKind.server,
      );
    } catch (e) {
      throw AppError.from(e);
    }
  }

  /// Verifica que el backend esté arriba y la sesión funcione.
  Future<void> ping() async {
    await _get('/health');
    await _get('/account');
  }

  @override
  Future<Account> account() async => accountFromJson(await _get('/account'));

  @override
  Future<Profile> profile() async {
    final j = await _get('/profile');
    return Profile(
      income: _num(j['income']),
      incomeEvery: '${j['income_every'] ?? 'mes'}',
      spend: _num(j['spend']),
      rate: _num(j['rate'], 1280),
    );
  }

  @override
  Future<List<Proposal>> proposals() async {
    final j = await _get('/proposals', query: {'status': 'pending'});
    return [for (final p in _list(j['proposals'])) proposalFromJson(p)];
  }

  @override
  Future<List<HistoryItem>> history() async {
    final j = await _get('/history');
    return [for (final h in _list(j['items'])) historyFromJson(h)];
  }

  @override
  Future<ActivePlan?> plan() async => _activePlan(await _get('/plans/active'));

  @override
  Future<List<PlanVersion>> pastPlans() async {
    final j = await _get('/plans/past');
    return [
      for (final p in _list(j['past_plans']))
        PlanVersion(
          ruleFromJson(_map(p['rule'])),
          since: '${p['since'] ?? ''}',
          until: '${p['until'] ?? 'hoy'}',
        ),
    ];
  }

  @override
  Future<void> approve(String id) => _post('/proposals/$id/approve', {
    // Un toque = una operación: si se reintenta, el backend no la repite.
    'idempotency_key': '$id-${DateTime.now().microsecondsSinceEpoch}',
  });

  @override
  Future<void> reject(String id) => _post('/proposals/$id/reject');

  /// Si el servidor no responde, se interpreta en el teléfono (mismas reglas).
  @override
  Future<PlanRule?> interpret(String text) async =>
      (await interpretRich(text)).rule;

  @override
  Future<InterpretResult> interpretRich(String text, {String? context}) async {
    try {
      final j = await _post('/plans/interpret', {
        'text': text,
        if (context != null && context.trim().isNotEmpty) 'context': context,
      });
      final understood = j['understood'] == true && j['rule'] != null;
      return InterpretResult(
        understood: understood,
        rule: understood ? ruleFromJson(_map(j['rule'])) : null,
        warnings: _strings(j['warnings']),
        reason: _optString(j['reason']),
        ask: _optString(j['ask']),
        suggestions: _strings(j['suggestions']),
      );
    } on AppError catch (e) {
      if (e.isConnection || e.kind == AppErrorKind.server) {
        final local = parsePlan(text);
        if (local != null) {
          return InterpretResult(
            understood: true,
            rule: local,
            warnings: local.warning == null ? const [] : [local.warning!],
          );
        }
        return const InterpretResult(
          understood: false,
          reason: 'No pude conectarme al servidor y el intérprete local no reconoció una regla exacta.',
          ask: 'Probá indicando un porcentaje, un monto en US\$, días para rendir o una cotización del dólar.',
          suggestions: planExamples,
        );
      }
      rethrow;
    }
  }

  @override
  Future<GoalInterpretResult> interpretGoal(String text) async {
    try {
      final j = await _post('/goals/interpret', {'text': text}, _slow);
      final opts = [
        for (final o in _list(j['options']))
          GoalOptionModel(
            name: '${o['name'] ?? ''}',
            detail: '${o['detail'] ?? ''}',
            rule: ruleFromJson(_map(o['rule'])),
          ),
      ];
      return GoalInterpretResult(
        understood: j['understood'] == true,
        goalLabel: '${j['goal_label'] ?? j['goalLabel'] ?? 'Tu objetivo'}',
        amountUsd: _num(j['amount_usd'] ?? j['amountUsd'], 2500).round(),
        months: _num(j['months'], 8).round().clamp(3, 24),
        summary: _optString(j['summary']),
        warning: _optString(j['warning']),
        ask: _optString(j['ask']),
        usedAi: j['used_ai'] == true || j['usedAi'] == true,
        options: opts,
      );
    } on AppError catch (e) {
      if (e.isConnection || e.kind == AppErrorKind.server) {
        Profile p;
        try {
          p = await profile();
        } catch (_) {
          p = const Profile(income: 0, incomeEvery: 'mes', spend: 0);
        }
        return interpretGoalLocally(text, p);
      }
      rethrow;
    }
  }

  @override
  Future<PlanResult> testPlan(PlanRule rule) async {
    final j = await _post('/plans/simulate', {'rule': ruleToJson(rule)});
    final hash = j['simulation_hash'];
    if (hash is String) _hashes[rule] = hash;
    return planResultFromJson(j);
  }

  @override
  Future<void> activate(PlanRule rule) async {
    // El backend solo activa reglas que se simularon antes.
    if (!_hashes.containsKey(rule)) await testPlan(rule);
    await _post('/plans/activate', {
      'rule': ruleToJson(rule),
      'simulation_hash': _hashes[rule],
    });
  }

  @override
  Future<void> setPaused(bool paused) =>
      _post('/plans/active/pause', {'paused': paused});

  @override
  Future<String> income(num amountUsd) async =>
      _message(await _post('/events/income', {'amount_usd': amountUsd}));

  @override
  Future<String> rateChange(double pct) async =>
      _message(await _post('/events/rate', {'delta_pct': pct}));

  @override
  Future<String> tick(int days) async =>
      _message(await _post('/events/tick', {'days': days}));

  /// Vuelve la cuenta de ejemplo del servidor al estado inicial.
  Future<void> resetDemo() async {
    await _post('/demo/reset');
    _hashes.clear();
  }

  // --- belo ---

  @override
  Future<BeloStatus> beloStatus() async {
    try {
      final j = await _get('/belo/status');
      return BeloStatus(
        available: true,
        connected: j['connected'] == true,
        hasTokens: j['has_tokens'] == true,
        belotag: j['belotag'] is String ? j['belotag'] as String : null,
      );
    } on AppError catch (e) {
      // Backend sin la integración todavía: el botón queda "pronto".
      if (e.status == 404 || e.status == 405) {
        return const BeloStatus.unavailable();
      }
      rethrow;
    }
  }

  @override
  Future<String> beloAuthUrl() async {
    final j = await _get('/belo/oauth/start');
    final url = j['auth_url'];
    if (url is! String || url.isEmpty) {
      throw const AppError(
        'No pudimos abrir belo. Probá de nuevo en unos segundos.',
        kind: AppErrorKind.server,
      );
    }
    return url;
  }

  @override
  Future<void> beloConnect({String? belotag}) => _post('/belo/connect', {
    if (belotag != null && belotag.isNotEmpty) 'belotag': belotag,
  }, _slow);

  @override
  Future<BeloSync> beloSync() async {
    final j = await _post('/belo/sync', const {}, _slow);
    return BeloSync(
      _message(j),
      proposalsCreated: _num(j['proposals_created']).toInt(),
    );
  }

  @override
  Future<void> beloDisconnect() => _post('/belo/disconnect');

  @override
  Future<AgentReply> askAgent(
    String question, {
    List<AgentChatMessage> history = const [],
    String? screenContext,
  }) async {
    final j = await _post('/agent/ask', {
      'question': question,
      if (history.isNotEmpty)
        'history': [
          for (final m in history) {'role': m.role, 'content': m.content},
        ],
      if (screenContext != null && screenContext.isNotEmpty)
        'screen_context': screenContext,
    }, _slow);
    return AgentReply(
      '${j['reply'] ?? ''}',
      agentUsed: j['agent_used'] == true,
      mode: switch (j['mode']) {
        'belo' => 'belo',
        'live' => 'live',
        _ => 'demo',
      },
      tools: [
        for (final t in _list(j['tools_used']))
          ('${t['tool'] ?? ''}', t['ok'] != false, '${t['summary'] ?? ''}'),
      ],
      actions: [
        for (final a in _list(j['actions']))
          AgentAction(
            label: '${a['label'] ?? ''}',
            kind: '${a['kind'] ?? 'navigate'}',
            payload: _map(a['payload']),
          ),
      ],
      suggestions: _strings(j['suggestions']),
    );
  }

  static String _message(Map<String, dynamic> j) =>
      '${j['message'] ?? 'Listo.'}';

  static ActivePlan? _activePlan(Map<String, dynamic> j) {
    final p = j['plan'];
    if (p is! Map) return null;
    return ActivePlan(
      ruleFromJson(_map(p['rule'])),
      since: '${p['since'] ?? ''}',
      paused: p['paused'] == true,
    );
  }
}

/// Pone el JWT en cada pedido y, si vence (401), pide uno nuevo y reintenta una vez.
class _AuthInterceptor extends QueuedInterceptor {
  _AuthInterceptor(this._dio, this._token);
  final Dio _dio;
  final TokenSource _token;

  static const _retried = 'ramas_retried';

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (options.path.endsWith('/health') || options.path.startsWith('/auth/')) {
      return handler.next(options);
    }
    try {
      final t = await _token();
      if (t != null) options.headers['Authorization'] = 'Bearer $t';
      handler.next(options);
    } catch (e) {
      handler.reject(
        DioException(requestOptions: options, error: AppError.from(e)),
        true,
      );
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    // Errores de sesión al pedir el token: llegan ya traducidos.
    if (err.error is AppError) return handler.next(err);
    final o = err.requestOptions;
    if (err.response?.statusCode != 401 || o.extra[_retried] == true) {
      return handler.next(err);
    }
    try {
      final t = await _token(refresh: true);
      if (t == null) return handler.next(err);
      o
        ..headers['Authorization'] = 'Bearer $t'
        ..extra[_retried] = true;
      handler.resolve(await _dio.fetch<Object>(o));
    } on DioException catch (e) {
      handler.next(e);
    } catch (_) {
      handler.next(err);
    }
  }
}

// ---------------------------------------------------------------------------
// JSON ↔ modelos (claves en snake_case, ver docs/api.md §2)
// ---------------------------------------------------------------------------

num _num(Object? v, [num fallback = 0]) => switch (v) {
  final num n => n,
  final String s => num.tryParse(s) ?? fallback,
  _ => fallback,
};

Map<String, dynamic> _map(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const {};

List<Map<String, dynamic>> _list(Object? v) =>
    v is List ? [for (final e in v) _map(e)] : const [];

List<String> _strings(Object? v) => v is List
    ? [
        for (final e in v)
          if ('$e'.trim().isNotEmpty) '$e'.trim(),
      ]
    : const [];

String? _optString(Object? v) =>
    v is String && v.trim().isNotEmpty ? v.trim() : null;

T _enum<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.where((e) => e.name == name).firstOrNull ?? fallback;

const _kinds = {
  'save_pct': RuleKind.savePct,
  'save_fixed': RuleKind.saveFixed,
  'yield_idle': RuleKind.yieldIdle,
  'convert_on_rate': RuleKind.convertOnRate,
  'buy_on_rate': RuleKind.buyOnRate,
  'buy_monthly': RuleKind.buyMonthly,
  'save_goal': RuleKind.saveGoal,
};

/// Los montos llegan como `30.0`; en la app se muestran como `30`.
num _clean(num v) => v == v.roundToDouble() ? v.round() : v;

Account accountFromJson(Map<String, dynamic> j) => Account(
  pesos: _num(j['pesos']),
  dolares: _num(j['dolares']),
  rendimiento: _num(j['rendimiento']),
  rate: _clean(_num(j['rate'], 1280)),
  // demo · live · belo (cualquier otro valor se trata como cuenta de ejemplo).
  mode: switch (j['mode']) {
    'live' => 'live',
    'belo' => 'belo',
    _ => 'demo',
  },
  username: j['username'] is String ? j['username'] as String : null,
  belotag: j['belotag'] is String ? j['belotag'] as String : null,
);

/// Resultado de `GET /api/auth/username-available`.
class UsernameCheck {
  const UsernameCheck({required this.available, this.reason});
  final bool available;

  /// Por qué no se puede, listo para mostrar (null si está disponible).
  final String? reason;
}

/// Consulta si un nombre de usuario está libre. Sin sesión (es público).
/// Devuelve null si no se pudo saber (sin conexión): el registro no se traba
/// por eso; igual lo verifica la base al crear la cuenta.
Future<UsernameCheck?> checkUsernameAvailable(
  String username, {
  Dio? dio,
}) async {
  final client =
      dio ??
      Dio(
        BaseOptions(
          baseUrl: resolveApiBase(Env.apiBase),
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
        ),
      );
  try {
    final res = await client.get<Object>(
      '/auth/username-available',
      queryParameters: {'username': username},
    );
    final j = res.data;
    if (j is! Map) return null;
    return UsernameCheck(
      available: j['available'] == true,
      reason: j['reason'] is String ? j['reason'] as String : null,
    );
  } on Object {
    return null;
  }
}

PlanRule ruleFromJson(Map<String, dynamic> j) => PlanRule(
  kind: _kinds[j['kind']] ?? RuleKind.savePct,
  value: _clean(_num(j['value'])),
  limit: _clean(_num(j['limit'], 500)),
  cushion: _clean(_num(j['cushion'], 200000)),
  goal: _clean(_num(j['goal'])),
);

Map<String, dynamic> ruleToJson(PlanRule r) => {
  'kind': _kinds.entries.firstWhere((e) => e.value == r.kind).key,
  'value': r.value,
  'limit': r.limit,
  'cushion': r.cushion,
  'goal': r.goal,
};

Proposal proposalFromJson(Map<String, dynamic> j) => Proposal(
  id: '${j['id']}',
  title: '${j['title'] ?? ''}',
  action: '${j['action'] ?? ''}',
  doneTitle: '${j['done_title'] ?? j['action'] ?? ''}',
  rejectedTitle: '${j['rejected_title'] ?? ''}',
  lines: [
    for (final l in _list(j['lines']))
      (
        '${l['label'] ?? ''}',
        '${l['sub'] ?? ''}',
        _clean(_num(l['amount'])),
        l['main'] == true,
      ),
  ],
  reason: '${j['reason'] ?? ''}',
  rate: _clean(_num(j['rate'], 1280)),
  expiresAt:
      DateTime.tryParse('${j['expires_at']}')?.toLocal() ??
      DateTime.now().add(const Duration(hours: 24)),
  dPesos: _num(j['d_pesos']),
  dDolares: _num(j['d_dolares']),
  dRend: _num(j['d_rend']),
);

HistoryItem historyFromJson(Map<String, dynamic> j) => HistoryItem(
  id: '${j['id']}',
  day: '${j['day'] ?? ''}',
  time: '${j['time'] ?? ''}',
  title: '${j['title'] ?? ''}',
  sub: '${j['sub'] ?? ''}',
  amount: _clean(_num(j['amount'])),
  status: _enum(HistoryStatus.values, j['status'], HistoryStatus.done),
  icon: _enum(HistoryIcon.values, j['icon'], HistoryIcon.plan),
  why: '${j['why'] ?? ''}',
  kv: [for (final kv in _list(j['kv'])) ('${kv['key']}', '${kv['value']}')],
  tech: '${j['tech'] ?? ''}',
);

PlanResult planResultFromJson(Map<String, dynamic> j) {
  List<num> nums(Object? v) => v is List ? [for (final e in v) _num(e)] : [];
  String text(Object? v, String fallback) =>
      v is String && v.trim().isNotEmpty ? v.trim() : fallback;
  return PlanResult(
    months: [for (final m in (j['months'] as List? ?? const [])) '$m'],
    hecho: nums(j['hecho']),
    conPlan: nums(j['con_plan']),
    scenarios: [
      for (final s in _list(j['scenarios']))
        ('${s['label'] ?? ''}', _num(s['delta'])),
    ],
    baselineLabel: text(j['baseline_label'], 'Lo que hiciste'),
    dataSource: text(j['data_source'], 'Cuenta de ejemplo · jun–nov'),
    rateSource: text(j['rate_source'], 'Dólar MEP · jun–nov'),
    rates: nums(j['rates']),
    steps: [
      for (final m in _list(j['detail']))
        PlanStep(
          month: '${m['month'] ?? ''}',
          rate: _num(m['rate']),
          rateClose: _num(m['rate_close'], _num(m['rate'])),
          rateChangePct: _num(m['rate_change_pct']),
          action: m['action'] is String && (m['action'] as String).isNotEmpty
              ? m['action'] as String
              : null,
          usdMoved: _num(m['usd_moved']),
          delta: _num(m['delta']),
          note: '${m['note'] ?? ''}',
        ),
    ],
    summary: text(j['summary'], ''),
    insights: [
      for (final i in (j['insights'] as List? ?? const []))
        if ('$i'.trim().isNotEmpty) '$i'.trim(),
    ],
    usdMoved: _num(j['usd_moved']),
    activeMonths: _num(j['active_months']).toInt(),
  );
}
