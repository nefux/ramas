import 'models.dart';
import 'money_parse.dart';

/// Los 4 ejemplos que entiende el intérprete de respaldo.
const planExamples = [
  'Guardar el 30 % de lo que cobro en dólares',
  'Poner a rendir lo que no use en 7 días',
  'Pasar a pesos si el dólar baja de 1.250',
  r'Guardar US$50 cada vez que me paguen',
];

/// Intérprete de respaldo (§3.1 fallback_parser): entiende los tipos de plan de la demo
/// sin IA. Devuelve null si no entiende; la pantalla "Así lo entendimos" lo explica.
PlanRule? parsePlan(String text) {
  final t = text.toLowerCase();
  num? find(String pattern) {
    final m = RegExp(pattern).firstMatch(t);
    return m == null ? null : num.tryParse(m.group(1)!.replaceAll('.', ''));
  }

  // "30 %", "30 por ciento" o fracciones habladas ("la mitad", "un cuarto"…).
  final pct =
      find(r'(\d{1,3})\s*(?:%|por\s*ciento|porciento)') ??
      (RegExp(r'\b(?:la\s+)?mitad\b').hasMatch(t)
          ? 50
          : RegExp(r'\bun\s+cuarto\b').hasMatch(t)
          ? 25
          : RegExp(r'\bun\s+tercio\b').hasMatch(t)
          ? 35
          : null);
  final days = find(r'(\d{1,3})\s*d[ií]as?');
  // Monto en US$ (si lo dijo en pesos, convertido con la cotización de hoy).
  final rawUsd = parseUsd(t);
  // Montos al paso del editor (US$10), como el backend: $50.000 → US$40.
  final usd = rawUsd == null ? null : (rawUsd / 10).round() * 10;
  final bigNumber = find(r'(?<![\$\d.])(\d{1,3}(?:\.\d{3})+|\d{4,})');
  final dollar = RegExp(r'd[oó]lar').hasMatch(t);
  final drops = RegExp(r'baja|debajo|menos de|cae').hasMatch(t);
  final buys = RegExp(r'compr').hasMatch(t);
  final monthly = RegExp(r'cada mes|todos los meses|por mes|mensual')
      .hasMatch(t);
  final goal = RegExp(r'meta|juntar|hasta tener|hasta llegar').hasMatch(t);

  if (t.contains('rend')) {
    return PlanRule(kind: RuleKind.yieldIdle, value: (days ?? 7).clamp(1, 30));
  }
  if (dollar && drops && bigNumber != null) {
    return PlanRule(
      kind: buys ? RuleKind.buyOnRate : RuleKind.convertOnRate,
      value: bigNumber.clamp(1000, 1500),
    );
  }
  if (goal && usd != null) {
    return PlanRule(
      kind: RuleKind.saveGoal,
      value: (pct ?? 20).clamp(5, 80),
      goal: ((rawUsd! / 250).round() * 250).clamp(500, 50000),
    );
  }
  if (buys && monthly && usd != null) {
    return PlanRule(kind: RuleKind.buyMonthly, value: usd.clamp(10, 1000));
  }
  if (pct != null && pct > 0) {
    return PlanRule(kind: RuleKind.savePct, value: pct.clamp(5, 80));
  }
  if (usd != null && usd > 0) {
    return PlanRule(kind: RuleKind.saveFixed, value: usd.clamp(10, 1000));
  }
  return null;
}
