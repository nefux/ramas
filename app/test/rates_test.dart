import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/data/models.dart';
import 'package:ramas/data/money_parse.dart';
import 'package:ramas/data/plan_parser.dart';
import 'package:ramas/data/simulation.dart';

void main() {
  test('montos con jerga argentina: pesos y dólares', () {
    expect(parseMoney(r'juntar $2.000.000'), (amount: 2000000.0, pesos: true));
    expect(parseMoney('50 lucas'), (amount: 50000.0, pesos: true));
    expect(parseMoney('3 lucas verdes'), (amount: 3000.0, pesos: false));
    expect(parseMoney('2 palos'), (amount: 2000000.0, pesos: true));
    expect(parseMoney(r'US$300'), (amount: 300.0, pesos: false));
    expect(parseUsd('100 mil pesos')!.round(), 78); // 100.000 / 1.280
  });

  test('el intérprete local convierte pesos con la cotización de hoy', () {
    expect(
      parsePlan('apartar 50 lucas por mes'),
      const PlanRule(kind: RuleKind.saveFixed, value: 40),
    );
    expect(
      parsePlan(r'Guardar US$50 cada vez que me paguen'),
      const PlanRule(kind: RuleKind.saveFixed, value: 50),
    );
  });

  test(
    'simulación con el dólar real: gana cuando sube, pierde cuando baja',
    () {
      final r = simulatePlan(const PlanRule(kind: RuleKind.savePct, value: 30));
      final sep = r.steps[3], oct = r.steps[4];
      expect(sep.rateChangePct, greaterThan(0));
      expect(sep.delta, greaterThan(0));
      expect(oct.rateChangePct, lessThan(0));
      expect(oct.delta, lessThan(0));
      expect(r.rates, [1180, 1240, 1190, 1310, 1240, 1280]);
      expect(r.ganancia, 75);
    },
  );

  test('avisos según la cotización: umbral que nunca se cumple', () {
    final w = rateWarnings(
      const PlanRule(kind: RuleKind.buyOnRate, value: 1100),
    );
    expect(w.single, contains('nunca bajó'));
    final s = simulatePlan(
      const PlanRule(kind: RuleKind.buyOnRate, value: 1100),
    );
    expect(s.activeMonths, 0);
    expect(s.summary, contains('nunca se habría activado'));
  });
}
