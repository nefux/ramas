import '../core/money.dart';
import 'app_error.dart';
import 'models.dart';
import 'plan_parser.dart';

/// Contrato de datos. Hoy lo implementa [DemoRepository]; luego un `ApiRepository`
/// (dio + JWT) con los endpoints del §3.2. Flutter nunca recalcula dinero.
abstract class Repository {
  Future<Account> account();
  Future<List<Proposal>> proposals();
  Future<List<HistoryItem>> history();
  Future<ActivePlan?> plan();

  /// Planes que estuvieron activos antes (ramas pasadas), del más reciente al más viejo.
  Future<List<PlanVersion>> pastPlans();

  /// Ingreso, frecuencia y gasto promedio, calculados de tus movimientos.
  Future<Profile> profile();
  Future<void> approve(String id);
  Future<void> reject(String id);

  /// `POST /api/plans/interpret`: texto libre → regla (null si no se entiende).
  Future<PlanRule?> interpret(String text);

  /// `POST /api/plans/simulate`: la regla contra los últimos 6 meses.
  Future<PlanResult> testPlan(PlanRule rule);
  Future<void> activate(PlanRule rule);
  Future<void> setPaused(bool paused);

  /// Eventos del simulador (`/api/events/*`). Devuelven qué pasó, en simple.
  Future<String> income(num amountUsd);
  Future<String> rateChange(double pct);
  Future<String> tick(int days);

  // --- belo (docs/belo-guide.md) ---

  /// Estado de la conexión. Si el backend no tiene belo: [BeloStatus.unavailable].
  Future<BeloStatus> beloStatus();

  /// Link para autorizar Ramas en belo (se abre en el navegador).
  Future<String> beloAuthUrl();

  /// Pasa la cuenta a modo belo (necesita haber autorizado antes).
  Future<void> beloConnect({String? belotag});

  /// Trae saldos reales de belo, evalúa el plan y crea propuestas si toca.
  Future<BeloSync> beloSync();

  Future<void> beloDisconnect();

  /// Pregunta en lenguaje natural sobre tu cuenta.
  Future<AgentReply> askAgent(String question);
}

/// Error de belo cuando no hay servidor (cuenta de ejemplo local).
const _noBelo = AppError(
  'Conectar belo necesita conexión con el servidor. Probá más tarde.',
  kind: AppErrorKind.offline,
);

/// Datos de ejemplo de los últimos 6 meses (cobro de $1.200 el día 3).
const _months = ['jun', 'jul', 'ago', 'sep', 'oct', 'nov'];
const _hecho = [1320, 1450, 1530, 1650, 1770, 1890];

/// Ganancia mes a mes de "guardar el 30 %": el dólar subió casi todos los meses.
const _base30 = [42, 18, -12, 61, 35, 40];

/// Cuenta de ejemplo en memoria.
class DemoRepository implements Repository {
  Account _acc = const Account(pesos: 788, dolares: 871, rendimiento: 415);
  num _rate = 1280;
  ActivePlan? _plan = const ActivePlan(PlanRule.demo, since: '1 oct');
  final _past = <PlanVersion>[
    const PlanVersion(
      PlanRule(kind: RuleKind.savePct, value: 20),
      since: '1 jun',
      until: '30 sep',
    ),
  ];

  /// Lo aprobado hacia la meta del plan "guardar hasta juntar".
  num _goalSaved = 0;
  int _seq = 0;

