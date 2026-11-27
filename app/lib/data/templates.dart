import '../core/money.dart';
import 'models.dart';

/// Una idea para empezar: un principio común de finanzas personales hecho regla.
/// No son recomendaciones personales: se prueban sobre tu historial y vos elegís.
class PlanTemplate {
  const PlanTemplate({
    required this.name,
    required this.why,
    required this.source,
    required this.rule,
  });
  final String name, why, source;
  final PlanRule rule;
}

const planTemplates = [
  PlanTemplate(
    name: 'Págate primero',
    why: 'Separar el ahorro apenas cobrás, antes de gastar, para no depender de lo que sobre.',
    source: 'Principio clásico de finanzas personales ("pay yourself first").',
    rule: PlanRule(kind: RuleKind.savePct, value: 20),
  ),
  PlanTemplate(
    name: 'Fondo de emergencia',
    why: 'Juntar unos 3 meses de gastos para imprevistos y después dejar de apartar.',
    source: 'Sugerencia habitual de organismos de educación financiera: de 3 a 6 meses de gastos.',
    rule: PlanRule(kind: RuleKind.saveGoal, value: 25, goal: 2500),
  ),
  PlanTemplate(
    name: 'Compra periódica',
    why: 'Comprar el mismo monto de dólares cada mes, sin intentar adivinar el mejor momento.',
    source: 'Promediar el costo ("dollar-cost averaging"): evita apostar al momento justo.',
    rule: PlanRule(kind: RuleKind.buyMonthly, value: 100),
  ),
  PlanTemplate(
    name: '50/30/20',
    why: '50 % para necesidades, 30 % para gustos y 20 % para ahorro. Ramas se ocupa del 20 %.',
    source: 'Popularizada por Elizabeth Warren en "All Your Worth" (2005).',
    rule: PlanRule(kind: RuleKind.savePct, value: 20, limit: 300),
  ),
  PlanTemplate(
    name: 'Comprar si el dólar baja',
    why: 'Comprar solo cuando el dólar está barato. Probalo contra la compra periódica: no siempre gana.',
    source: 'Regla popular de "esperar el momento"; muchos economistas advierten que es difícil acertarle.',
    rule: PlanRule(kind: RuleKind.buyOnRate, value: 1250),
  ),
];

/// Nombre corto de una rama para leyendas y comparaciones.
String shortName(PlanRule r) {
  for (final t in planTemplates) {
    if (t.rule == r) return t.name;
  }
  return switch (r.kind) {
    RuleKind.savePct => 'Guardar ${r.value} %',
    RuleKind.saveFixed => 'Guardar ${money(r.value)}',
    RuleKind.yieldIdle => 'Rendir a ${r.value} días',
    RuleKind.convertOnRate => 'A pesos bajo ${dots(r.value)}',
    RuleKind.buyOnRate => 'Comprar bajo ${dots(r.value)}',
    RuleKind.buyMonthly => 'Comprar ${money(r.value)}/mes',
    RuleKind.saveGoal => '${r.value} % hasta ${money(r.goal)}',
  };
}
