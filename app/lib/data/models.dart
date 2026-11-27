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
  });
  final num pesos, dolares, rendimiento;

  /// Cotización: pesos por dólar.
  final num rate;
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
  );
}

/// Tipos de plan que entiende el agente (los 4 ejemplos de la demo).
enum RuleKind { savePct, saveFixed, yieldIdle, convertOnRate }

/// Plan interpretado y editable. [value] según [kind]: %, $, días o cotización.
class PlanRule {
  const PlanRule({
    required this.kind,
    required this.value,
    this.limit = 500,
    this.cushion = 200000,
  });
  final RuleKind kind;
  final num value;

  /// Máximo por movimiento.
  final num limit;

  /// Pesos (ARS) que el agente nunca toca.
  final num cushion;

  static const demo = PlanRule(kind: RuleKind.savePct, value: 30);

  PlanRule copyWith({num? value, num? limit, num? cushion}) => PlanRule(
    kind: kind,
    value: value ?? this.value,
    limit: limit ?? this.limit,
    cushion: cushion ?? this.cushion,
  );

  String get title => switch (kind) {
    RuleKind.savePct => 'Guardar el $value % de lo que cobro en dólares',
    RuleKind.saveFixed => 'Guardar ${money(value)} cada vez que me paguen',
    RuleKind.yieldIdle => 'Poner a rendir lo que no use en $value días',
    RuleKind.convertOnRate =>
      'Pasar a pesos si el dólar baja de ${dots(value)}',
  };

  /// Frase corta para "¿Por qué?": "guardar el 30 % de cada cobro".
  String get rule => switch (kind) {
    RuleKind.savePct => 'guardar el $value % de cada cobro',
    RuleKind.saveFixed => 'guardar ${money(value)} de cada cobro',
    RuleKind.yieldIdle => 'poner a rendir lo que no uses en $value días',
    RuleKind.convertOnRate =>
      'pasar a pesos si el dólar baja de ${dots(value)}',
  };

  String get when => switch (kind) {
    RuleKind.savePct || RuleKind.saveFixed => 'Cada vez que cobrás',
    RuleKind.yieldIdle => 'Si pasan $value días sin usarla',
    RuleKind.convertOnRate => 'Si 1 dólar baja de ${dots(value)} pesos',
  };

  String get where => switch (kind) {
    RuleKind.savePct || RuleKind.saveFixed => 'A dólares',
    RuleKind.yieldIdle => 'A rendimiento',
    RuleKind.convertOnRate => 'A pesos',
  };

  /// Aviso en lenguaje simple cuando el plan choca con su límite (null = todo bien).
  String? get warning {
    final move = switch (kind) {
      RuleKind.savePct => 1200 * value / 100,
      RuleKind.saveFixed => value,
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
      other.cushion == cushion;

  @override
  int get hashCode => Object.hash(kind, value, limit, cushion);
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
class PlanResult {
  const PlanResult({
    required this.months,
    required this.hecho,
    required this.conPlan,
    required this.scenarios,
  });
  final List<String> months;
  final List<num> hecho, conPlan;
  final List<(String, num)> scenarios;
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
