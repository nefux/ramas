import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';
import 'plan_nuevo_screen.dart' show planExamples;

/// `/plan/entendido`: lo que interpretó el agente, editable antes de probarlo.
class PlanEntendidoScreen extends ConsumerStatefulWidget {
  const PlanEntendidoScreen(this.text, {super.key});
  final String text;
  @override
  ConsumerState<PlanEntendidoScreen> createState() => _State();
}

class _State extends ConsumerState<PlanEntendidoScreen> {
  PlanRule? _edited;

  @override
  Widget build(BuildContext context) {
    final parsed = ref.watch(interpretProvider(widget.text));
    final rule = _edited ?? parsed.value;
    return RamasScaffold(
      back: true,
      aside: const PlanStepsAside(1), // escritorio: en qué paso estás
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          const Pill('Paso 2 de 3 · Así lo entendimos'),
          Text(
            parsed.isLoading && !parsed.hasValue
                ? 'Leyendo tu plan…'
                : parsed.hasValue && rule == null
                ? 'No entendí tu plan'
                : 'Así lo entendimos',
            style: h3(),
          ),
          Text(
            '"${widget.text}"',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: sans(13.5, color: RamasColors.onViolet, height: 1.4),
          ),
        ],
      ),
      bottom: rule == null
          ? null
          : Row(
              spacing: 8,
              children: [
                Expanded(
                  child: RamasButton(
                    'Editar',
                    kind: RamasButtonKind.soft,
                    onPressed: () => context.pop(),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: RamasButton(
                    'Probar este plan',
                    onPressed: () =>
                        context.push('/plan/resultado', extra: rule),
                  ),
                ),
              ],
            ),
      body: parsed.ui(
        (_) => rule == null
            ? const _NotUnderstood()
            : RuleEditor(rule, onChanged: (r) => setState(() => _edited = r)),
        retry: () => ref.invalidate(interpretProvider(widget.text)),
      ),
    );
  }
}

/// Campos editables del plan (§4.3): cuánto, límite y colchón, con avisos en simple.
class RuleEditor extends StatelessWidget {
  const RuleEditor(this.rule, {super.key, required this.onChanged});
  final PlanRule rule;
  final ValueChanged<PlanRule> onChanged;

  @override
  Widget build(BuildContext context) {
    final (label, min, max, step, fmt) = switch (rule.kind) {
      RuleKind.savePct => ('Cuánto guardar', 5.0, 80.0, 5.0, (num v) => '$v %'),
      RuleKind.saveFixed => ('Cuánto guardar', 10.0, 500.0, 10.0, money),
      RuleKind.yieldIdle => (
        'Días sin usarla',
        1.0,
        30.0,
        1.0,
        (num v) => '$v días',
      ),
      RuleKind.convertOnRate ||
      RuleKind.buyOnRate => ('Si el dólar baja de', 1000.0, 1500.0, 10.0, dots),
      RuleKind.buyMonthly => (
        'Cuánto comprar por mes',
        10.0,
        500.0,
        10.0,
        money,
      ),
      RuleKind.saveGoal => (
        'Cuánto guardar de cada cobro',
        5.0,
        80.0,
        5.0,
        (num v) => '$v %',
      ),
    };
    final warning = rule.warning;
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: RamasColors.violetSoft,
            borderRadius: BorderRadius.circular(RamasRadius.s),
          ),
          child: Row(
            spacing: 10,
            children: [
              const Icon(Icons.auto_awesome_rounded, color: RamasColors.violet),
              Expanded(
                child: Text(
                  rule.title,
                  style: sans(16, w: FontWeight.w700, ls: -.02, height: 1.3),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _Info('Cuándo', rule.when),
        _Info('A dónde', rule.where),
        const SizedBox(height: 6),
        _SliderField(
          label: label,
          value: rule.value.toDouble(),
          min: min,
          max: max,
          step: step,
          shown: fmt(rule.value),
          onChanged: (v) => onChanged(rule.copyWith(value: v.round())),
        ),
        if (rule.kind == RuleKind.saveGoal)
          _SliderField(
            label: 'Meta',
            value: rule.goal.toDouble(),
            min: 500,
            max: 10000,
            step: 250,
            shown: money(rule.goal),
            onChanged: (v) => onChanged(rule.copyWith(goal: v.round())),
          ),
        _SliderField(
          label: 'Límite por movimiento',
          value: rule.limit.toDouble(),
          min: 100,
          max: 1000,
          step: 50,
          shown: money(rule.limit),
          onChanged: (v) => onChanged(rule.copyWith(limit: v.round())),
        ),
        _SliderField(
          label: 'Nunca tocar (en pesos)',
          value: rule.cushion.toDouble(),
          min: 0,
          max: 1000000,
          step: 50000,
          shown: ars(rule.cushion),
          onChanged: (v) => onChanged(rule.copyWith(cushion: v.round())),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: warning == null
              ? const SizedBox(width: double.infinity)
              : Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: RamasColors.amberSoft,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: RamasColors.amber),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        size: 18,
                        color: Color(0xFF8A5A00),
                      ),
                      Expanded(
                        child: Text(warning, style: sans(13.5, height: 1.4)),
                      ),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: 12),
        Text(
          'Vos aprobás cada movimiento. Podés cambiar esto cuando quieras.',
          style: sans(12.5, color: RamasColors.inkSoft),
        ),
      ],
    );
  }
}

