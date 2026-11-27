import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../components/activation_sheet.dart';
import '../components/brand.dart';
import '../components/charts.dart';
import '../components/motion.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

class PlanResultadoScreen extends ConsumerWidget {
  const PlanResultadoScreen(this.rule, {super.key});
  final PlanRule rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(planResultProvider(rule));
    final r = res.value;
    return RamasScaffold(
      back: true,
      bottom: r == null
          ? null
          : Row(
              spacing: 8,
              children: [
                Expanded(
                  child: RamasButton(
                    'Cambiar',
                    kind: RamasButtonKind.soft,
                    onPressed: () => context.canPop()
                        ? context.pop()
                        : context.go('/plan/nuevo'),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: RamasButton(
                    'Activar mi plan',
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final router = GoRouter.of(context);
                      if (!await showActivationSheet(context, rule)) return;
                      await mutate(ref, (repo) => repo.activate(rule));
                      router.go('/planes');
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Tu plan quedó activo. Te pediremos OK antes de cada movimiento.',
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: Pill('Paso 3 de 3 · Resultado')),
              Pill('6 meses'),
            ],
          ),
          Text(rule.title, style: h3(size: 24)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 60,
                      child: r == null
                          ? null
                          : CountUp(r.ganancia, signed: true, style: big()),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      (r?.ganancia ?? 0) < 0
                          ? 'menos que lo que hiciste: este plan habría perdido'
                          : 'más que lo que hiciste, si hubieras usado este plan',
                      style: sans(13.5, color: RamasColors.onViolet),
                    ),
                  ],
                ),
              ),
              if (r != null) Sparkline(r.diff),
            ],
          ),
        ],
      ),
      body: res.ui(
        (r) => ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            _Title('Comparación', 'Tu plata, mes a mes'),
            const SizedBox(height: 8),
            const Wrap(
              spacing: 16,
              children: [
                LegendDot(RamasColors.ochre, 'Lo que hiciste'),
                LegendDot(RamasColors.violet, 'Con tu plan'),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Tocá la gráfica para ver cada mes.',
              style: sans(13, color: RamasColors.inkSoft),
            ),
            const SizedBox(height: 12),
            FadeSlideIn(
              i: 1,
              child: Semantics(
                label:
                    'Gráfica de líneas: con tu plan terminarías en ${money(r.conPlan.last)}; '
                    'lo que hiciste terminó en ${money(r.hecho.last)}.',
                child: PlanLineChart(r),
              ),
            ),
            const SizedBox(height: 24),
            _Title('Mes a mes', '¿Ganó tu plan?'),
            const SizedBox(height: 4),
            Text(
              'Violeta: ganó ese mes. Coral: perdió.',
              style: sans(13, color: RamasColors.inkSoft),
            ),
            const SizedBox(height: 12),
            FadeSlideIn(
              i: 2,
              child: Semantics(
                label:
                    'Columnas: tu plan ganó en ${r.monthly.where((d) => d > 0).length} de ${r.months.length} meses.',
                child: MonthlyDiffChart(r),
              ),
            ),
            const SizedBox(height: 24),
            _Title('Si el futuro cambia', 'Próximos 3 meses'),
            const SizedBox(height: 4),
            Text(
              'Tu plan no siempre gana. Así se vería.',
              style: sans(14.5, color: RamasColors.inkSoft),
            ),
            const SizedBox(height: 14),
            FadeSlideIn(
              i: 3,
              child: Semantics(
                label: [
                  for (final (n, v) in r.scenarios)
                    '$n: ${money(v, signed: true)}',
                ].join('. '),
                child: ScenarioBars(r.scenarios),
              ),
            ),
            Text(
              'Datos de ejemplo · cotización dólar–peso de jun a nov. '
              'El pasado no garantiza el futuro.',
              style: sans(13.5, color: RamasColors.inkSoft),
            ),
            const SizedBox(height: 16),
          ],
        ),
        retry: () => ref.invalidate(planResultProvider(rule)),
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.label, this.title);
  final String label, title;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label.toUpperCase(), style: monoLabel()),
      const SizedBox(height: 6),
      Text(title, style: h3(color: RamasColors.ink, size: 24)),
    ],
  );
}
