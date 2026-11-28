import '../core/money.dart';
import 'models.dart';
import 'templates.dart';

/// Un plan sugerido: la plantilla con los números calculados para esta persona.
class Suggestion {
  const Suggestion(this.template, this.rule, this.why);
  final PlanTemplate template;

  /// La regla con los parámetros ya puestos.
  final PlanRule rule;

  /// Por qué estos números, en simple y con su cuenta.
  final String why;
}

int _round(num v, int step) => ((v / step).round() * step).toInt();

/// Sugiere los parámetros de cada plantilla a partir de cobros y gastos.
/// Cuentas fijas y explicadas (no IA ni recomendación de inversión).
List<Suggestion> suggestedPlans(Profile p) {
  final rate = p.rate > 0 ? p.rate : 1280;
  final below = _round(rate * .97, 10);
  PlanTemplate t(String name) =>
      planTemplates.firstWhere((t) => t.name == name);

  // Cuenta nueva sin cobros registrados: valores iniciales seguros (sin dividir por 0).
  if (!p.hasIncome) {
    return [
      Suggestion(
        t('Págate primero'),
        const PlanRule(kind: RuleKind.savePct, value: 20),
        'Todavía no tenés cobros registrados. Apartar el 20 % de cada cobro que llegue es un buen punto de partida.',
      ),
      Suggestion(
        t('Fondo de emergencia'),
        const PlanRule(kind: RuleKind.saveGoal, value: 20, goal: 1500),
        'Juntá un colchón inicial de ${money(1500)} apartando el 20 % de cada cobro que llegue.',
      ),
      Suggestion(
        t('Compra periódica'),
        const PlanRule(kind: RuleKind.buyMonthly, value: 100),
        'Comprá ${money(100)} por mes, sin depender de adivinar el dólar. Podés ajustar el monto.',
      ),
      Suggestion(
        t('50/30/20'),
        const PlanRule(kind: RuleKind.savePct, value: 20, limit: 300),
        'La regla clásica: apartá el 20 % de cada cobro con un tope de ${money(300)} por movimiento.',
      ),
      Suggestion(
        t('Comprar si el dólar baja'),
        PlanRule(kind: RuleKind.buyOnRate, value: below),
        'Hoy está a ${dots(rate)}: compraría si baja un 3 %, de ${dots(below)}. '
        'Comparalo con la compra periódica antes de elegir.',
      ),
    ];
  }

  final spare = (p.income - p.spend).clamp(0, p.income); // lo que sobra por mes
  final pct = _round(spare * .8 / p.income * 100, 5).clamp(5, 80);
  final fund = p.spend > 0 ? _round(p.spend * 3, 250).clamp(250, 50000) : 1500;
  final fundPct = _round(spare / p.income * 100, 5).clamp(5, 80);
  final buy = _round(spare * .5, 10).clamp(10, 1000);
  final monthlySave = p.income * fundPct / 100;
  final reachIn = monthlySave > 0 ? (fund / monthlySave).ceil() : 12;
  return [
    Suggestion(
      t('Págate primero'),
      PlanRule(kind: RuleKind.savePct, value: pct),
      'Te sobran unos ${money(spare)} por mes. Apartar el $pct % '
      '(${money(p.income * pct / 100)}) te deja margen para imprevistos.',
    ),
    Suggestion(
      t('Fondo de emergencia'),
      PlanRule(kind: RuleKind.saveGoal, value: fundPct, goal: fund),
      p.spend > 0
          ? 'Gastás unos ${money(p.spend)} por mes: 3 meses son ${money(fund)}. '
                'Guardando el $fundPct % llegás en $reachIn meses.'
          : 'Juntá un colchón de ${money(fund)} guardando el $fundPct % de cada cobro; llegás en $reachIn meses.',
    ),
    Suggestion(
      t('Compra periódica'),
      PlanRule(kind: RuleKind.buyMonthly, value: buy),
      'La mitad de lo que te sobra por mes (${money(spare)}): ${money(buy)}, '
      'sin depender de adivinar el dólar.',
    ),
    Suggestion(
      t('50/30/20'),
      const PlanRule(kind: RuleKind.savePct, value: 20, limit: 300),
      'El 20 % de tu cobro son ${money(p.income * .2)}; entra en lo que te sobra.',
    ),
    Suggestion(
      t('Comprar si el dólar baja'),
      PlanRule(kind: RuleKind.buyOnRate, value: below),
      'Hoy está a ${dots(rate)}: compraría si baja un 3 %, de ${dots(below)}. '
      'Comparalo con la compra periódica antes de elegir.',
    ),
  ];
}
