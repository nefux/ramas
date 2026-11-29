import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/app_error.dart';
import '../../data/goal_parser.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

export '../../data/goal_parser.dart'
    show GoalOption, ParsedGoal, goalOptions, parseGoalText;

const _goals = [
  (Icons.shield_outlined, 'Fondo de emergencia'),
  (Icons.flight_takeoff_rounded, 'Un viaje'),
  (Icons.trending_up_rounded, 'Protegerme del dólar'),
  (Icons.flag_outlined, 'Algo grande'),
];

/// `/plan/objetivo`: elegís para qué juntar, cuánto y para cuándo; la app propone ramas.
class PlanObjetivoScreen extends ConsumerStatefulWidget {
  const PlanObjetivoScreen({super.key});
  @override
  ConsumerState<PlanObjetivoScreen> createState() => _State();
}

class _State extends ConsumerState<PlanObjetivoScreen> {
  final _custom = TextEditingController();
  String _goal = _goals.first.$2;
  num _amount = 2500;
  int _months = 8;
  int _selected = 0;
  bool _hasCustomGoal = false;
  bool _interpretingAi = false;
  GoalInterpretResult? _aiResult;

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  void _onCustomChanged(String text, Profile p) {
    final parsed = parseGoalText(text);
    setState(() {
      _aiResult = null;
      if (parsed == null) {
        _hasCustomGoal = false;
        if (!_goals.any((g) => g.$2 == _goal)) _goal = _goals.first.$2;
        return;
      }
      _hasCustomGoal = true;
      _goal = parsed.goal;
      if (parsed.amount != null) {
        _amount = parsed.amount!;
      } else if (parsed.goal == 'Fondo de emergencia' && p.spend > 0) {
        _amount = ((p.spend * 3 / 250).round() * 250).clamp(500, 10000);
      }
      if (parsed.months != null) _months = parsed.months!;
    });
  }

