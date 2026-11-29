import 'dart:math' as math;

import '../core/money.dart';
import 'models.dart';

/// Simulador con la cotización real del dólar (jun–nov). Es el mismo modelo que
/// el backend (`api/_ramas/simulator.py`), para que la cuenta de ejemplo sin
/// servidor muestre exactamente lo mismo.
///
/// - Cada mes entra el cobro (US$1.200, en pesos) y se gastan US$840 en pesos,
///   a la cotización de ese mes.
/// - "Lo que hiciste": lo que sobra queda en pesos, sin hacer nada.
/// - "Con este plan": la regla actúa a la cotización real de ese mes, respetando
///   el límite por movimiento y el colchón en pesos.
/// - Todo se valúa en dólares al cierre de cada mes.
abstract final class RatesHistory {
  static const months = ['jun', 'jul', 'ago', 'sep', 'oct', 'nov'];
  static const monthNames = [
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
  ];

  /// Dólar MEP (pesos por dólar): promedio, mínimo, máximo y cierre del mes.
  static const avg = [1165.0, 1225.0, 1205.0, 1290.0, 1255.0, 1275.0];
  static const low = [1140.0, 1195.0, 1170.0, 1240.0, 1215.0, 1250.0];
  static const high = [1190.0, 1255.0, 1245.0, 1330.0, 1300.0, 1295.0];
  static const close = [1180.0, 1240.0, 1190.0, 1310.0, 1240.0, 1280.0];
  static double get today => close.last;
  static double get min6 => low.reduce(math.min);
  static double get max6 => high.reduce(math.max);

  static const income = 1200.0;
  static const spend = 840.0;
  static const startPesos = 450000.0;
  static const startDolares = 300.0;
  static const pesosMonthlyYield = .345 / 12;
  static const usdMonthlyYield = .10 / 12;
}

class _Wallet {
  double pesos = RatesHistory.startPesos;
  double dolares = RatesHistory.startDolares;
  double savedTowardGoal = 0;
  double value(double close) => dolares + pesos / close;
}

double _buy(_Wallet w, double usd, double rate, PlanRule r) {
  var u = math.min(usd, r.limit.toDouble());
  final available = math.max(0.0, w.pesos - r.cushion);
  u = math.min(u, available / rate);
  if (u < 1) return 0;
  w.pesos -= u * rate;
  w.dolares += u;
  return u;
}

double _sell(_Wallet w, double usd, double rate, PlanRule r) {
  final u = [usd, r.limit.toDouble(), w.dolares].reduce(math.min);
  if (u < 1) return 0;
  w.dolares -= u;
  w.pesos += u * rate;
  return u;
}

(String?, double) _apply(_Wallet w, PlanRule r, double rate, double low) {
  final v = r.value.toDouble();
  String m(double x) => money(x.round());
  switch (r.kind) {
    case RuleKind.savePct:
      final u = _buy(w, RatesHistory.income * v / 100, rate, r);
      return (u > 0 ? 'Guardaste ${m(u)} en dólares a ${ars(rate)}' : null, u);
    case RuleKind.saveFixed || RuleKind.buyMonthly:
      final u = _buy(w, v, rate, r);
      return (u > 0 ? 'Compraste ${m(u)} a ${ars(rate)}' : null, u);
    case RuleKind.saveGoal:
      final missing = math.max(0.0, r.goal - w.savedTowardGoal);
      if (missing <= 0) return ('Meta cumplida: no apartó más', 0.0);
      final u = _buy(
        w,
        math.min(RatesHistory.income * v / 100, missing),
        rate,
        r,
      );
      w.savedTowardGoal += u;
      return (
        u > 0 ? 'Apartaste ${m(u)} para tu meta a ${ars(rate)}' : null,
        u,
      );
    case RuleKind.buyOnRate:
      if (low < v) {
        final price = math.min(v, rate);
        final u = _buy(w, r.limit.toDouble(), price, r);
        return (
          u > 0
              ? 'El dólar bajó a ${ars(low)}: compraste ${m(u)} a ${ars(price)}'
              : null,
          u,
        );
      }
      return (null, 0.0);
    case RuleKind.convertOnRate:
      if (low < v) {
        final price = math.min(v, rate);
        final u = _sell(w, r.limit.toDouble(), price, r);
        return (
          u > 0
              ? 'El dólar bajó a ${ars(low)}: pasaste ${m(u)} a pesos a ${ars(price)}'
              : null,
          u,
        );
      }
      return (null, 0.0);
    case RuleKind.yieldIdle:
      final active = math.max(0.0, (30 - v) / 30);
      final idle = math.max(0.0, w.pesos - RatesHistory.spend * rate * .5);
      final gp = idle * RatesHistory.pesosMonthlyYield * active;
      final gu = w.dolares * RatesHistory.usdMonthlyYield * active;
      w.pesos += gp;
      w.dolares += gu;
      final total = gp / rate + gu;
      return (total >= 1 ? 'Tu plata parada rindió ${m(total)}' : null, total);
  }
}

