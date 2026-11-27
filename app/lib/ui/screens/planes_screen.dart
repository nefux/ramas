import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../components/activation_sheet.dart';
import '../components/brand.dart';
import '../components/charts.dart';
import '../components/motion.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

class PlanesScreen extends ConsumerWidget {
  const PlanesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final planAsync = ref.watch(planProvider);
    final plan = planAsync.value;
    final r = plan == null
        ? null
        : ref.watch(planResultProvider(plan.rule)).value;
    return RamasScaffold(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: plan == null
                    ? const Pill('Sin plan')
                    : plan.paused
                    ? const Pill(
                        'Tu plan · en pausa',
                        bg: RamasColors.amber,
                        fg: RamasColors.ink,
                      )
                    : const Pill(
                        'Tu plan · activo',
                        bg: RamasColors.lime,
                        fg: RamasColors.ink,
                      ),
              ),
              if (plan != null) Pill('Desde ${plan.since}'),
            ],
          ),
          Text(
            plan?.rule.title ??
                (planAsync.hasValue ? 'Aún no tienes un plan' : ''),
            style: h3(size: 26),
          ),
          if (plan == null)
            Text(
              'Escribe cómo quieres cuidar tu plata y mira qué habría pasado.',
              style: sans(13.5, color: RamasColors.onViolet),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 48,
                        child: r == null
                            ? null
                            : CountUp(
                                r.ganancia,
                                signed: true,
                                style: big(size: 48),
                              ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'si lo hubieras usado 6 meses',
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
      body: planAsync.ui(
        (plan) => plan == null ? const _NoPlan() : _PlanBody(plan),
        retry: () => ref.invalidate(planProvider),
      ),
    );
  }
}

class _PlanBody extends ConsumerWidget {
  const _PlanBody(this.plan);
  final ActivePlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListView(
    padding: const EdgeInsets.only(bottom: 16),
    children: [
      if (plan.paused)
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: RamasColors.amberSoft,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: RamasColors.amber),
          ),
          child: Text(
            'En pausa: tu agente no propone nada hasta que lo reanudes.',
            style: sans(13.5, height: 1.4),
          ),
        ),
      Text('LO QUE TU AGENTE RESPETA', style: monoLabel()),
      const SizedBox(height: 8),
      for (final (i, (k, v)) in planRows(plan.rule).indexed)
        FadeSlideIn(
          i: i,
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: RamasColors.card,
              borderRadius: BorderRadius.circular(RamasRadius.s),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text(k, style: sans(15)),
                Flexible(
                  child: Text(
                    v,
                    textAlign: TextAlign.right,
                    style: sans(15, w: FontWeight.w700, ls: -.02),
                  ),
                ),
              ],
            ),
          ),
        ),
      const SizedBox(height: 12),
      RamasButton(
        'Ver cómo le fue',
        onPressed: () => context.push('/plan/resultado', extra: plan.rule),
      ),
      const SizedBox(height: 8),
      RamasButton(
        'Probar otro plan',
        kind: RamasButtonKind.soft,
        onPressed: () => context.push('/plan/nuevo'),
      ),
      const SizedBox(height: 8),
      RamasButton(
        plan.paused ? 'Reanudar mi plan' : 'Pausar mi plan',
        kind: RamasButtonKind.soft,
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          await mutate(ref, (r) => r.setPaused(!plan.paused));
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  plan.paused
                      ? 'Plan reanudado: tu agente vuelve a proponer.'
                      : 'Plan en pausa: tu agente no propone nada.',
                ),
              ),
            );
        },
      ),
    ],
  );
}

class _NoPlan extends StatelessWidget {
  const _NoPlan();
  @override
  Widget build(BuildContext context) => ListView(
    children: [
      const EmptyState(
        'Sin plan, tu agente no propone nada. Prueba uno: no se mueve plata.',
      ),
      RamasButton(
        'Probar un plan',
        onPressed: () => context.push('/plan/nuevo'),
      ),
    ],
  );
}
