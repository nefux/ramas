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

const _goals = [
  (Icons.shield_outlined, 'Fondo de emergencia'),
  (Icons.flight_takeoff_rounded, 'Un viaje'),
  (Icons.trending_up_rounded, 'Protegerme del dólar'),
  (Icons.flag_outlined, 'Algo grande'),
];

/// Una opción para el objetivo: nombre, cómo funciona en números y la regla.
typedef GoalOption = (String name, String detail, PlanRule rule);

/// Arma 2 o 3 ramas para un objetivo con cuentas fijas sobre tu perfil (no con IA).
/// Devuelve también un aviso si la meta no entra en lo que te sobra por mes.
(List<GoalOption>, String?) goalOptions(
  String goal,
  num amount,
  int months,
  Profile p,
) {
  final perMonth = amount / months;
  final buy = ((perMonth / 10).ceil() * 10).clamp(10, 1000);
  final below = p.rate > 0 ? ((p.rate * .97) / 10).round() * 10 : 1250;
  final buyMonths = (amount / buy).ceil();

  if (!p.hasIncome) {
    const pct = 20;
    return (
      [
        (
          'Págate primero hasta la meta',
          'Guardás el $pct % de cada cobro que llegue hasta juntar ${money(amount)}.',
          PlanRule(kind: RuleKind.saveGoal, value: pct, goal: amount),
        ),
        (
          'Compra periódica',
          'Comprás ${money(buy)} por mes, pase lo que pase con el dólar. Llegás en $buyMonths meses.',
          PlanRule(kind: RuleKind.buyMonthly, value: buy),
        ),
        goal == 'Protegerme del dólar'
            ? (
                'Comprar si el dólar baja',
                'Solo comprás cuando baja de ${dots(below)}. Puede tardar más: compará antes de elegir.',
                PlanRule(kind: RuleKind.buyOnRate, value: below),
              )
            : (
                'Págate primero, sin tope',
                'Guardás el $pct % de cada cobro y seguís después de la meta.',
                const PlanRule(kind: RuleKind.savePct, value: pct),
              ),
      ],
      null,
    );
  }

  final pct = ((perMonth / p.income * 100 / 5).ceil() * 5).clamp(5, 80);
  final saved = p.income * pct / 100;
  final reachIn = saved > 0 ? (amount / saved).ceil() : months;
  final options = <GoalOption>[
    (
      'Págate primero hasta la meta',
      'Guardás el $pct % de cada cobro (${money(saved.round())}) y llegás en $reachIn meses.',
      PlanRule(kind: RuleKind.saveGoal, value: pct, goal: amount),
    ),
    (
      'Compra periódica',
      'Comprás ${money(buy)} por mes, pase lo que pase con el dólar. Llegás en $buyMonths meses.',
      PlanRule(kind: RuleKind.buyMonthly, value: buy),
    ),
    goal == 'Protegerme del dólar'
        ? (
            'Comprar si el dólar baja',
            'Solo comprás cuando baja de 1.250. Puede tardar más: compará antes de elegir.',
            const PlanRule(kind: RuleKind.buyOnRate, value: 1250),
          )
        : (
            'Págate primero, sin tope',
            'Guardás el $pct % de cada cobro y seguís después de la meta.',
            PlanRule(kind: RuleKind.savePct, value: pct),
          ),
  ];
  final spare = p.income - p.spend;
  final warning = perMonth > spare
      ? 'Para llegar en $months meses necesitás unos ${money(perMonth.round())} por mes y te '
            'sobran unos ${money(spare.round())}. Probá con más meses o una meta menor.'
      : null;
  return (options, warning);
}

/// Resultado de interpretar un objetivo escrito con tus palabras.
class ParsedGoal {
  const ParsedGoal({required this.goal, this.amount, this.months});
  final String goal;
  final int? amount;
  final int? months;
}

String _stripAccents(String s) => s
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ñ', 'n');