List<double> _run(
  PlanRule? r,
  List<double> rates,
  List<double> lows,
  List<double> closes,
) {
  final w = _Wallet();
  final out = <double>[];
  for (var i = 0; i < rates.length; i++) {
    w.pesos += RatesHistory.income * rates[i];
    if (r != null) _apply(w, r, rates[i], lows[i]);
    w.pesos -= RatesHistory.spend * rates[i];
    out.add(w.value(closes[i]));
  }
  return out;
}

/// Simula [r] en los últimos 6 meses con la cotización de cada mes.
PlanResult simulatePlan(PlanRule r) {
  final base = _Wallet(), plan = _Wallet();
  final hecho = <num>[], conPlan = <num>[];
  final steps = <PlanStep>[];
  var moved = 0.0, active = 0, prevDiff = 0.0;

  for (var i = 0; i < 6; i++) {
    final rate = RatesHistory.avg[i], close = RatesHistory.close[i];
    base.pesos += RatesHistory.income * rate;
    plan.pesos += RatesHistory.income * rate;
    final (action, usd) = _apply(plan, r, rate, RatesHistory.low[i]);
    base.pesos -= RatesHistory.spend * rate;
    plan.pesos -= RatesHistory.spend * rate;

    final b = base.value(close), p = plan.value(close);
    hecho.add(b.round());
    conPlan.add(p.round());
    final diff = p - b, delta = diff - prevDiff;
    prevDiff = diff;
    if (usd > 0) {
      moved += usd;
      active++;
    }
    final change = i == 0 ? 0.0 : (close / RatesHistory.close[i - 1] - 1) * 100;
    steps.add(
      PlanStep(
        month: RatesHistory.months[i],
        rate: rate.round(),
        rateClose: close.round(),
        rateChangePct: (change * 10).round() / 10,
        action: action,
        usdMoved: usd.round(),
        delta: delta.round(),
        note: _note(r, i, change, action, delta),
      ),
    );
  }

  final ganancia = conPlan.last - hecho.last;
  return PlanResult(
    months: RatesHistory.months,
    hecho: hecho,
    conPlan: conPlan,
    scenarios: _scenarios(r, ganancia),
    dataSource: 'Cuenta de ejemplo · cobro US\$1.200, gasto US\$840 por mes',
    rateSource: 'Dólar MEP mensual · jun–nov',
    rates: [for (final c in RatesHistory.close) c.round()],
    steps: steps,
    summary: _summary(r, ganancia, moved, active),
    insights: _insights(r, active),
    usdMoved: moved.round(),
    activeMonths: active,
  );
}