class _Info extends StatelessWidget {
  const _Info(this.k, this.v);
  final String k, v;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      spacing: 12,
      children: [
        Text(k, style: sans(14.5, color: RamasColors.inkSoft)),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.right,
            style: sans(14.5, w: FontWeight.w600, ls: -.02),
          ),
        ),
      ],
    ),
  );
}

class _SliderField extends StatelessWidget {
  const _SliderField({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.shown,
    required this.onChanged,
  });
  final String label, shown;
  final double value, min, max, step;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: sans(14.5, color: RamasColors.inkSoft)),
            Text(
              shown,
              style: sans(
                16,
                w: FontWeight.w800,
                ls: -.03,
                color: RamasColors.violet,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: ((max - min) / step).round(),
          label: shown,
          activeColor: RamasColors.violet,
          inactiveColor: RamasColors.border,
          semanticFormatterCallback: (_) => '$label: $shown',
          onChanged: onChanged,
        ),
      ],
    ),
  );
}

class _NotUnderstood extends StatelessWidget {
  const _NotUnderstood();
  @override
  Widget build(BuildContext context) => ListView(
    children: [
      const EmptyState(
        'Por ahora entiendo planes como estos. Elegí uno o escribilo parecido '
        '(un %, un monto en US\$, "rendir" o "si el dólar baja de").',
      ),
      const SizedBox(height: 8),
      for (final e in planExamples)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: RamasButton(
            e,
            kind: RamasButtonKind.soft,
            onPressed: () =>
                context.pushReplacement('/plan/entendido', extra: e),
          ),
        ),
      const SizedBox(height: 8),
      RamasButton('Editar mi texto', onPressed: () => context.pop()),
    ],
  );
}

/// `/plan/rama`: una rama nueva a partir de otra (un plan pasado, el activo o una
/// plantilla). Se edita y al probarla se compara sola con la rama de origen.
class PlanRamaScreen extends StatefulWidget {
  const PlanRamaScreen(
    this.base, {
    super.key,
    required this.from,
    this.pill = 'Rama nueva',
    this.title = 'Ajustala a tu manera',
    this.subtitle,
    this.compareOnEdit = true,
  });
  final PlanRule base;

  /// De dónde sale: "tu plan de jun–sep", "Págate primero", etc.
  final String from;
  final String pill, title;

  /// Reemplaza "Sale de: …" (p. ej., el porqué de una sugerencia).
  final String? subtitle;

  /// Si al editar se compara con la base (no tiene sentido con un valor genérico).
  final bool compareOnEdit;
  @override
  State<PlanRamaScreen> createState() => _RamaState();
}

class _RamaState extends State<PlanRamaScreen> {
  late PlanRule _rule = widget.base;

  @override
  Widget build(BuildContext context) => RamasScaffold(
    back: true,
    aside: const PlanStepsAside(1), // escritorio: en qué paso estás
    header: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Pill(widget.pill),
        Text(widget.title, style: h3()),
        Text(
          widget.subtitle ?? 'Sale de: ${widget.from}',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: sans(13.5, color: RamasColors.onViolet, height: 1.4),
        ),
      ],
    ),
    bottom: RamasButton(
      _rule == widget.base || !widget.compareOnEdit
          ? 'Probar este plan'
          : 'Probar y comparar con la original',
      onPressed: () => context.push(
        '/plan/resultado',
        extra: (
          _rule,
          _rule == widget.base || !widget.compareOnEdit
              ? <PlanRule>[]
              : [widget.base],
        ),
      ),
    ),
    body: RuleEditor(_rule, onChanged: (r) => setState(() => _rule = r)),
  );
}