  final _proposals = <Proposal>[];
  final _history = <HistoryItem>[
    const HistoryItem(
      id: 'h6',
      day: '1 oct',
      time: '21:10',
      title: 'Activaste tu plan',
      sub: '"Guardar el 30 % de lo que cobro en dólares"',
      amount: 0,
      status: HistoryStatus.plan,
      icon: HistoryIcon.plan,
      why: 'Antes de activarlo viste qué habría pasado: **+US\$184 en 6 meses**. Podés pausarlo cuando quieras.',
      kv: [
        ('Límite por movimiento', 'US\$500'),
        ('Nunca tocar', '\$200.000 en pesos'),
      ],
      tech: 'plan v1 · regla validada',
    ),
    const HistoryItem(
      id: 'h5',
      day: '3 oct',
      time: '09:05',
      title: 'Guardaste US\$360 en dólares',
      sub: 'De tu cobro de US\$1.200',
      amount: 360,
      status: HistoryStatus.done,
      icon: HistoryIcon.guardar,
      why: 'Tu plan dice: **guardar el 30 % de cada cobro**.',
      kv: [
        ('Aprobado por', 'Vos, 3 oct 09:05'),
        ('Resultado', 'Listo en belo'),
      ],
      tech: 'exchange.fx + transaction.approve · op 3c9d1aa',
    ),
    const HistoryItem(
      id: 'h4',
      day: '15 oct',
      time: '18:42',
      title: 'No pasaste US\$200 a pesos',
      sub: 'El dólar bajó y tu plan lo propuso',
      amount: 200,
      status: HistoryStatus.rejected,
      icon: HistoryIcon.no,
      why: 'Tu agente lo propuso porque **el dólar bajó de 1.250**. Vos dijiste **"Ahora no"**. No se movió plata.',
      kv: [('Cuánto', 'US\$0 movidos'), ('Decidido por', 'Vos, 15 oct 18:44')],
      tech: 'propuesta p_52c1 · cancelada por el usuario',
    ),
    const HistoryItem(
      id: 'h3',
      day: '3 nov',
      time: '09:20',
      title: 'Guardaste US\$360 en dólares',
      sub: 'De tu cobro de US\$1.200',
      amount: 360,
      status: HistoryStatus.done,
      icon: HistoryIcon.guardar,
      why: 'Tu plan dice: **guardar el 30 % de cada cobro**.',
      kv: [
        ('Cuánto', 'US\$360 a dólares'),
        ('Aprobado por', 'Vos, 3 nov 09:20'),
        ('Resultado', 'Listo en belo'),
      ],
      tech: 'exchange.fx + transaction.approve · op a1b2c3d',
    ),
    const HistoryItem(
      id: 'h2',
      day: '10 nov',
      time: '08:00',
      title: 'Ganaste por rendimiento',
      sub: 'Tus dólares guardados rindieron',
      amount: 2.4,
      status: HistoryStatus.done,
      icon: HistoryIcon.rend,
      why: 'Tu plan dice: **poner a rendir lo que no uses en 7 días**. Tus US\$360 pasaron una semana sin usarse.',
      kv: [
        ('Cuánto', '+US\$2,40 este mes'),
        ('Aprobado por', 'Vos, 10 nov 07:58'),
        ('Resultado', 'Listo en belo'),
      ],
      tech: 'account.yields + transaction.approve · op 9e41b02',
    ),
  ];

  DemoRepository() {
    // Arranca con un cobro esperando OK para que la demo tenga algo que aprobar
    // (ya incluido en los $788 en pesos, así el total sigue siendo $2.074).
    _proposeSave(1200, PlanRule.demo);
  }

  @override
  Future<Account> account() async => _acc.add(rate: _rate);
  @override
  Future<List<Proposal>> proposals() async => List.of(_proposals);
  @override
  Future<List<HistoryItem>> history() async => List.of(_history.reversed);
  @override
  Future<ActivePlan?> plan() async => _plan;
  @override
  Future<List<PlanVersion>> pastPlans() async => List.of(_past.reversed);
  @override
  Future<Profile> profile() async => Profile(
    income: 1200,
    incomeEvery: 'una vez por mes',
    spend: 840,
    rate: _rate,
  );

  String _now() {
    final n = DateTime.now();
    return '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}';
  }

