import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout.dart';
import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../data/templates.dart';
import '../../state/providers.dart';
import '../components/activation_sheet.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/charts.dart';
import '../components/motion.dart';
import '../components/onboarding.dart';
import '../../state/seen.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

/// `/plan/resultado`: qué habría pasado con [rule] y, opcionalmente, con otras
/// ramas en la misma gráfica (hasta 2), sin ordenarlas por ganancia.
class PlanResultadoScreen extends ConsumerStatefulWidget {
  const PlanResultadoScreen(this.rule, {super.key, this.compare = const []});
  final PlanRule rule;
  final List<PlanRule> compare;
  @override
  ConsumerState<PlanResultadoScreen> createState() => _ResultadoState();
}

class _ResultadoState extends ConsumerState<PlanResultadoScreen> {
  late final List<PlanRule> _others = widget.compare.take(2).toList();
  bool _activating = false;

  @override
  void initState() {
    super.initState();
    // Primeros pasos: ya probó un plan.
    Future.microtask(() => ref.read(seenProvider.notifier).mark(Seen.stepPlan));
  }

  PlanRule get rule => widget.rule;

  Future<void> _activate() async {
    if (_activating) return;
    final router = GoRouter.of(context);
    if (!await showActivationSheet(context, rule) || !mounted) return;
    setState(() => _activating = true);
    final ok = await act<void>(
      context,
      ref,
      (repo) => repo.activate(rule),
      done: (_) =>
          'Tu plan quedó activo. Te pediremos OK antes de cada movimiento.',
    );
    if (!mounted) return;
    setState(() => _activating = false);
    if (ok) {
      await ref.read(seenProvider.notifier).mark(Seen.stepActivar);
      router.go('/planes');
    }
  }