  Future<void> _interpretWithAi() async {
    final text = _custom.text.trim();
    if (text.isEmpty || _interpretingAi) return;
    FocusScope.of(context).unfocus();
    setState(() => _interpretingAi = true);
    try {
      final res = await ref.read(repositoryProvider).interpretGoal(text);
      if (!mounted) return;
      setState(() {
        _aiResult = res;
        _hasCustomGoal = true;
        _goal = res.goalLabel;
        _amount = res.amountUsd.clamp(500, 10000);
        _months = res.months.clamp(3, 24);
        _selected = 0;
      });
    } on Object catch (e) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger != null) {
        showNotice(messenger, AppError.from(e).message, error: true);
      }
    } finally {
      if (mounted) setState(() => _interpretingAi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    final p = profile.value;
    final (localOptions, localWarning) = p == null
        ? (const <GoalOption>[], null)
        : goalOptions(_goal, _amount, _months, p);

    final ai = _aiResult;
    final options = (ai != null && ai.options.isNotEmpty)
        ? [for (final o in ai.options) (o.name, o.detail, o.rule)]
        : localOptions;
    final selectedIdx = options.isEmpty
        ? 0
        : _selected.clamp(0, options.length - 1);
    final warning = ai?.warning ?? localWarning;

    return RamasScaffold(
      back: true,
      aside: const PlanStepsAside(0), // escritorio: en qué paso estás
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          const Pill('Paso 1 de 3 · Tu objetivo'),
          Text('¿Para qué querés juntar plata?', style: h3()),
          Text(
            'Hacemos las cuentas con tus cobros y te mostramos caminos. Vos elegís.',
            style: sans(13.5, color: RamasColors.onViolet, height: 1.4),
          ),
        ],
      ),
      bottom: options.isEmpty
          ? null
          : RamasButton(
              'Ajustar este camino',
              onPressed: () {
                final chosen = options[selectedIdx];
                final others = [
                  for (final (i, o) in options.indexed)
                    if (i != selectedIdx) o.$3,
                ];
                context.push(
                  '/plan/rama',
                  extra: (
                    chosen.$3,
                    chosen.$1,
                    chosen.$2,
                    others,
                    'objetivo',
                  ),
                );
              },
            ),
      body: profile.ui(
        (p) => ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (icon, g) in _goals)
                  ChoiceChip(
                    avatar: Icon(
                      icon,
                      size: 16,
                      color: !_hasCustomGoal && _goal == g
                          ? RamasColors.cream
                          : RamasColors.violet,
                    ),
                    label: Text(g),
                    selected: !_hasCustomGoal && _goal == g,
                    showCheckmark: false,
                    onSelected: (_) => setState(() {
                      _custom.clear();
                      _hasCustomGoal = false;
                      _aiResult = null;
                      _selected = 0;
                      _goal = g;
                      // Fondo de emergencia: unos 3 meses de gastos, redondeado.
                      if (g == 'Fondo de emergencia' && p.spend > 0) {
                        _amount = ((p.spend * 3 / 250).round() * 250).clamp(
                          500,
                          10000,
                        );
                      }
                    }),
                    shape: const StadiumBorder(),
                    side: BorderSide.none,
                    backgroundColor: RamasColors.card,
                    selectedColor: RamasColors.violet,
                    labelStyle: sans(
                      13,
                      w: FontWeight.w600,
                      color: !_hasCustomGoal && _goal == g
                          ? RamasColors.cream
                          : RamasColors.ink,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text('O CONTALO CON TUS PALABRAS', style: monoLabel()),
            const SizedBox(height: 6),
            TextField(
              controller: _custom,
              maxLength: 120,
              textInputAction: TextInputAction.send,
              onChanged: (v) => _onCustomChanged(v, p),
              onSubmitted: (_) => _interpretWithAi(),
              style: sans(15),
              decoration: InputDecoration(
                hintText: 'Ej.: US\$3.000 en 10 meses',
                hintStyle: sans(14.5, color: RamasColors.inkSoft),
                counterText: '',
                filled: true,
                fillColor: RamasColors.card,
                suffixIcon: _hasCustomGoal
                    ? IconButton(
                        tooltip: 'Limpiar objetivo',
                        onPressed: () {
                          _custom.clear();
                          _onCustomChanged('', p);
                        },
                        icon: const Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: RamasColors.inkSoft,
                        ),
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(RamasRadius.s),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            if (_hasCustomGoal) ...[
              const SizedBox(height: 6),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Text(
                      'Usamos ${money(_amount)} en $_months meses · ajustá abajo si querés.',
                      style: sans(
                        12.5,
                        w: FontWeight.w600,
                        color: RamasColors.violet,
                      ),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _interpretingAi ? null : _interpretWithAi,
                    style: FilledButton.styleFrom(
                      backgroundColor: RamasColors.violetSoft,
                      foregroundColor: RamasColors.violet,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: _interpretingAi
                        ? const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: RamasColors.violet,
                            ),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 15),
                    label: Text(
                      _interpretingAi ? 'Pensando…' : 'Interpretar con IA',
                      style: sans(
                        12.5,
                        w: FontWeight.w700,
                        color: RamasColors.violet,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (ai != null && (ai.summary != null || ai.ask != null)) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: RamasColors.violetSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    const Icon(
                      Icons.auto_awesome_rounded,
                      size: 18,
                      color: RamasColors.violet,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          if (ai.summary != null)
                            Text(
                              ai.summary!,
                              style: sans(
                                13.5,
                                w: FontWeight.w600,
                                height: 1.35,
                              ),
                            ),
                          if (ai.ask != null)
                            Text(
                              ai.ask!,
                              style: sans(
                                13,
                                color: RamasColors.inkSoft,
                                height: 1.35,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            _Slider(
              'Cuánto querés juntar',
              money(_amount),
              _amount.toDouble(),
              500,
              10000,
              38,
              (v) => setState(() {
                _aiResult = null;
                _amount = (v / 250).round() * 250;
              }),
            ),
            _Slider(
              'En cuánto tiempo',
              '$_months meses',
              _months.toDouble(),
              3,
              24,
              21,
              (v) => setState(() {
                _aiResult = null;
                _months = v.round();
              }),
            ),
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: RamasColors.card,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                p.hasIncome
                    ? 'Con tus movimientos: cobrás ${money(p.income)} ${p.incomeEvery} y gastás unos '
                          '${money(p.spend)} por mes.'
                    : 'Todavía no tenés cobros registrados. Armamos opciones de partida para tu meta; cuando lleguen movimientos ajustás a tu ritmo.',
                style: sans(13.5, height: 1.4),
              ),
            ),
            if (warning != null)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: RamasColors.amberSoft,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: RamasColors.amber),
                ),
                child: Text(warning, style: sans(13.5, height: 1.4)),
              ),
            const SizedBox(height: 16),
            Text('CAMINOS POSIBLES', style: monoLabel()),
            const SizedBox(height: 4),
            Text(
              'Elegí uno para ajustar sus números. Después lo comparás con los demás.',
              style: sans(13, color: RamasColors.inkSoft, height: 1.35),
            ),
            const SizedBox(height: 8),
            for (final (i, (name, detail, _)) in options.indexed)
              _OptionCard(
                index: i,
                name: name,
                detail: detail,
                selected: i == selectedIdx,
                onTap: () => setState(() => _selected = i),
              ),
            const SizedBox(height: 6),
            Text(
              'Cuentas hechas con tus movimientos. No es una recomendación: vos elegís la rama.',
              style: sans(12.5, color: RamasColors.inkSoft, height: 1.4),
            ),
          ],
        ),
        retry: () => ref.invalidate(profileProvider),
      ),
    );
  }
}

class _Slider extends StatelessWidget {
  const _Slider(
    this.label,
    this.shown,
    this.value,
    this.min,
    this.max,
    this.divisions,
    this.onChanged,
  );
  final String label, shown;
  final double value, min, max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Column(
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
        divisions: divisions,
        label: shown,
        activeColor: RamasColors.violet,
        inactiveColor: RamasColors.border,
        semanticFormatterCallback: (_) => '$label: $shown',
        onChanged: onChanged,
      ),
    ],
  );
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.index,
    required this.name,
    required this.detail,
    required this.selected,
    required this.onTap,
  });
  final int index;
  final String name, detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? RamasColors.violetSoft : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RamasRadius.s),
          side: BorderSide(
            color: selected ? RamasColors.violet : RamasColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundColor: selected
                      ? RamasColors.violet
                      : RamasColors.violetSoft,
                  child: Text(
                    '${index + 1}',
                    style: sans(
                      12,
                      w: FontWeight.w700,
                      color: selected
                          ? RamasColors.cream
                          : RamasColors.violet,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: sans(15, w: FontWeight.w700, ls: -.02),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        style: sans(
                          13.5,
                          color: RamasColors.inkSoft,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 20,
                    color: selected ? RamasColors.violet : RamasColors.border,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