  void _log(
    String title,
    String sub,
    num amount,
    HistoryStatus st,
    HistoryIcon icon,
    String why, {
    List<(String, String)> kv = const [],
    String tech = 'demo',
  }) => _history.add(
    HistoryItem(
      id: 'h${++_seq}',
      day: 'Hoy',
      time: _now(),
      title: title,
      sub: sub,
      amount: amount,
      status: st,
      icon: icon,
      why: why,
      kv: kv,
      tech: tech,
    ),
  );

  /// Saca la propuesta pendiente; null si ya se decidió (doble toque, reintento).
  Proposal? _take(String id) {
    final i = _proposals.indexWhere((p) => p.id == id);
    return i < 0 ? null : _proposals.removeAt(i);
  }

  @override
  Future<void> approve(String id) async {
    final p = _take(id);
    if (p == null) return; // idempotente: no mueve plata dos veces
    if (_plan?.rule.kind == RuleKind.saveGoal && p.dDolares > 0) {
      _goalSaved += p.dDolares;
    }
    _acc = _acc.add(pesos: p.dPesos, dolares: p.dDolares, rendimiento: p.dRend);
    _log(
      p.doneTitle,
      p.title,
      p.amount,
      HistoryStatus.done,
      p.dRend > 0
          ? HistoryIcon.rend
          : (p.dPesos > 0 ? HistoryIcon.pesos : HistoryIcon.guardar),
      p.reason,
      kv: [
        ('Aprobado por', 'Vos, hoy ${_now()}'),
        ('Cotización', dots(p.rate)),
      ],
      tech: 'propuesta ${p.id} · ejecutada (simulada)',
    );
  }

  @override
  Future<void> reject(String id) async {
    final p = _take(id);
    if (p == null) return;
    _log(
      p.rejectedTitle,
      p.title,
      p.amount,
      HistoryStatus.rejected,
      HistoryIcon.no,
      'Dijiste **"Ahora no"**. No se movió plata.',
      kv: [('Decidido por', 'Vos, hoy ${_now()}')],
      tech: 'propuesta ${p.id} · cancelada por el usuario',
    );
  }

  @override
  Future<PlanRule?> interpret(String text) async => parsePlan(text);

  @override
  Future<PlanResult> testPlan(PlanRule r) async {
    // shortcut: fórmulas de ejemplo por tipo de plan; el backend real reproduce 6 meses de tasas.
    final (monthly, scenarios) = switch (r.kind) {
      RuleKind.savePct => (
        [for (final d in _base30) d * r.value / 30],
        [95 * r.value / 30, 22 * r.value / 30, -48 * r.value / 30],
      ),
      RuleKind.saveFixed => (
        [for (final d in _base30) d * r.value / 360],
        [95 * r.value / 360, 22 * r.value / 360, -48 * r.value / 360],
      ),
      RuleKind.yieldIdle => (
        [
          for (final d in [6, 7, 7, 8, 8, 9]) d * (7 / r.value).clamp(.5, 2),
        ],
        [
          for (final d in [9, 9, 9]) d * (7 / r.value).clamp(.5, 2),
        ],
      ),
      RuleKind.convertOnRate => (
        [
          for (final d in [0, 0, -6, 0, 24, 0])
            d * ((r.value - 1100) / 150).clamp(0, 2),
        ],
        [
          for (final d in [-20, 0, 35])
            d * ((r.value - 1100) / 150).clamp(0, 2),
        ],
      ),
      // Solo compra los meses en que el dólar bajó (ago y oct): a veces le gana a
      // la compra periódica y a veces no; justo lo que conviene poder comparar.
      RuleKind.buyOnRate => (
        [
          for (final d in [0, 0, 25, 0, 18, 0])
            d * ((r.value - 1100) / 150).clamp(0, 2),
        ],
        [
          for (final d in [10, 0, 20]) d * ((r.value - 1100) / 150).clamp(0, 2),
        ],
      ),
      RuleKind.buyMonthly => (
        [for (final d in _base30) d * r.value / 360],
        [95 * r.value / 360, 22 * r.value / 360, -48 * r.value / 360],
      ),
      // Igual que "guardar el X %", pero deja de sumar al llegar a la meta.
      RuleKind.saveGoal => () {
        final perMonth = 1200 * r.value / 100;
        final months = perMonth <= 0 ? 0 : (r.goal / perMonth).ceil();
        return (
          [
            for (var i = 0; i < _base30.length; i++)
              i < months ? _base30[i] * r.value / 30 : 0,
          ],
          [
            for (final d in [95, 22, -48])
              d * r.value / 30 * (months.clamp(0, 3) / 3),
          ],
        );
      }(),
    };
    var acc = 0;
    return PlanResult(
      months: _months,
      hecho: _hecho,
      conPlan: [
        for (var i = 0; i < _months.length; i++)
          _hecho[i] + (acc += monthly[i].round()),
      ],
      scenarios: [
        ('El dólar sube 10 %', scenarios[0].round()),
        ('El dólar queda igual', scenarios[1].round()),
        ('El dólar baja 15 %', scenarios[2].round()),
      ],
    );
  }

