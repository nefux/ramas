import '../core/money.dart';

enum HistoryStatus { waiting, done, rejected, plan }

enum HistoryIcon { guardar, rend, no, espera, plan }

class Account {
  const Account({
    required this.pesos,
    required this.dolares,
    required this.rendimiento,
  });
  final num pesos, dolares, rendimiento;
  num get total => pesos + dolares + rendimiento;
}

/// Un cobro que el agente propone repartir según el plan (guardar [savePct] %).
class Proposal {
  const Proposal({
    required this.id,
    required this.income,
    required this.expiresAt,
    this.savePct = 30,
  });
  final String id;
  final num income;
  final int savePct;
  final DateTime expiresAt;

  num get saved => (income * savePct / 100).round();
  num get toPesos => income - saved;
  String get title => 'Llegó tu cobro de ${money(income)}';
  String get reason => 'Tu plan dice: **guardar el $savePct % de cada cobro**.';
  String get why =>
      '$reason El $savePct % '
      'de ${money(income)} son ${money(saved)}. El resto, ${money(toPesos)}, '
      'pasa a pesos para tus gastos.';

  HistoryItem asHistory() => HistoryItem(
    id: id,
    day: 'Hoy',
    time: '',
    title: 'Guardar ${money(saved)} en dólares',
    sub: title,
    amount: saved,
    status: HistoryStatus.waiting,
    icon: HistoryIcon.espera,
    why: why,
    kv: [
      ('Cuánto', '${money(saved)} a dólares · ${money(toPesos)} a pesos'),
      ('Vence', 'en ${expiresAt.difference(DateTime.now()).inHours} h'),
      ('Quién aprueba', 'Tú'),
    ],
    tech: 'exchange.fx · cotización fijada · propuesta $id',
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
