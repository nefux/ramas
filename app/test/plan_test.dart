import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/data/models.dart';
import 'package:ramas/data/plan_parser.dart';
import 'package:ramas/data/repository.dart';

void main() {
  group('intérprete de planes', () {
    test('entiende los 4 ejemplos de la demo', () {
      expect(
        parsePlan(planExamples[0]),
        const PlanRule(kind: RuleKind.savePct, value: 30),
      );
      expect(
        parsePlan(planExamples[1]),
        const PlanRule(kind: RuleKind.yieldIdle, value: 7),
      );
      expect(
        parsePlan(planExamples[2]),
        const PlanRule(kind: RuleKind.convertOnRate, value: 1250),
      );
      expect(
        parsePlan(planExamples[3]),
        const PlanRule(kind: RuleKind.saveFixed, value: 50),
      );
    });

    test('variantes y textos que no entiende', () {
      expect(parsePlan('quiero ahorrar 15% de mi sueldo')?.value, 15);
      expect(parsePlan('guardar el 300 %')?.value, 80); // se acota al máximo
      expect(parsePlan('comprar una moto'), isNull);
    });
  });

  group('demo', () {
    test('el plan cambia el resultado', () async {
      final repo = DemoRepository();
      final a = await repo.testPlan(
        const PlanRule(kind: RuleKind.savePct, value: 30),
      );
      final b = await repo.testPlan(
        const PlanRule(kind: RuleKind.savePct, value: 60),
      );
      // Con la cotización real de cada mes (simulation.dart).
      expect(a.ganancia, 75);
      expect(b.ganancia, greaterThan(a.ganancia));
      expect(a.steps, hasLength(6));
      expect(a.summary, contains('US\$75 más'));
    });

    test(
      'un cobro respeta el límite y aprobar mueve la plata una sola vez',
      () async {
        final repo = DemoRepository();
        final first = (await repo.proposals()).single;
        await repo.approve(first.id);
        await repo.approve(first.id); // doble toque: no vuelve a mover
        expect((await repo.account()).dolares, 871 + 360);

        await repo.activate(
          const PlanRule(kind: RuleKind.savePct, value: 80, limit: 300),
        );
        await repo.income(1200);
        expect((await repo.proposals()).single.amount, 300);
      },
    );

    test('pasan 7 días: lo pendiente vence sin mover plata', () async {
      final repo = DemoRepository();
      final before = await repo.account();
      await repo.tick(7);
      expect(await repo.proposals(), isEmpty);
      final after = await repo.account();
      expect(after.pesos, before.pesos);
      expect(after.dolares, before.dolares);
      expect(
        (await repo.history()).any((h) => h.status == HistoryStatus.expired),
        isTrue,
      );
    });

    test(
      'plan en pausa no propone; el dólar baja dispara "pasar a pesos"',
      () async {
        final repo = DemoRepository();
        await repo.tick(1); // limpia la propuesta inicial
        await repo.setPaused(true);
        await repo.income(1200);
        expect(await repo.proposals(), isEmpty);

        await repo.activate(
          const PlanRule(kind: RuleKind.convertOnRate, value: 1250),
        );
        await repo.rateChange(-.05); // 1.280 → 1.216
        expect((await repo.proposals()).single.dPesos, greaterThan(0));
      },
    );
  });
}