  @override
  Future<void> activate(PlanRule rule) async {
    final prev = _plan;
    if (prev != null) {
      _past.add(PlanVersion(prev.rule, since: prev.since, until: 'hoy'));
    }
    _plan = ActivePlan(rule, since: 'hoy');
    _goalSaved = 0;
    _log(
      'Activaste tu plan',
      '"${rule.title}"',
      0,
      HistoryStatus.plan,
      HistoryIcon.plan,
      'Tu agente propondrá movimientos según tu plan. **Nada se mueve sin tu OK.**',
      kv: [
        ('Límite por movimiento', money(rule.limit)),
        ('Nunca tocar', '${ars(rule.cushion)} en pesos'),
      ],
      tech: 'plan v${++_seq} · regla validada',
    );
  }

  @override
  Future<void> setPaused(bool paused) async {
    final p = _plan;
    if (p == null || p.paused == paused) return;
    _plan = ActivePlan(p.rule, since: p.since, paused: paused);
    _log(
      paused ? 'Pausaste tu plan' : 'Reanudaste tu plan',
      '"${p.rule.title}"',
      0,
      HistoryStatus.plan,
      HistoryIcon.plan,
      paused
          ? 'Mientras esté en pausa tu agente **no propone nada**.'
          : 'Tu agente vuelve a proponer movimientos según tu plan.',
    );
  }

  /// El plan que puede actuar ahora (activo y no en pausa).
  PlanRule? get _live => (_plan?.paused ?? true) ? null : _plan!.rule;

  void _propose(Proposal p) => _proposals.add(p);
  String _id() => 'p_${++_seq}${DateTime.now().millisecondsSinceEpoch % 1000}';

  @override
  Future<String> income(num usd) async {
    // El cobro entra a pesos; el plan propone cuánto pasar a dólares.
    _acc = _acc.add(pesos: usd);
    final r = _live;
    final title = 'Llegó tu cobro de ${money(usd)}';
    if (r == null) {
      return '$title a pesos. ${_plan == null ? 'No tenés un plan activo' : 'Tu plan está en pausa'}: no te propuso nada.';
    }
    const onIncome = {
      RuleKind.savePct,
      RuleKind.saveFixed,
      RuleKind.saveGoal,
      RuleKind.buyMonthly,
    };
    if (!onIncome.contains(r.kind)) {
      return '$title a pesos. Tu plan no hace nada con cobros.';
    }
    if (r.kind == RuleKind.saveGoal && _goalSaved >= r.goal) {
      return '$title. Ya llegaste a tu meta de ${money(r.goal)}: tu agente no aparta más.';
    }
    final saved = _proposeSave(usd, r);
    return saved <= 0
        ? '$title. Tu colchón en pesos no deja guardar nada.'
        : '$title. Tu agente te pide OK para guardar ${money(saved)}.';
  }