String _note(PlanRule r, int i, double change, String? action, double delta) {
  final name = RatesHistory.monthNames[i];
  final cap = '${name[0].toUpperCase()}${name.substring(1)}';
  final close = RatesHistory.close[i];
  final dollar = i == 0
      ? 'El dólar cerró en ${ars(close)}'
      : change.abs() < .5
      ? 'El dólar casi no se movió (${ars(close)})'
      : 'El dólar ${change > 0 ? 'subió' : 'bajó'} ${change.abs().round()} % (a ${ars(close)})';
  if (action == null) {
    final what =
        r.kind == RuleKind.buyOnRate || r.kind == RuleKind.convertOnRate
        ? 'nunca bajó de ${ars(r.value)}, así que tu plan no hizo nada'
        : 'tu plan no movió plata';
    return '$cap: ${dollar[0].toLowerCase()}${dollar.substring(1)} y $what.';
  }
  final effect = delta.abs() < 1
      ? 'Ese mes quedaste igual.'
      : delta > 0
      ? 'Ese mes tu plan sumó ${money(delta.round())} frente a lo que hiciste.'
      : 'Ese mes tu plan quedó ${money((-delta).round())} abajo de lo que hiciste.';
  return '$cap: $dollar. $action. $effect';
}

String _summary(PlanRule r, num ganancia, double moved, int active) {
  final first = RatesHistory.close.first, last = RatesHistory.close.last;
  final trend = (last / first - 1) * 100;
  final dollar =
      'el dólar pasó de ${ars(first)} a ${ars(last)} (${trend >= 0 ? '+' : ''}${trend.round()} %)';
  final String what;
  if (r.kind == RuleKind.yieldIdle) {
    what = 'tu plata parada habría rendido unos ${money(moved.round())}';
  } else if (active == 0) {
    return 'En estos 6 meses $dollar y tu plan nunca se habría activado: '
        'terminarías igual que con lo que hiciste.';
  } else {
    final where = r.kind == RuleKind.convertOnRate ? 'pesos' : 'dólares';
    what =
        'habrías pasado ${money(moved.round())} a $where en $active ${active == 1 ? 'mes' : 'meses'}';
  }
  final result = ganancia.abs() < 1
      ? 'terminarías prácticamente igual que con lo que hiciste'
      : ganancia > 0
      ? 'hoy tendrías ${money(ganancia.round())} más que con lo que hiciste'
      : 'hoy tendrías ${money((-ganancia).round())} menos que con lo que hiciste';
  if (r.kind == RuleKind.yieldIdle) return 'Con este plan $what: $result.';
  return 'Con este plan $what. Como $dollar, $result.';
}

List<String> _insights(PlanRule r, int active) {
  final out = <String>[];
  final v = r.value;
  switch (r.kind) {
    case RuleKind.savePct ||
        RuleKind.saveFixed ||
        RuleKind.buyMonthly ||
        RuleKind.saveGoal:
      out
        ..add(
          'Comprar todos los meses promedia la cotización: no adivinás cuándo es barato, '
          'pero los meses en que el dólar sube te protegen.',
        )
        ..add(
          'Lo que más sumó fue lo que compraste antes de las subidas (junio y agosto); '
          'lo de septiembre lo compraste caro (${ars(RatesHistory.avg[3])}).',
        );
    case RuleKind.buyOnRate:
      out
        ..add(
          active == 0
              ? 'En estos 6 meses el dólar se movió entre ${ars(RatesHistory.min6)} y '
                    '${ars(RatesHistory.max6)}: con un umbral de ${ars(v)} tu plan nunca habría comprado.'
              : active == 6
              ? 'El dólar estuvo por debajo de ${ars(v)} todos los meses: en la práctica es una compra mensual.'
              : 'Compró solo en $active de 6 meses, cuando el dólar bajó de ${ars(v)}.',
        )
        ..add(
          'Esperar a que baje puede salir mejor, pero si no baja te quedás sin comprar.',
        );
    case RuleKind.convertOnRate:
      out.add(
        'Pasar a pesos cuando el dólar baja suele salir caro si después rebota: '
        'en septiembre subió 10 % en un mes.',
      );
      if (active == 0) {
        out.add('Con ${ars(v)} como umbral, no se habría activado nunca.');
      }
    case RuleKind.yieldIdle:
      out
        ..add(
          'Los pesos en belo rinden 34,5 % anual y los dólares 10 %: '
          'cuanto antes ponés a rendir lo que no usás, más gana.',
        )
        ..add(
          'Con ${v.round()} días sin usar, tu plata rinde el resto del mes.',
        );
  }
  out.add(
    'Tu agente nunca mueve más de ${money(r.limit)} por vez ni toca los '
    '${ars(r.cushion)} de tu colchón en pesos.',
  );
  return out.take(3).toList();
}

