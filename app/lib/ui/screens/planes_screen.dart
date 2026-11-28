import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../data/templates.dart';
import '../../state/providers.dart';
import '../components/activation_sheet.dart';
import '../components/brand.dart';
import '../components/charts.dart';
import '../components/motion.dart';
import '../components/option_row.dart';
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
                (planAsync.hasValue ? 'Aún no tenés un plan' : ''),
            style: h3(size: 26),
          ),
          if (plan == null)
            Text(
              'Escribí cómo querés cuidar tu plata y mirá qué habría pasado.',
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
            'En pausa: tu agente no propone nada hasta que lo reanudés.',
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
      const SizedBox(height: 14),
      Text('OPCIONES', style: monoLabel()),
      const SizedBox(height: 8),
      OptionRow(
        Icons.insights_rounded,
        'Ver cómo le fue',
        'Qué habría pasado en los últimos 6 meses',
        onTap: () => context.push('/plan/resultado', extra: plan.rule),
      ),
      OptionRow(
        Icons.call_split_rounded,
        'Crear una rama desde este plan',
        'Probá una variante y comparala con la original',
        onTap: () =>
            context.push('/plan/rama', extra: (plan.rule, 'tu plan activo')),
      ),
      OptionRow(
        plan.paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
        plan.paused ? 'Reanudar mi plan' : 'Pausar mi plan',
        plan.paused
            ? 'Tu agente vuelve a proponer movimientos'
            : 'Tu agente deja de proponer hasta que lo reanudes',
        onTap: () async {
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
      const SizedBox(height: 22),
      _PastBranches(active: plan.rule),
      const _Ideas(),
    ],
  );
}

/// Planes que estuvieron activos: se comparan con el actual o se usan de base.
class _PastBranches extends ConsumerWidget {
  const _PastBranches({this.active});
  final PlanRule? active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final past = ref.watch(pastPlansProvider).value ?? const <PlanVersion>[];
    if (past.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('TUS RAMAS PASADAS', style: monoLabel()),
        const SizedBox(height: 8),
        for (final v in past)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: RamasColors.border),
              borderRadius: BorderRadius.circular(RamasRadius.s),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  v.rule.title,
                  style: sans(15, w: FontWeight.w700, ls: -.02),
                ),
                Text(
                  'Activa del ${v.since} al ${v.until}',
                  style: sans(12.5, color: RamasColors.inkSoft),
                ),
                Wrap(
                  children: [
                    TextButton(
                      onPressed: () => context.push(
                        '/plan/resultado',
                        extra: (v.rule, [?active]),
                      ),
                      child: Text(
                        active == null
                            ? 'Ver cómo le fue'
                            : 'Comparar con tu plan',
                        style: sans(
                          13.5,
                          w: FontWeight.w600,
                          color: RamasColors.violet,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => context.push(
                        '/plan/rama',
                        extra: (v.rule, 'tu plan del ${v.since} al ${v.until}'),
                      ),
                      child: Text(
                        'Crear rama desde acá',
                        style: sans(
                          13.5,
                          w: FontWeight.w600,
                          color: RamasColors.violet,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
      ],
    );
  }
}

/// Plantillas basadas en principios comunes, más el armado por objetivo.
class _Ideas extends StatelessWidget {
  const _Ideas();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('IDEAS PARA EMPEZAR', style: monoLabel()),
      const SizedBox(height: 4),
      Text(
        'Principios comunes de finanzas personales, listos para probar con tu historial. '
        'No son recomendaciones: vos elegís.',
        style: sans(12.5, color: RamasColors.inkSoft, height: 1.4),
      ),
      const SizedBox(height: 10),
      OptionRow(
        Icons.flag_outlined,
        'Armar con mi objetivo',
        'Elegí para qué juntar y te mostramos caminos',
        onTap: () => context.push('/plan/objetivo'),
      ),
      const SizedBox(height: 10),
      for (final t in planTemplates)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: RamasColors.card,
            borderRadius: BorderRadius.circular(RamasRadius.s),
            child: InkWell(
              borderRadius: BorderRadius.circular(RamasRadius.s),
              onTap: () => context.push('/plan/rama', extra: (t.rule, t.name)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.name,
                            style: sans(15, w: FontWeight.w700, ls: -.02),
                          ),
                          const SizedBox(height: 2),
                          Text(t.why, style: sans(13.5, height: 1.4)),
                          const SizedBox(height: 4),
                          Text(
                            t.source,
                            style: sans(
                              12,
                              color: RamasColors.inkSoft,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: RamasColors.inkSoft,
                    ),
                  ],
                ),
              ),
            ),
          ),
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
        'Sin plan, tu agente no propone nada. Probá uno: no se mueve plata.',
      ),
      RamasButton(
        'Escribir mi plan',
        kind: RamasButtonKind.soft,
        onPressed: () => context.push('/plan/nuevo'),
      ),
      const SizedBox(height: 22),
      const _PastBranches(),
      const _Ideas(),
    ],
  );
}
