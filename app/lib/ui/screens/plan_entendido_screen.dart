import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../data/simulation.dart';
import '../../data/plan_parser.dart' show planExamples;
import '../../state/providers.dart';
import '../components/agent_sheet.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

/// `/plan/entendido`: lo que interpretó el agente, editable antes de probarlo.
class PlanEntendidoScreen extends ConsumerStatefulWidget {
  const PlanEntendidoScreen(this.text, {super.key});
  final String text;
  @override
  ConsumerState<PlanEntendidoScreen> createState() => _State();
}

class _State extends ConsumerState<PlanEntendidoScreen> {
  late String _query = widget.text;
  String? _context;
  PlanRule? _edited;

  @override
  void didUpdateWidget(PlanEntendidoScreen old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _query = widget.text;
      _context = null;
      _edited = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final parsed = ref.watch(interpretRichProvider((_query, _context)));
    final result = parsed.value;
    final rule = _edited ?? result?.rule;
    final notUnderstood = parsed.hasValue && rule == null;

    return RamasScaffold(
      back: true,
      // Cuando no se entendió todavía estamos aclarando el paso 1.
      aside: notUnderstood
          ? const PlanStepsAside(0, statusNote: 'Falta ajustar tu idea')
          : const PlanStepsAside(1),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Pill(
            notUnderstood
                ? 'Paso 1 de 3 · Aclarar tu idea'
                : 'Paso 2 de 3 · Así lo entendimos',
          ),
          Text(
            parsed.isLoading && !parsed.hasValue
                ? 'Leyendo tu plan…'
                : notUnderstood
                ? 'No entendí tu plan'
                : 'Así lo entendimos',
            style: h3(),
          ),
          Text(
            '"$_query"',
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
        (res) => rule == null
            ? _NotUnderstood(
                query: _query,
                result: res,
                onRetryText: (newText) => setState(() {
                  _context = _query;
                  _query = newText;
                  _edited = null;
                }),
                onPickExample: (ex) => setState(() {
                  _context = null;
                  _query = ex;
                  _edited = null;
                }),
              )
            : RuleEditor(
                rule,
                warnings: _edited == null ? res.warnings : const [],
                onChanged: (r) => setState(() => _edited = r),
              ),
        retry: () => ref.invalidate(interpretRichProvider((_query, _context))),
      ),
    );
  }
}

/// Campos editables del plan (§4.3): cuánto, límite y colchón, con avisos en simple.
class RuleEditor extends StatelessWidget {
  const RuleEditor(
    this.rule, {
    super.key,
    required this.onChanged,
    this.warnings = const [],
  });
  final PlanRule rule;
  final ValueChanged<PlanRule> onChanged;
  final List<String> warnings;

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
        1000.0,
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
    final limitWarning = rule.warning;
    // Según la cotización real, recalculado en vivo al mover los controles
    // (el aviso de límite ya tiene su propio recuadro abajo).
    final live = [
      for (final w in rateWarnings(rule))
        if (!w.contains('tu límite')) w,
    ];
    final extraWarnings = [
      for (final w in warnings)
        if (w.trim().isNotEmpty && w != limitWarning && !live.contains(w)) w,
    ];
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
        if (extraWarnings.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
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
                  child: Text(
                    extraWarnings.join('\n'),
                    style: sans(13.5, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ],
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
        _RateContext(rule, live),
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
          child: limitWarning == null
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
                        child: Text(
                          limitWarning,
                          style: sans(13.5, height: 1.4),
                        ),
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

class _NotUnderstood extends ConsumerStatefulWidget {
  const _NotUnderstood({
    required this.query,
    required this.result,
    required this.onRetryText,
    required this.onPickExample,
  });
  final String query;
  final InterpretResult result;
  final ValueChanged<String> onRetryText;
  final ValueChanged<String> onPickExample;

  @override
  ConsumerState<_NotUnderstood> createState() => _NotUnderstoodState();
}

class _NotUnderstoodState extends ConsumerState<_NotUnderstood> {
  final _clarify = TextEditingController();

  @override
  void dispose() {
    _clarify.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _clarify.text.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();
    widget.onRetryText(text);
    _clarify.clear();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final ask = (r.ask != null && r.ask!.trim().isNotEmpty)
        ? r.ask!
        : 'Contame qué querés hacer con tus cobros, tus dólares o tu rendimiento.';
    final suggestions = r.suggestions.isNotEmpty ? r.suggestions : planExamples;

    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: RamasColors.violetSoft,
            borderRadius: BorderRadius.circular(RamasRadius.s),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                  color: RamasColors.violet,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  size: 18,
                  color: RamasColors.lime,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(
                      'ACLAREMOS TU IDEA',
                      style: monoLabel(color: RamasColors.violet),
                    ),
                    Text(
                      ask,
                      style: sans(15, w: FontWeight.w700, height: 1.35),
                    ),
                    if (r.reason != null && r.reason!.trim().isNotEmpty)
                      Text(
                        r.reason!,
                        style: sans(
                          13.5,
                          color: RamasColors.inkSoft,
                          height: 1.4,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(RamasRadius.s),
            border: Border.all(color: RamasColors.border, width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              TextField(
                controller: _clarify,
                maxLength: 240,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _submit(),
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                style: sans(15),
                decoration: InputDecoration(
                  hintText:
                      'Aclaralo acá, ej: guardar 20 % en dólares de cada cobro',
                  hintStyle: sans(14, color: RamasColors.inkSoft),
                  filled: true,
                  fillColor: RamasColors.cream,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: RamasColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: RamasColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                      color: RamasColors.violet,
                      width: 1.8,
                    ),
                  ),
                ),
              ),
              ListenableBuilder(
                listenable: _clarify,
                builder: (context, _) => Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _clarify.text.trim().isEmpty ? null : _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: RamasColors.violet,
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Reintentar'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => showAgentSheet(
                        context,
                        ref,
                        screenContext: 'Aclarar plan',
                        initialPrompt:
                            'No se entendió mi plan "${widget.query}". ¿Me ayudás a armarlo?',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: RamasColors.violet,
                        side: const BorderSide(color: RamasColors.border),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                      ),
                      icon: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 17,
                      ),
                      label: const Text('Hablar con el asistente'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text('PROBÁ CON UNA IDEA PARECIDA', style: monoLabel()),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            final twoCols = box.maxWidth >= 520;
            if (!twoCols) {
              return Column(
                spacing: 8,
                children: [
                  for (final e in suggestions)
                    _SuggestionTile(
                      text: e,
                      onTap: () => widget.onPickExample(e),
                    ),
                ],
              );
            }
            final w = (box.maxWidth - 8) / 2;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in suggestions)
                  SizedBox(
                    width: w,
                    child: _SuggestionTile(
                      text: e,
                      onTap: () => widget.onPickExample(e),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        Center(
          child: TextButton(
            onPressed: () => context.pop(),
            child: Text(
              'Volver a elegir tipo de plan',
              style: sans(13.5, w: FontWeight.w700, color: RamasColors.violet),
            ),
          ),
        ),
      ],
    );
  }
}

class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: RamasColors.border, width: 1.5),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          spacing: 10,
          children: [
            const Icon(Icons.bolt_rounded, size: 18, color: RamasColors.violet),
            Expanded(
              child: Text(
                text,
                style: sans(13.5, w: FontWeight.w600, height: 1.3),
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: RamasColors.inkSoft,
            ),
          ],
        ),
      ),
    ),
  );
}