List<(String, num)> _scenarios(PlanRule r, num gananciaHoy) => [
  for (final (label, factor) in const [
    ('El dólar sube 10 %', 1.10),
    ('El dólar queda igual', 1.00),
    ('El dólar baja 15 %', .85),
  ])
    (label, _scenario(r, factor) - gananciaHoy),
];

num _scenario(PlanRule r, double factor) {
  final today = RatesHistory.today, target = today * factor;
  final future = [
    for (var j = 0; j < 3; j++) today + (target - today) * (j + 1) / 3,
  ];
  final rates = [...RatesHistory.avg, ...future];
  final closes = [...RatesHistory.close, ...future];
  final lows = [...RatesHistory.low, for (final f in future) f * .98];
  final base = _run(null, rates, lows, closes);
  final plan = _run(r, rates, lows, closes);
  return (plan.last - base.last).round();
}

/// Avisos según la cotización real (mismos que el backend): umbrales que nunca
/// se cumplen, que se cumplen siempre, y equivalencias en pesos.
List<String> rateWarnings(PlanRule r) {
  final v = r.value.toDouble();
  final today = RatesHistory.today, low = RatesHistory.min6;
  const spare = RatesHistory.income - RatesHistory.spend;
  final out = <String>[];
  switch (r.kind) {
    case RuleKind.buyOnRate || RuleKind.convertOnRate:
      if (v <= low) {
        out.add(
          'En los últimos 6 meses el dólar nunca bajó de ${ars(low)} (hoy está a ${ars(today)}): '
          'con ${ars(v)} este plan no se habría activado.',
        );
      } else if (v >= today) {
        out.add(
          'Hoy el dólar está a ${ars(today)}, por debajo de ${ars(v)}: '
          'tu plan se activaría enseguida y casi todos los meses.',
        );
      }
      if (r.kind == RuleKind.convertOnRate) {
        out.add(
          'Ojo: pasar a pesos cuando el dólar baja suele salir caro si después rebota.',
        );
      }
    case RuleKind.savePct || RuleKind.saveGoal:
      final usd = RatesHistory.income * v / 100;
      if (usd > r.limit) {
        out.add(
          'El ${v.round()} % de tu cobro son ${money(usd)} y tu límite es ${money(r.limit)}: '
          'cada mes vas a pasar como máximo ${money(r.limit)}.',
        );
      } else {
        out.add(
          'Cada cobro vas a pasar unos ${money(usd)} a dólares (≈ ${ars(usd * today)} al cambio de hoy).',
        );
      }
      if (usd > spare) {
        out.add(
          'Es más de lo que te sobra por mes (unos ${money(spare)}): '
          'puede que tengas que usar ahorros para tus gastos.',
        );
      }
    case RuleKind.saveFixed || RuleKind.buyMonthly:
      out.add('${money(v)} por mes son ≈ ${ars(v * today)} al cambio de hoy.');
      if (v > spare) {
        out.add('Es más de lo que te sobra por mes (unos ${money(spare)}).');
      }
    case RuleKind.yieldIdle:
      break;
  }
  return out;
}