  Future<void> _addBranch() async {
    final picked = await showBranchPicker(
      context,
      ref,
      exclude: [rule, ..._others],
    );
    if (picked != null) setState(() => _others.add(picked));
  }

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(planResultProvider(rule));
    final r = res.value;
    final others = [
      for (final (i, o) in _others.indexed)
        if (ref.watch(planResultProvider(o)).value case final or?)
          (o, or, branchColors[i]),
    ];
    return RamasScaffold(
      back: true,
      wide: true,
      // Escritorio: el resultado en cifras, las reglas y en qué paso estás.
      aside: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (r != null) ...[
            DeskSection(
              'EN NÚMEROS',
              child: DeskStats([
                DeskStat(
                  '${r.monthly.where((d) => d > 0).length} de ${r.months.length}',
                  'meses en que ganó',
                ),
                DeskStat(money(r.conPlan.last), 'terminarías con'),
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
          DeskSection(
            'LO QUE RESPETARÍA TU AGENTE',
            child: DeskKeyValues(planRows(rule)),
          ),
          const SizedBox(height: 28),
          const PlanStepsAside(2),
        ],
      ),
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
                    loading: _activating,
                    onPressed: _activate,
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
              Flexible(child: Pill('Resultado · simulación')),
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
                          ? (res.isLoading
                                ? const Align(
                                    alignment: Alignment.centerLeft,
                                    child: SkeletonBox(
                                      width: 160,
                                      height: 46,
                                      onViolet: true,
                                    ),
                                  )
                                : null)
                          : CountUp(r.ganancia, signed: true, style: big()),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      r == null
                          ? (res.isLoading
                                ? 'Probando tu plan con tus últimos 6 meses…'
                                : '')
                          : r.ganancia < 0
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
        loading: const Skeleton(rows: Skeleton.chart),
        (r) => ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            // En pantallas anchas: la comparación grande a la izquierda y el
            // detalle mes a mes y los escenarios a la derecha.
            AdaptiveColumns(
              primary: [
                const TipCard(
                  Seen.tipResultado,
                  '**Cómo leer esto:** la línea punteada es lo que hiciste de verdad. '
                  'Si la línea violeta queda arriba, tu plan te habría dejado más plata; '
                  'si queda abajo (coral), menos. Debajo ves el dólar de cada mes.',
                  icon: Icons.insights_rounded,
                ),
                if (r.summary.isNotEmpty) ...[
                  _SummaryCard(r),
                  const SizedBox(height: 20),
                ],
                const _Title('Qué habría pasado', 'Frente a lo que hiciste'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    LegendDot(RamasColors.violet, shortName(rule)),
                    LegendDot(
                      RamasColors.ochre,
                      '${r.baselineLabel} (línea 0)',
                    ),
                    for (final (o, _, c) in others) LegendDot(c, shortName(o)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  context.usesMouse
                      ? 'Pasá el mouse por la gráfica para ver cada mes.'
                      : 'Tocá la gráfica para ver cada mes.',
                  style: sans(13, color: RamasColors.inkSoft),
                ),
                const SizedBox(height: 12),
                FadeSlideIn(
                  i: 1,
                  child: Semantics(
                    label:
                        'Gráfica de líneas: con tu plan terminarías en ${money(r.conPlan.last)}; '
                        '${r.baselineLabel.toLowerCase()} terminó en ${money(r.hecho.last)}.',
                    child: PlanImpactChart(
                      r,
                      others: [
                        for (final (o, or, c) in others)
                          (shortName(o), or.diff, c),
                      ],
                    ),
                  ),
                ),
                RateStrip(r),
                const SizedBox(height: 16),
                if (others.isNotEmpty) ...[
                  _BranchTable(
                    rows: [
                      (rule, r, RamasColors.violet),
                      for (final o in others) o,
                    ],
                    onRemove: (o) => setState(() => _others.remove(o)),
                  ),
                  const SizedBox(height: 10),
                ],
                if (_others.length < 2)
                  RamasButton(
                    others.isEmpty
                        ? 'Comparar con otra rama'
                        : 'Sumar otra rama',
                    kind: RamasButtonKind.soft,
                    onPressed: _addBranch,
                  ),
                if (r.insights.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  const _Title('Para tener en cuenta', 'Por qué pasó esto'),
                  const SizedBox(height: 10),
                  _Insights(r.insights),
                ],
              ],
              secondary: [
                const SizedBox(height: 24),
                const _Title('Mes a mes', 'Qué hizo tu plan y por qué'),
                const SizedBox(height: 12),
                FadeSlideIn(
                  i: 2,
                  child: r.steps.isEmpty
                      ? Semantics(
                          label:
                              'Columnas: tu plan ganó en ${r.monthly.where((d) => d > 0).length} de ${r.months.length} meses.',
                          child: MonthlyDiffChart(r),
                        )
                      : _MonthList(r),
                ),
                const SizedBox(height: 24),
                const _Title('Si el futuro cambia', 'Próximos 3 meses'),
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
                  '${r.dataSource} · ${r.rateSource}. '
                  'El pasado no garantiza el futuro. No es una recomendación de inversión.',
                  style: sans(13.5, color: RamasColors.inkSoft, height: 1.4),
                ),
              ],
            ),
          ],
        ),
        retry: () => ref.invalidate(planResultProvider(rule)),
      ),
    );
  }
}

/// Resumen lado a lado de las ramas comparadas, en el orden en que se eligieron.
class _BranchTable extends StatelessWidget {
  const _BranchTable({required this.rows, required this.onRemove});
  final List<(PlanRule, PlanResult, Color)> rows;
  final ValueChanged<PlanRule> onRemove;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 6, 6),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: RamasColors.border),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('RAMAS LADO A LADO', style: monoLabel()),
        const SizedBox(height: 2),
        Text(
          'En el orden en que las elegiste, no por ganancia.',
          style: sans(12.5, color: RamasColors.inkSoft),
        ),
        for (final (i, (rule, res, color)) in rows.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              spacing: 10,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i == 0 ? '${shortName(rule)} · esta' : shortName(rule),
                        style: sans(14.5, w: FontWeight.w700, ls: -.02),
                      ),
                      Text(
                        '${money(res.ganancia, signed: true)} · ganó '
                        '${res.monthly.where((d) => d > 0).length} de ${res.months.length} meses · '
                        'peor mes ${money(res.monthly.reduce((a, b) => a < b ? a : b), signed: true)}',
                        style: sans(12.5, color: RamasColors.inkSoft),
                      ),
                    ],
                  ),
                ),
                if (i > 0)
                  IconButton(
                    tooltip: 'Quitar de la comparación',
                    onPressed: () => onRemove(rule),
                    icon: const Icon(Icons.close_rounded, size: 18),
                    color: RamasColors.inkSoft,
                  )
                else
                  const SizedBox(width: 40),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Hoja para elegir una rama a comparar: tu plan activo, tus planes pasados o una idea.
