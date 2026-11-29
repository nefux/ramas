import '../core/money.dart';

enum HistoryStatus { waiting, done, rejected, expired, plan }

enum HistoryIcon { guardar, rend, no, espera, plan, pesos }

/// Saldos en dólares; [pesos] es lo que vale en dólares la plata en pesos,
/// para poder sumar el total. En pesos reales: `pesos * rate`.
class Account {
  const Account({
    required this.pesos,
    required this.dolares,
    required this.rendimiento,
    this.rate = 1280,
    this.mode = 'demo',
    this.username,
    this.belotag,
  });
  final num pesos, dolares, rendimiento;

  /// Cotización: pesos por dólar.
  final num rate;

  /// `demo` (cuenta de ejemplo, con simulador) o `live` (cuenta registrada:
  /// arranca en \$0, sin plan, y el simulador no está disponible).
  final String mode;
  final String? username;

  /// `@usuario` de belo cuando la cuenta está conectada.
  final String? belotag;

  /// Modos: `demo` (cuenta de ejemplo, única con simulador), `live`
  /// (registrada, sin belo) y `belo` (conectada a la cuenta real de belo).
  bool get isDemo => mode == 'demo';
  bool get isBelo => mode == 'belo';
  num get total => pesos + dolares + rendimiento;

  Account add({
    num pesos = 0,
    num dolares = 0,
    num rendimiento = 0,
    num? rate,
  }) => Account(
    pesos: this.pesos + pesos,
    dolares: this.dolares + dolares,
    rendimiento: this.rendimiento + rendimiento,
    rate: rate ?? this.rate,
    mode: mode,
    username: username,
    belotag: belotag,
  );
}

/// Tipos de plan que entiende el agente.
enum RuleKind {
  savePct, // guardar el X % de cada cobro
  saveFixed, // guardar US$X de cada cobro
  yieldIdle, // poner a rendir lo que no uses en X días
  convertOnRate, // pasar a pesos si el dólar baja de X
  buyOnRate, // comprar dólares si baja de X
  buyMonthly, // comprar US$X todos los meses (compra periódica)
  saveGoal, // guardar el X % hasta juntar la meta
}

/// Plan interpretado y editable. [value] según [kind]: %, US$, días o cotización.
class PlanRule {
  const PlanRule({
    required this.kind,
    required this.value,
    this.limit = 500,
    this.cushion = 200000,
    this.goal = 0,
  });
  final RuleKind kind;
  final num value;

  /// Máximo por movimiento (US$).
  final num limit;

  /// Pesos (ARS) que el agente nunca toca.
  final num cushion;

  /// Meta en US$ (solo [RuleKind.saveGoal]).
  final num goal;

  static const demo = PlanRule(kind: RuleKind.savePct, value: 30);

  PlanRule copyWith({num? value, num? limit, num? cushion, num? goal}) =>
      PlanRule(
        kind: kind,
        value: value ?? this.value,
        limit: limit ?? this.limit,
        cushion: cushion ?? this.cushion,
        goal: goal ?? this.goal,
      );

  String get title => switch (kind) {
    RuleKind.savePct => 'Guardar el $value % de lo que cobro en dólares',
    RuleKind.saveFixed => 'Guardar ${money(value)} cada vez que me paguen',
    RuleKind.yieldIdle => 'Poner a rendir lo que no use en $value días',
    RuleKind.convertOnRate =>
      'Pasar a pesos si el dólar baja de ${dots(value)}',
    RuleKind.buyOnRate => 'Comprar dólares si baja de ${dots(value)}',
    RuleKind.buyMonthly => 'Comprar ${money(value)} todos los meses',
    RuleKind.saveGoal =>
      'Guardar el $value % de cada cobro hasta juntar ${money(goal)}',
  };

  /// Frase corta para "¿Por qué?": "guardar el 30 % de cada cobro".
  String get rule => switch (kind) {
    RuleKind.savePct => 'guardar el $value % de cada cobro',
    RuleKind.saveFixed => 'guardar ${money(value)} de cada cobro',
    RuleKind.yieldIdle => 'poner a rendir lo que no uses en $value días',
    RuleKind.convertOnRate =>
      'pasar a pesos si el dólar baja de ${dots(value)}',
    RuleKind.buyOnRate => 'comprar dólares si baja de ${dots(value)}',
    RuleKind.buyMonthly => 'comprar ${money(value)} todos los meses',
    RuleKind.saveGoal =>
      'guardar el $value % de cada cobro hasta juntar ${money(goal)}',
  };

  String get when => switch (kind) {
    RuleKind.savePct ||
    RuleKind.saveFixed ||
    RuleKind.saveGoal => 'Cada vez que cobrás',
    RuleKind.yieldIdle => 'Si pasan $value días sin usarla',
    RuleKind.convertOnRate ||
    RuleKind.buyOnRate => 'Si 1 dólar baja de ${dots(value)} pesos',
    RuleKind.buyMonthly => 'Una vez por mes',
  };

