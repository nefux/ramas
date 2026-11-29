import '../core/money.dart';
import 'models.dart';
import 'money_parse.dart';

/// Una opción para el objetivo: nombre, cómo funciona en números y la regla.
typedef GoalOption = (String name, String detail, PlanRule rule);

/// Arma 2 o 3 ramas para un objetivo con cuentas fijas sobre tu perfil (no con IA).
/// Devuelve también un aviso si la meta no entra en lo que te sobra por mes.
(List<GoalOption>, String?) goalOptions(
  String goal,
  num amount,
  int months,
  Profile p,
) {
  final perMonth = amount / months;
  final buy = ((perMonth / 10).ceil() * 10).clamp(10, 1000);
  final below = p.rate > 0 ? ((p.rate * .97) / 10).round() * 10 : 1250;
  final buyMonths = (amount / buy).ceil();

  if (!p.hasIncome) {
    const pct = 20;
    return (
      [
        (
          'Págate primero hasta la meta',
          'Guardás el $pct % de cada cobro que llegue hasta juntar ${money(amount)}.',
          PlanRule(kind: RuleKind.saveGoal, value: pct, goal: amount),
        ),
        (
          'Compra periódica',
          'Comprás ${money(buy)} por mes, pase lo que pase con el dólar. Llegás en $buyMonths meses.',
          PlanRule(kind: RuleKind.buyMonthly, value: buy),
        ),
        goal == 'Protegerme del dólar'
            ? (
                'Comprar si el dólar baja',
                'Solo comprás cuando baja de ${dots(below)}. Puede tardar más: compará antes de elegir.',
                PlanRule(kind: RuleKind.buyOnRate, value: below),
              )
            : (
                'Págate primero, sin tope',
                'Guardás el $pct % de cada cobro y seguís después de la meta.',
                const PlanRule(kind: RuleKind.savePct, value: pct),
              ),
      ],
      null,
    );
  }

  final pct = ((perMonth / p.income * 100 / 5).ceil() * 5).clamp(5, 80);
  final saved = p.income * pct / 100;
  final reachIn = saved > 0 ? (amount / saved).ceil() : months;
  final options = <GoalOption>[
    (
      'Págate primero hasta la meta',
      'Guardás el $pct % de cada cobro (${money(saved.round())}) y llegás en $reachIn meses.',
      PlanRule(kind: RuleKind.saveGoal, value: pct, goal: amount),
    ),
    (
      'Compra periódica',
      'Comprás ${money(buy)} por mes, pase lo que pase con el dólar. Llegás en $buyMonths meses.',
      PlanRule(kind: RuleKind.buyMonthly, value: buy),
    ),
    goal == 'Protegerme del dólar'
        ? (
            'Comprar si el dólar baja',
            'Solo comprás cuando baja de 1.250. Puede tardar más: compará antes de elegir.',
            const PlanRule(kind: RuleKind.buyOnRate, value: 1250),
          )
        : (
            'Págate primero, sin tope',
            'Guardás el $pct % de cada cobro y seguís después de la meta.',
            PlanRule(kind: RuleKind.savePct, value: pct),
          ),
  ];
  final spare = p.income - p.spend;
  final warning = perMonth > spare
      ? 'Para llegar en $months meses necesitás unos ${money(perMonth.round())} por mes y te '
            'sobran unos ${money(spare.round())}. Probá con más meses o una meta menor.'
      : null;
  return (options, warning);
}

/// Resultado de interpretar un objetivo escrito con tus palabras.
class ParsedGoal {
  const ParsedGoal({required this.goal, this.amount, this.months});
  final String goal;
  final int? amount;
  final int? months;
}

String _stripAccents(String s) => s
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ñ', 'n');

