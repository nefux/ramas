import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../components/activation_sheet.dart';
import '../../core/money.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/charts.dart';
import '../components/motion.dart';
import '../components/onboarding.dart';
import '../components/option_row.dart';
import '../../state/seen.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';
import 'plan_opciones_screen.dart';

class PlanesScreen extends ConsumerWidget {
  const PlanesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final planAsync = ref.watch(planProvider);
    final plan = planAsync.value;
    final planRes = plan == null
        ? null
        : ref.watch(planResultProvider(plan.rule));
    final r = planRes?.value;
    final pastAsync = ref.watch(pastPlansProvider);
    final past = pastAsync.value ?? const <PlanVersion>[];
    return RamasScaffold(
      wide: true,
      // Escritorio: cómo le fue al plan en cifras y la historia de tus ramas.
      aside: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (r != null) ...[
            DeskSection(
              'CÓMO LE FUE · 6 MESES',
              child: DeskStats([
                DeskStat(
                  money(r.ganancia, signed: true),
                  'contra lo que hiciste',
                  color: RamasColors.lime,
                ),
                DeskStat(
                  '${r.monthly.where((d) => d > 0).length} de ${r.months.length}',
                  'meses en que ganó',
                ),
                DeskStat(
                  money(
                    r.monthly.reduce((a, b) => a > b ? a : b),
                    signed: true,
                  ),
                  'mejor mes',
                ),
                DeskStat(
                  money(
                    r.monthly.reduce((a, b) => a < b ? a : b),
                    signed: true,
                  ),
                  'peor mes',
                ),
              ]),
            ),
            const SizedBox(height: 28),
          ],
          if (planAsync.isLoading && !planAsync.hasValue)
            const DeskSection(
              'TU HISTORIA DE RAMAS',
              child: SkeletonBox(height: 90, onViolet: true),
            )
          else if (plan != null || past.isNotEmpty)
            DeskSection(
              'TU HISTORIA DE RAMAS',
              child: DeskTimeline([
                if (plan != null)
                  DeskStep(
                    plan.rule.title,
                    sub: plan.paused
                        ? 'En pausa · desde ${plan.since}'
                        : 'Activo · desde ${plan.since}',
                    current: true,
                    onTap: () =>
                        context.push('/plan/resultado', extra: plan.rule),
                  ),
                for (final v in past)
                  DeskStep(
                    v.rule.title,
                    sub: '${v.since} – ${v.until} · clic para comparar',
                    done: true,
                    onTap: () => context.push(
                      '/plan/resultado',
                      extra: (v.rule, [?plan?.rule]),
                    ),
                  ),
              ]),
            ),
        ],
      ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: planAsync.isLoading && !planAsync.hasValue
                    ? const SkeletonBox(
                        width: 100,
                        height: 26,
                        onViolet: true,
                        radius: 99,
                      )
                    : plan == null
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
          if (planAsync.isLoading && !planAsync.hasValue)
            const SkeletonBox(width: 250, height: 60, onViolet: true)
          else
            Text(
              plan?.rule.title ??
                  (planAsync.hasValue
                      ? 'Aún no tenés un plan'
                      : 'No pudimos ver tu plan'),
              style: h3(size: 26),
            ),
          if (planAsync.isLoading && !planAsync.hasValue)
            const SkeletonBox(width: 190, height: 14, onViolet: true)
          else if (plan == null)
            Text(
              planAsync.hasValue
                  ? 'Escribí cómo querés cuidar tu plata y mirá qué habría pasado.'
                  : 'Probá de nuevo en unos segundos.',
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
                            ? ((planRes?.isLoading ?? false)
                                  ? const Align(
                                      alignment: Alignment.centerLeft,
                                      child: SkeletonBox(
                                        width: 140,
                                        height: 42,
                                        onViolet: true,
                                      ),
                                    )
                                  : null)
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

class _PlanBody extends ConsumerStatefulWidget {
  const _PlanBody(this.plan);
  final ActivePlan plan;
  @override
  ConsumerState<_PlanBody> createState() => _PlanBodyState();
}

class _PlanBodyState extends ConsumerState<_PlanBody> {
  bool _pausing = false;

  ActivePlan get plan => widget.plan;

  Future<void> _togglePause() async {
    if (_pausing) return;
    setState(() => _pausing = true);
    final wasPaused = plan.paused;
    await act<void>(
      context,
      ref,
      (r) => r.setPaused(!wasPaused),
      done: (_) => wasPaused
          ? 'Plan reanudado: tu agente vuelve a proponer.'
          : 'Plan en pausa: tu agente no propone nada.',
    );
    if (mounted) setState(() => _pausing = false);
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    color: RamasColors.violet,
    onRefresh: () async {
      refreshAll(ref);
      await ref.read(planProvider.future).catchError((_) => plan);
    },
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        // En pantallas anchas: lo que respeta tu agente a la izquierda,
        // opciones y ramas pasadas a la derecha.
        AdaptiveColumns(
          breakpoint: 700,
          primaryFlex: 1,
          secondaryFlex: 1,
          primary: [
            const TipCard(
              Seen.tipRamas,
              '**¿Qué es una rama?** Una variante de tu plan: cambiás un número, '
              'la probás aparte y la comparás con la original antes de activarla.',
              icon: Icons.call_split_rounded,
            ),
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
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
          ],
          secondary: [
            Text('OPCIONES', style: monoLabel()),
            const SizedBox(height: 8),
            OptionRow(
              Icons.insights_rounded,
              'Ver cómo le fue',
              'Qué habría pasado en los últimos 6 meses',
              onTap: () => context.push('/plan/resultado', extra: plan.rule),
            ),
            OptionRow(
              Icons.add_rounded,
              'Crear otro plan',
              'Con tus palabras, con un objetivo o con sugerencias',
              onTap: () => showPlanChooser(context),
            ),
            OptionRow(
              Icons.call_split_rounded,
              'Crear una rama desde este plan',
              'Probá una variante y comparala con la original',
              onTap: () => context.push(
                '/plan/rama',
                extra: (plan.rule, 'tu plan activo'),
              ),
            ),
            OptionRow(
              plan.paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              _pausing
                  ? (plan.paused ? 'Reanudando…' : 'Pausando…')
                  : (plan.paused ? 'Reanudar mi plan' : 'Pausar mi plan'),
              plan.paused
                  ? 'Tu agente vuelve a proponer movimientos'
                  : 'Tu agente deja de proponer hasta que lo reanudes',
              onTap: _togglePause,
            ),
            const SizedBox(height: 22),
            _PastBranches(active: plan.rule),
          ],
        ),
      ],
    ),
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

class _NoPlan extends ConsumerWidget {
  const _NoPlan();
  @override
  Widget build(BuildContext context, WidgetRef ref) => RefreshIndicator(
    color: RamasColors.violet,
    onRefresh: () async {
      refreshAll(ref);
      await ref.read(planProvider.future).catchError((_) => null);
    },
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: const [
        EmptyState(
          'Sin plan, tu agente no propone nada. Probá uno: no se mueve plata.',
        ),
        PlanChoices(),
        SizedBox(height: 22),
        _PastBranches(),
      ],
    ),
  );
}