  String get where => switch (kind) {
    RuleKind.savePct ||
    RuleKind.saveFixed ||
    RuleKind.saveGoal ||
    RuleKind.buyOnRate ||
    RuleKind.buyMonthly => 'A dólares',
    RuleKind.yieldIdle => 'A rendimiento',
    RuleKind.convertOnRate => 'A pesos',
  };

  /// Aviso en lenguaje simple cuando el plan choca con su límite (null = todo bien).
  String? get warning {
    final move = switch (kind) {
      RuleKind.savePct || RuleKind.saveGoal => 1200 * value / 100,
      RuleKind.saveFixed || RuleKind.buyMonthly => value,
      _ => 0,
    };
    if (move <= limit) return null;
    return 'Con un cobro de US\$1.200 moverías ${money(move)}, más que tu límite '
        'de ${money(limit)}. Tu agente propondrá como máximo ${money(limit)}.';
  }

  @override
  bool operator ==(Object other) =>
      other is PlanRule &&
      other.kind == kind &&
      other.value == value &&
      other.limit == limit &&
      other.cushion == cushion &&
      other.goal == goal;

  @override
  int get hashCode => Object.hash(kind, value, limit, cushion, goal);
}

/// Un plan que estuvo activo antes: una rama pasada desde la que se puede crear otra.
class PlanVersion {
  const PlanVersion(this.rule, {required this.since, required this.until});
  final PlanRule rule;
  final String since, until;
}

/// Lo que la app sabe de tus movimientos para armar opciones (calculado, no por IA).
class Profile {
  const Profile({
    required this.income,
    required this.incomeEvery,
    required this.spend,
    this.rate = 1280,
  });

  /// Cotización de hoy (pesos por dólar).
  final num rate;

  /// Cobro promedio (US$) y cada cuánto llega.
  final num income;
  final String incomeEvery;

  /// Gasto mensual promedio (US$).
  final num spend;

  /// Hay cobros para hacer cuentas (una cuenta nueva arranca sin movimientos).
  bool get hasIncome => income > 0;
}

class ActivePlan {
  const ActivePlan(this.rule, {required this.since, this.paused = false});
  final PlanRule rule;
  final String since;
  final bool paused;
}

/// Una línea de la propuesta: etiqueta, detalle, monto y si es la acción principal.
typedef ProposalLine = (String label, String sub, num amount, bool main);

/// Lo que el agente propone hacer; nada se mueve hasta que el usuario aprueba.
class Proposal {
  const Proposal({
    required this.id,
    required this.title,
    required this.action,
    required this.doneTitle,
    required this.rejectedTitle,
    required this.lines,
    required this.reason,
    required this.rate,
    required this.expiresAt,
    this.dPesos = 0,
    this.dDolares = 0,
    this.dRend = 0,
  });
  final String id;

  /// "Llegó tu cobro de $1.200".
  final String title;

  /// "Guardar $360 en dólares" y cómo queda en el historial al decidir.
  final String action, doneTitle, rejectedTitle;
  final List<ProposalLine> lines;

  /// "Tu plan dice: **guardar el 30 % de cada cobro**."
  final String reason;

  /// Cotización usada (pesos por dólar).
  final num rate;
  final DateTime expiresAt;

  /// Efecto en la cuenta si se aprueba.
  final num dPesos, dDolares, dRend;

  num get amount => lines.firstWhere((l) => l.$4).$3;

  HistoryItem asHistory() => HistoryItem(
    id: id,
    day: 'Hoy',
    time: '',
    title: action,
    sub: title,
    amount: amount,
    status: HistoryStatus.waiting,
    icon: HistoryIcon.espera,
    why: reason,
    kv: [
      for (final l in lines) (l.$1, money(l.$3)),
      ('Vence', 'en ${expiresAt.difference(DateTime.now()).inHours} h'),
      ('Quién aprueba', 'Vos'),
    ],
    tech: 'cotización ${dots(rate)} · propuesta $id',
  );
}

class HistoryItem {
  const HistoryItem({
    required this.id,
    required this.day,
    required this.time,
    required this.title,
    required this.sub,
    required this.amount,
    required this.status,
    required this.icon,
    required this.why,
    required this.kv,
    required this.tech,
  });
  final String id, day, time, title, sub, why, tech;
  final num amount;
  final HistoryStatus status;
  final HistoryIcon icon;
  final List<(String, String)> kv;
}

/// Resultado de probar un plan sobre los últimos 6 meses (cifras calculadas en el backend).
/// Un mes de la simulación: cotización, qué hizo el plan y cómo le fue.
class PlanStep {
  const PlanStep({
    required this.month,
    required this.rate,
    required this.rateClose,
    required this.rateChangePct,
    this.action,
    this.usdMoved = 0,
    this.delta = 0,
    this.note = '',
  });

  final String month;

  /// Cotización con la que operó el plan y al cierre del mes (pesos por dólar).
  final num rate, rateClose;

  /// Cambio del dólar al cierre frente al mes anterior (%).
  final num rateChangePct;