Future<PlanRule?> showBranchPicker(
  BuildContext context,
  WidgetRef ref, {
  List<PlanRule> exclude = const [],
}) {
  final active = ref.read(planProvider).value;
  final past = ref.read(pastPlansProvider).value ?? const [];
  final options = <(String group, String name, PlanRule rule)>[
    if (active != null)
      ('Tu plan', 'Activo desde ${active.since}', active.rule),
    for (final v in past)
      ('Tus ramas pasadas', '${v.since} – ${v.until}', v.rule),
    for (final t in planTemplates) ('Ideas para empezar', t.name, t.rule),
  ].where((o) => !exclude.contains(o.$3)).toList();
  return showModalBottomSheet<PlanRule>(
    context: context,
    backgroundColor: RamasColors.cream,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(RamasRadius.m)),
    ),
    builder: (c) => SheetBody(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('COMPARAR', style: monoLabel()),
            const SizedBox(height: 6),
            Text(
              '¿Contra qué rama?',
              style: h3(color: RamasColors.ink, size: 24),
            ),
            for (final (i, (group, name, r)) in options.indexed) ...[
              if (i == 0 || options[i - 1].$1 != group)
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 6),
                  child: Text(group.toUpperCase(), style: monoLabel()),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: RamasColors.card,
                  borderRadius: BorderRadius.circular(RamasRadius.s),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(RamasRadius.s),
                    onTap: () => Navigator.pop(c, r),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: sans(15, w: FontWeight.w700, ls: -.02),
                          ),
                          Text(
                            r.title,
                            style: sans(13, color: RamasColors.inkSoft),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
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

/// "Qué habría pasado", en una frase y tres datos.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard(this.r);
  final PlanResult r;

  @override
  Widget build(BuildContext context) {
    final rates = r.rates;
    final trend = rates.length > 1 ? (rates.last / rates.first - 1) * 100 : 0;
    final won = r.ganancia >= 0;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: won ? RamasColors.violetSoft : RamasColors.coralSoft,
        borderRadius: BorderRadius.circular(RamasRadius.s),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            spacing: 8,
            children: [
              Icon(
                won ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                color: won ? RamasColors.violet : RamasColors.coralDeep,
                size: 20,
              ),
              Text(
                'EN RESUMEN',
                style: monoLabel(
                  color: won ? RamasColors.violet : RamasColors.coralDeep,
                ),
              ),
            ],
          ),
          RichNote(r.summary, style: sans(15, height: 1.5)),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (r.usdMoved > 0)
                _Chip(Icons.swap_horiz_rounded, '${money(r.usdMoved)} movidos'),
              _Chip(
                Icons.event_available_rounded,
                'Actuó ${r.activeMonths} de ${r.months.length} meses',
              ),
              if (rates.length > 1)
                _Chip(
                  trend >= 0
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  'Dólar ${trend >= 0 ? '+' : '−'}${trend.abs().round()} % en 6 meses',
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.icon, this.text);
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Icon(icon, size: 15, color: RamasColors.inkSoft),
        Text(text, style: sans(12.5, w: FontWeight.w600)),
      ],
    ),
  );
}

/// Mes a mes: cotización, qué hizo el plan, cuánto sumó o restó y por qué.
class _MonthList extends StatelessWidget {
  const _MonthList(this.r);
  final PlanResult r;