/// Extrae intención, monto (US$, ajustado a pasos de 250) y plazo en meses
/// desde un objetivo en texto libre (p. ej. "juntar US$3.000 en 10 meses").
ParsedGoal? parseGoalText(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final s = _stripAccents(trimmed.toLowerCase());

  int? months;
  final mMatch = RegExp(r'(\d+)\s*mes(?:es)?\b').firstMatch(s);
  if (mMatch != null) {
    months = int.tryParse(mMatch.group(1)!)?.clamp(3, 24);
  } else {
    final yMatch = RegExp(r'(\d+)\s*anos?\b').firstMatch(s);
    if (yMatch != null) {
      final y = int.tryParse(yMatch.group(1)!);
      if (y != null) months = (y * 12).clamp(3, 24);
    } else if (s.contains('medio ano')) {
      months = 6;
    }
  }

  // Quita menciones de tiempo para no confundir "12 meses" con un monto.
  final noTime = s
      .replaceAll(RegExp(r'\d+\s*mes(?:es)?\b'), ' ')
      .replaceAll(RegExp(r'\d+\s*anos?\b'), ' ');

  int? amount;
  final amtMatch =
      RegExp(r'(?:us\$|\$|usd|dolares?)\s*([\d.]+)').firstMatch(noTime) ??
      RegExp(r'([\d.]+)\s*(?:usd|dolares?)\b').firstMatch(noTime) ??
      RegExp(r'\b(\d[\d.]{2,})\b').firstMatch(noTime);
  if (amtMatch != null) {
    final digits = amtMatch.group(1)!.replaceAll('.', '');
    final rawAmt = int.tryParse(digits);
    if (rawAmt != null && rawAmt >= 100) {
      amount = ((rawAmt / 250).round() * 250).clamp(500, 10000);
    }
  }

  final goal =
      (s.contains('dolar') || s.contains('proteg') || s.contains('devalua'))
      ? 'Protegerme del dólar'
      : (s.contains('emergencia') || s.contains('colchon'))
      ? 'Fondo de emergencia'
      : trimmed;

  return ParsedGoal(goal: goal, amount: amount, months: months);
}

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
  bool _hasCustomGoal = false;

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  void _onCustomChanged(String text, Profile p) {
    final parsed = parseGoalText(text);
    setState(() {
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

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    final p = profile.value;
    final (options, warning) = p == null
        ? (const <GoalOption>[], null)
        : goalOptions(_goal, _amount, _months, p);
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
              'Comparar estas opciones',
              onPressed: () => context.push(
                '/plan/resultado',
                extra: (options[0].$3, [options[1].$3, options[2].$3]),
              ),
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
              textInputAction: TextInputAction.done,
              onChanged: (v) => _onCustomChanged(v, p),
              style: sans(15),
              decoration: InputDecoration(
                hintText: 'Ej.: juntar US\$3.000 en 10 meses para un viaje',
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
            if (_hasCustomGoal)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Usamos ${money(_amount)} en $_months meses · ajustá abajo si querés.',
                  style: sans(
                    12.5,
                    w: FontWeight.w600,
                    color: RamasColors.violet,
                  ),
                ),
              ),
            const SizedBox(height: 14),
            _Slider(
              'Cuánto querés juntar',
              money(_amount),
              _amount.toDouble(),
              500,
              10000,
              38,
              (v) => setState(() => _amount = (v / 250).round() * 250),
            ),
            _Slider(
              'En cuánto tiempo',
              '$_months meses',
              _months.toDouble(),
              3,
              24,
              21,
              (v) => setState(() => _months = v.round()),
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
            const SizedBox(height: 8),
            for (final (i, (name, detail, _)) in options.indexed)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: RamasColors.border),
                  borderRadius: BorderRadius.circular(RamasRadius.s),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    CircleAvatar(
                      radius: 12,
                      backgroundColor: RamasColors.violetSoft,
                      child: Text(
                        '${i + 1}',
                        style: sans(
                          12,
                          w: FontWeight.w700,
                          color: RamasColors.violet,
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
                  ],
                ),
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