/// `/plan/rama`: una rama nueva a partir de otra (un plan pasado, el activo,
/// un objetivo o una plantilla). Se edita y al probarla se compara si corresponde.
class PlanRamaScreen extends StatefulWidget {
  const PlanRamaScreen(
    this.base, {
    super.key,
    required this.from,
    this.pill = 'Rama nueva',
    this.title = 'Ajustala a tu manera',
    this.subtitle,
    this.compareOnEdit = true,
    this.compare = const [],
  });
  final PlanRule base;

  /// De dónde sale: "tu plan de jun–sep", "Págate primero", etc.
  final String from;
  final String pill, title;

  /// Reemplaza "Sale de: …" (p. ej., el porqué de una sugerencia).
  final String? subtitle;

  /// Si al editar se compara con la base (no tiene sentido con un valor genérico).
  final bool compareOnEdit;

  /// Otras ramas a comparar en `/plan/resultado` (p. ej., los demás caminos de un objetivo).
  final List<PlanRule> compare;
  @override
  State<PlanRamaScreen> createState() => _RamaState();
}

class _RamaState extends State<PlanRamaScreen> {
  late PlanRule _rule = widget.base;

  @override
  Widget build(BuildContext context) {
    final hasCompare = widget.compare.isNotEmpty;
    final others = hasCompare
        ? [
            for (final o in widget.compare)
              if (o != _rule) o,
          ]
        : (_rule == widget.base || !widget.compareOnEdit
              ? <PlanRule>[]
              : [widget.base]);
    final cta = hasCompare
        ? (others.isEmpty ? 'Probar este plan' : 'Probar y comparar opciones')
        : (others.isEmpty
              ? 'Probar este plan'
              : 'Probar y comparar con la original');
    return RamasScaffold(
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
        cta,
        onPressed: () => context.push('/plan/resultado', extra: (_rule, others)),
      ),
      body: RuleEditor(_rule, onChanged: (r) => setState(() => _rule = r)),
    );
  }
}

/// "Con el dólar real": rango de la cotización (para umbrales) y lo que
/// significa el plan en pesos o frente a lo que te sobra. Se recalcula en vivo.
class _RateContext extends StatelessWidget {
  const _RateContext(this.rule, this.lines);
  final PlanRule rule;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final threshold =
        rule.kind == RuleKind.buyOnRate || rule.kind == RuleKind.convertOnRate;
    if (!threshold && lines.isEmpty) return const SizedBox.shrink();
    final alert = lines.any(
      (l) =>
          l.contains('nunca') ||
          l.contains('Ojo') ||
          l.contains('más de lo que te sobra'),
    );
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topCenter,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: alert ? RamasColors.amberSoft : RamasColors.violetSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: alert ? RamasColors.amber : Colors.transparent,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Row(
              spacing: 6,
              children: [
                Icon(
                  Icons.currency_exchange_rounded,
                  size: 16,
                  color: alert ? const Color(0xFF8A5A00) : RamasColors.violet,
                ),
                Text(
                  'CON EL DÓLAR REAL',
                  style: monoLabel(
                    color: alert ? const Color(0xFF8A5A00) : RamasColors.violet,
                  ),
                ),
              ],
            ),
            if (threshold)
              Text(
                'Hoy ${ars(RatesHistory.today)} · en los últimos 6 meses estuvo entre '
                '${ars(RatesHistory.min6)} y ${ars(RatesHistory.max6)}.',
                style: sans(13.5, w: FontWeight.w600, height: 1.4),
              ),
            for (final l in lines) Text(l, style: sans(13.5, height: 1.4)),
          ],
        ),
      ),
    );
  }
}