  @override
  Widget build(BuildContext context) =>
      Column(spacing: 8, children: [for (final s in r.steps) _MonthRow(s)]);
}

class _MonthRow extends StatelessWidget {
  const _MonthRow(this.s);
  final PlanStep s;

  @override
  Widget build(BuildContext context) {
    final up = s.rateChangePct > .5, down = s.rateChangePct < -.5;
    final deltaColor = s.delta > 0
        ? RamasColors.violet
        : s.delta < 0
        ? RamasColors.coralDeep
        : RamasColors.inkSoft;
    final note = _why(s);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: RamasColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          SizedBox(
            width: 52,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.month.toUpperCase(),
                  style: monoLabel(color: RamasColors.ink),
                ),
                const SizedBox(height: 2),
                Text(dots(s.rateClose), style: sans(13, w: FontWeight.w700)),
                if (up || down)
                  Text(
                    '${up ? '↑' : '↓'} ${s.rateChangePct.abs().round()} %',
                    style: sans(
                      11.5,
                      w: FontWeight.w700,
                      color: up ? RamasColors.green : RamasColors.coralDeep,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  s.action ?? 'Sin movimientos',
                  style: sans(
                    14,
                    w: FontWeight.w700,
                    ls: -.02,
                    color: s.action == null
                        ? RamasColors.inkSoft
                        : RamasColors.ink,
                  ),
                ),
                if (note.isNotEmpty)
                  Text(
                    note,
                    style: sans(12.5, color: RamasColors.inkSoft, height: 1.4),
                  ),
              ],
            ),
          ),
          Text(
            s.delta == 0 ? '—' : money(s.delta, signed: true),
            style: sans(14, w: FontWeight.w800, color: deltaColor),
          ),
        ],
      ),
    );
  }
}

/// El porqué de un mes, sin repetir lo que hizo el plan (eso va en el título).
/// Lo que mueve el resultado cada mes es el dólar: todos los dólares que fuiste
/// guardando valen más cuando sube y menos cuando baja.
String _why(PlanStep s) {
  final pct = s.rateChangePct;
  final dollar = pct.abs() < .5
      ? 'El dólar casi no se movió'
      : 'El dólar ${pct > 0 ? 'subió' : 'bajó'} ${pct.abs().round()} %';
  if (s.action == null) {
    // Sin movimientos: la nota del simulador explica por qué no actuó.
    final i = s.note.indexOf(': ');
    return i >= 0 ? s.note.substring(i + 2) : s.note;
  }
  if (s.action!.startsWith('Tu plata parada')) {
    return 'Lo que no usabas rindió en belo: sumaste ${money(s.delta)} frente a dejarlo quieto.';
  }
  if (s.action!.startsWith('Meta cumplida')) {
    return '$dollar. Lo que ya habías apartado ${pct >= 0 ? 'valió más' : 'valió menos'}.';
  }
  final sold = s.action!.contains('a pesos');
  if (s.delta.abs() < 1) return '$dollar: ese mes quedaste igual.';
  if (s.delta > 0) {
    return sold
        ? '$dollar después de pasar a pesos: esta vez te convino (${money(s.delta, signed: true)}).'
        : '$dollar y todo lo que fuiste guardando en dólares valió más (${money(s.delta, signed: true)}).';
  }
  return sold
      ? '$dollar: los dólares que pasaste a pesos valían más (${money(s.delta, signed: true)}).'
      : '$dollar y lo que tenías en dólares valió menos en pesos (${money(s.delta, signed: true)}). '
            'Es normal: se compensa cuando vuelve a subir.';
}

class _Insights extends StatelessWidget {
  const _Insights(this.items);
  final List<String> items;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 10,
    children: [
      for (final i in items)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(
                Icons.lightbulb_outline_rounded,
                size: 18,
                color: RamasColors.violet,
              ),
            ),
            Expanded(child: Text(i, style: sans(14, height: 1.45))),
          ],
        ),
    ],
  );
}