  /// Propone pasar a dólares la parte del cobro que dice el plan. Devuelve el monto.
  num _proposeSave(num usd, PlanRule r) {
    final title = 'Llegó tu cobro de ${money(usd)}';
    final wanted = switch (r.kind) {
      RuleKind.savePct || RuleKind.saveGoal => usd * r.value / 100,
      _ => r.value,
    };
    // Nunca supera el límite, ni la meta, ni deja los pesos por debajo del colchón.
    final saved = [
      wanted,
      r.limit,
      _acc.pesos - r.cushion / _rate,
      if (r.kind == RuleKind.saveGoal) r.goal - _goalSaved,
    ].reduce((a, b) => a < b ? a : b).round();
    if (saved <= 0) return 0;
    final verb = r.kind == RuleKind.buyMonthly ? 'Comprar' : 'Guardar';
    final past = r.kind == RuleKind.buyMonthly ? 'Compraste' : 'Guardaste';
    _propose(
      Proposal(
        id: _id(),
        title: title,
        action: '$verb ${money(saved)} en dólares',
        doneTitle: '$past ${money(saved)} en dólares',
        rejectedTitle:
            'No ${verb == 'Comprar' ? 'compraste' : 'guardaste'} ${money(saved)}',
        lines: [
          (
            'Queda en pesos',
            'unos ${ars((usd - saved) * _rate)} para tus gastos',
            usd - saved,
            false,
          ),
          ('Pasar a dólares', 'lo que dice tu plan', saved, true),
        ],
        reason: 'Tu plan dice: **${r.rule}**.',
        rate: _rate,
        expiresAt: DateTime.now().add(const Duration(hours: 10)),
        dPesos: -saved,
        dDolares: saved,
      ),
    );
    return saved;
  }

  @override
  Future<String> rateChange(double pct) async {
    _rate = (_rate * (1 + pct)).round();
    final head = 'El dólar ${pct < 0 ? 'bajó' : 'subió'} a ${dots(_rate)}.';
    final r = _live;
    if (r != null && r.kind == RuleKind.buyOnRate) {
      if (_rate >= r.value) {
        return '$head Aún no baja de ${dots(r.value)}: tu agente espera.';
      }
      final buy = [
        (_acc.pesos - r.cushion / _rate) * .3,
        r.limit,
      ].reduce((a, b) => a < b ? a : b).round();
      if (buy <= 0) return '$head Tu colchón en pesos no deja comprar.';
      _propose(
        Proposal(
          id: _id(),
          title: 'El dólar bajó a ${dots(_rate)}',
          action: 'Comprar ${money(buy)}',
          doneTitle: 'Compraste ${money(buy)}',
          rejectedTitle: 'No compraste ${money(buy)}',
          lines: [
            (
              'Comprar dólares',
              'con unos ${ars(buy * _rate)} · lo que dice tu plan',
              buy,
              true,
            ),
            ('Quedan en pesos', 'para tus gastos', _acc.pesos - buy, false),
          ],
          reason: 'Tu plan dice: **${r.rule}**. Hoy está a ${dots(_rate)}.',
          rate: _rate,
          expiresAt: DateTime.now().add(const Duration(hours: 2)),
          dPesos: -buy,
          dDolares: buy,
        ),
      );
      return '$head Tu agente te pide OK para comprar ${money(buy)}.';
    }
    if (r == null || r.kind != RuleKind.convertOnRate) {
      return '$head Tu plan no reacciona a la cotización.';
    }
    if (_rate >= r.value) {
      return '$head Aún no baja de ${dots(r.value)}: tu agente espera.';
    }
    final amount = [
      (_acc.dolares * .25),
      r.limit,
    ].reduce((a, b) => a < b ? a : b).round();
    _propose(
      Proposal(
        id: _id(),
        title: 'El dólar bajó a ${dots(_rate)}',
        action: 'Pasar ${money(amount)} a pesos',
        doneTitle: 'Pasaste ${money(amount)} a pesos',
        rejectedTitle: 'No pasaste ${money(amount)} a pesos',
        lines: [
          (
            'Pasar a pesos',
            'unos ${ars(amount * _rate)} · lo que dice tu plan',
            amount,
            true,
          ),
          ('Quedan en dólares', 'no se tocan', _acc.dolares - amount, false),
        ],
        reason: 'Tu plan dice: **${r.rule}**. Hoy está a ${dots(_rate)}.',
        rate: _rate,
        expiresAt: DateTime.now().add(const Duration(hours: 2)),
        dPesos: amount,
        dDolares: -amount,
      ),
    );
    return '$head Tu agente te pide OK para pasar ${money(amount)} a pesos.';
  }