/// Extrae intención, monto (US$, ajustado a pasos de 250) y plazo en meses
/// desde un objetivo en texto libre (p. ej. "juntar US$3.000 en 10 meses").
ParsedGoal? parseGoalText(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final s = _stripAccents(trimmed.toLowerCase());

  int? months;
  final mMatch = RegExp(r'(\d+)\s*mes(?:es)?\b').firstMatch(s);
  if (mMatch != null) {
    months = int.tryParse(mMatch.group(1)!)?.clamp(3, 24);
  } else {
    final yMatch = RegExp(r'(\d+)\s*anos?\b').firstMatch(s);
    if (yMatch != null) {
      final y = int.tryParse(yMatch.group(1)!);
      if (y != null) months = (y * 12).clamp(3, 24);
    } else if (s.contains('ano y medio')) {
      months = 18;
    } else if (RegExp(r'\b(un|uno)\s+ano\b').hasMatch(s)) {
      months = 12;
    } else if (RegExp(r'\bdos\s+anos\b').hasMatch(s)) {
      months = 24;
    } else if (s.contains('medio ano')) {
      months = 6;
    }
  }

  // Quita menciones de tiempo para no confundir "12 meses" con un monto.
  final noTime = s
      .replaceAll(RegExp(r'\d+\s*mes(?:es)?\b'), ' ')
      .replaceAll(RegExp(r'\d+\s*anos?\b'), ' ');

  int? amount;
  // Pesos ("$2.000.000", "50 lucas", "2 palos") se convierten a US$ al cambio
  // de hoy; un número suelto se toma en dólares.
  final bare = RegExp(r'\b(\d[\d.]{2,})\b').firstMatch(noTime);
  final usd =
      parseUsd(noTime) ??
      (bare == null
          ? null
          : double.tryParse(bare.group(1)!.replaceAll('.', '')));
  if (usd != null && usd >= 100) {
    amount = ((usd / 250).round() * 250).clamp(500, 10000).toInt();
  }

  final goal =
      (s.contains('proteg') || s.contains('devalua') || s.contains('inflacion'))
      ? 'Protegerme del dólar'
      : (s.contains('emergencia') || s.contains('colchon'))
      ? 'Fondo de emergencia'
      : trimmed;

  return ParsedGoal(goal: goal, amount: amount, months: months);
}

/// Construye un [GoalInterpretResult] local de respaldo usando [parseGoalText] y [goalOptions].
GoalInterpretResult interpretGoalLocally(String text, Profile profile) {
  final parsed = parseGoalText(text);
  if (parsed == null) {
    final (opts, warn) = goalOptions('Fondo de emergencia', 2500, 8, profile);
    return GoalInterpretResult(
      understood: false,
      goalLabel: 'Fondo de emergencia',
      amountUsd: 2500,
      months: 8,
      warning: warn,
      ask: 'Contame para qué querés juntar, cuánto (en US\$) y en cuántos meses.',
      options: [
        for (final (name, detail, rule) in opts)
          GoalOptionModel(name: name, detail: detail, rule: rule),
      ],
    );
  }
  final amount =
      parsed.amount ??
      ((parsed.goal == 'Fondo de emergencia' && profile.spend > 0)
          ? ((profile.spend * 3 / 250).round() * 250).clamp(500, 10000)
          : 2500);
  final months = parsed.months ?? 8;
  final (opts, warn) = goalOptions(parsed.goal, amount, months, profile);
  final hasBoth = parsed.amount != null && parsed.months != null;
  return GoalInterpretResult(
    understood: true,
    goalLabel: parsed.goal,
    amountUsd: amount,
    months: months,
    summary: hasBoth
        ? 'Armamos 3 caminos para juntar ${money(amount)} en $months meses (${parsed.goal}).'
        : 'Tomamos ${money(amount)} en $months meses como punto de partida. Ajustá si querés.',
    warning: warn,
    ask: parsed.amount == null
        ? '¿Tenés un monto aproximado en US\$ para esta meta?'
        : null,
    usedAi: false,
    options: [
      for (final (name, detail, rule) in opts)
        GoalOptionModel(name: name, detail: detail, rule: rule),
    ],
  );
}