  /// Qué hizo el plan ese mes (null = no movió plata).
  final String? action;
  final num usdMoved;

  /// Cuánto sumó o restó ese mes frente a "lo que hiciste".
  final num delta;

  /// La explicación en simple.
  final String note;
}

class PlanResult {
  const PlanResult({
    required this.months,
    required this.hecho,
    required this.conPlan,
    required this.scenarios,
    this.baselineLabel = 'Lo que hiciste',
    this.dataSource = 'Cuenta de ejemplo · jun–nov',
    this.rateSource = 'Dólar MEP · jun–nov',
    this.rates = const [],
    this.steps = const [],
    this.summary = '',
    this.insights = const [],
    this.usdMoved = 0,
    this.activeMonths = 0,
  });
  final List<String> months;
  final List<num> hecho, conPlan;
  final List<(String, num)> scenarios;
  final String baselineLabel, dataSource, rateSource;

  /// Cotización del dólar al cierre de cada mes (pesos por dólar).
  final List<num> rates;

  /// Qué pasó cada mes (puede venir vacío si el servidor es viejo).
  final List<PlanStep> steps;

  /// Una o dos frases con el resultado y el porqué.
  final String summary;

  /// Por qué ganó o perdió, y qué tener en cuenta.
  final List<String> insights;

  /// US$ que movió el plan y en cuántos meses actuó.
  final num usdMoved;
  final int activeMonths;
  List<num> get diff => [
    for (var i = 0; i < months.length; i++) conPlan[i] - hecho[i],
  ];
  // Diferencia mes a mes (no acumulada).
  List<num> get monthly => [
    for (var i = 0; i < months.length; i++)
      diff[i] - (i == 0 ? 0 : diff[i - 1]),
  ];
  num get ganancia => diff.last;
}

/// Estado de la conexión con belo (`GET /api/belo/status`).
class BeloStatus {
  const BeloStatus({
    required this.available,
    this.connected = false,
    this.hasTokens = false,
    this.belotag,
  });

  /// El backend tiene la integración con belo (si no, el botón queda "pronto").
  const BeloStatus.unavailable() : this(available: false);

  final bool available;
  final bool connected;

  /// Ya autorizó en belo: se puede conectar sin abrir el navegador.
  final bool hasTokens;
  final String? belotag;
}

/// Resultado rico de interpretar un plan en lenguaje natural (`POST /api/plans/interpret`).
class InterpretResult {
  const InterpretResult({
    required this.understood,
    this.rule,
    this.warnings = const [],
    this.reason,
    this.ask,
    this.suggestions = const [],
  });
  final bool understood;
  final PlanRule? rule;
  final List<String> warnings;
  final String? reason;
  final String? ask;
  final List<String> suggestions;
}

/// Opción sugerida para un objetivo (`POST /api/goals/interpret` o cálculo local).
class GoalOptionModel {
  const GoalOptionModel({
    required this.name,
    required this.detail,
    required this.rule,
  });
  final String name;
  final String detail;
  final PlanRule rule;
}

/// Resultado de interpretar un objetivo escrito en texto libre (`POST /api/goals/interpret`).
class GoalInterpretResult {
  const GoalInterpretResult({
    required this.understood,
    required this.goalLabel,
    required this.amountUsd,
    required this.months,
    this.summary,
    this.warning,
    this.ask,
    this.usedAi = false,
    this.options = const [],
  });
  final bool understood;
  final String goalLabel;
  final int amountUsd;
  final int months;
  final String? summary;
  final String? warning;
  final String? ask;
  final bool usedAi;
  final List<GoalOptionModel> options;
}

/// Qué consultó el agente para responder ("12 monedas consultadas").
typedef AgentTool = (String tool, bool ok, String summary);

/// Acción sugerida por el asistente que la app puede ejecutar o navegar.
class AgentAction {
  const AgentAction({
    required this.label,
    required this.kind,
    this.payload = const {},
  });
  final String label;
  final String kind;
  final Map<String, dynamic> payload;
}

/// Mensaje en la conversación multi-turno con el asistente.
class AgentChatMessage {
  AgentChatMessage({
    required this.role,
    required this.content,
    this.reply,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
  final String role;
  final String content;
  final AgentReply? reply;
  final DateTime timestamp;
}

/// Respuesta del agente (`POST /api/agent/ask`).
class AgentReply {
  const AgentReply(
    this.reply, {
    this.agentUsed = false,
    this.tools = const [],
    this.mode = 'demo',
    this.actions = const [],
    this.suggestions = const [],
  });
  final String reply;

  /// false = respondió con un resumen armado sin IA (igual con datos reales).
  final bool agentUsed;
  final List<AgentTool> tools;

  /// `demo` | `live` | `belo`.
  final String mode;
  final List<AgentAction> actions;
  final List<String> suggestions;

  List<AgentTool> get toolsUsed => tools;
}

/// Resultado de sincronizar con belo (`POST /api/belo/sync`).
class BeloSync {
  const BeloSync(this.message, {this.proposalsCreated = 0});
  final String message;
  final int proposalsCreated;
}