  @override
  Future<String> tick(int days) async {
    final notes = <String>[];
    // Lo que nadie aprobó vence: no se mueve plata.
    for (final p in List.of(_proposals)) {
      _proposals.remove(p);
      _log(
        'Venció: ${p.action[0].toLowerCase()}${p.action.substring(1)}',
        p.title,
        p.amount,
        HistoryStatus.expired,
        HistoryIcon.espera,
        'Nadie la aprobó a tiempo, así que **no se movió plata**.',
        tech: 'propuesta ${p.id} · vencida',
      );
      notes.add('venció 1 propuesta sin mover plata');
    }
    if (_acc.rendimiento > 0) {
      final earned = (_acc.rendimiento * .004 * days / 7 * 100).round() / 100;
      _acc = _acc.add(rendimiento: earned);
      _log(
        'Ganaste por rendimiento',
        'Tu plata en rendimiento creció',
        earned,
        HistoryStatus.done,
        HistoryIcon.rend,
        'En $days días tu rendimiento generó **${money(earned, signed: true)}**.',
      );
      notes.add('ganaste ${money(earned, signed: true)} de rendimiento');
    }
    final r = _live;
    if (r != null &&
        r.kind == RuleKind.yieldIdle &&
        days >= r.value &&
        _acc.dolares > 0) {
      final amount = [
        _acc.dolares * .3,
        r.limit,
      ].reduce((a, b) => a < b ? a : b).round();
      _propose(
        Proposal(
          id: _id(),
          title: 'Tenés ${money(_acc.dolares)} sin usar hace $days días',
          action: 'Poner a rendir ${money(amount)}',
          doneTitle: 'Pusiste a rendir ${money(amount)}',
          rejectedTitle: 'No pusiste a rendir ${money(amount)}',
          lines: [
            ('Pasar a rendimiento', 'lo que dice tu plan', amount, true),
            ('Quedan en dólares', 'disponibles', _acc.dolares - amount, false),
          ],
          reason: 'Tu plan dice: **${r.rule}**.',
          rate: _rate,
          expiresAt: DateTime.now().add(const Duration(hours: 24)),
          dDolares: -amount,
          dRend: amount,
        ),
      );
      notes.add('tu agente propone poner a rendir ${money(amount)}');
    }
    return 'Pasaron $days días: ${notes.isEmpty ? 'nada nuevo' : notes.join(', ')}.';
  }

  @override
  Future<BeloStatus> beloStatus() async => const BeloStatus.unavailable();
  @override
  Future<String> beloAuthUrl() => Future.error(_noBelo);
  @override
  Future<void> beloConnect({String? belotag}) => Future.error(_noBelo);
  @override
  Future<BeloSync> beloSync() => Future.error(_noBelo);
  @override
  Future<void> beloDisconnect() => Future.error(_noBelo);
  @override
  Future<AgentReply> askAgent(String question) => Future.error(_noBelo);
}
