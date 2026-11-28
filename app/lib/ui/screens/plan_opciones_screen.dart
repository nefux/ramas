import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../data/suggestions.dart';
import '../../state/providers.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/motion_extra.dart';
import '../components/option_row.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

/// Las 3 formas de armar un plan, según lo que la persona quiere (no según
/// cómo está hecha la app). La principal cumple la promesa de la bienvenida:
/// contarle al agente con tus palabras.
class PlanChoices extends StatelessWidget {
  const PlanChoices({super.key, this.navigate});

  /// Cómo ir a la opción elegida (la hoja la cierra antes de navegar).
  final void Function(String path)? navigate;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 8,
    children: [
      _Choice(
        icon: Icons.edit_note_rounded,
        title: 'Ya sé lo que quiero',
        text: 'Contalo con tus palabras o elegí un tipo de plan.',
        violet: true,
        onTap: () => (navigate ?? context.push)('/plan/nuevo'),
      ),
      _Choice(
        icon: Icons.flag_outlined,
        title: 'Quiero juntar para algo',
        text: 'Un viaje, un fondo de emergencia… Te mostramos caminos.',
        onTap: () => (navigate ?? context.push)('/plan/objetivo'),
      ),
      _Choice(
        icon: Icons.auto_awesome_rounded,
        title: 'No sé por dónde empezar',
        text: 'Te sugerimos planes con tus cobros y gastos.',
        onTap: () => (navigate ?? context.push)('/plan/sugeridos'),
      ),
    ],
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
    this.violet = false,
  });
  final IconData icon;
  final String title, text;
  final VoidCallback onTap;
  final bool violet;

  @override
  Widget build(BuildContext context) {
    final fg = violet ? RamasColors.cream : RamasColors.ink;
    return PressScale(
      child: Material(
        color: violet ? RamasColors.violet : RamasColors.card,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              spacing: 14,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: violet ? RamasColors.lime : RamasColors.violet,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    color: violet ? RamasColors.ink : RamasColors.cream,
                    size: 22,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: sans(
                          17,
                          w: FontWeight.w800,
                          ls: -.03,
                          color: fg,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        text,
                        style: sans(
                          13.5,
                          color: violet
                              ? RamasColors.onViolet
                              : RamasColors.inkSoft,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hoja con las 3 opciones (desde Planes, cuando ya hay un plan activo).
Future<void> showPlanChooser(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: RamasColors.cream,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(RamasRadius.m),
        ),
      ),
      builder: (c) => SheetBody(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('NUEVO PLAN', style: monoLabel()),
              const SizedBox(height: 6),
              Text(
                '¿Cómo lo querés armar?',
                style: h3(color: RamasColors.ink, size: 24),
              ),
              const SizedBox(height: 14),
              PlanChoices(
                navigate: (path) {
                  Navigator.pop(c);
                  context.push(path);
                },
              ),
            ],
          ),
        ),
      ),
    );

/// `/plan/sugeridos`: plantillas con los números calculados para vos.
class PlanSugeridosScreen extends ConsumerWidget {
  const PlanSugeridosScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    return RamasScaffold(
      back: true,
      aside: const PlanStepsAside(0), // escritorio: en qué paso estás
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          const Pill('Paso 1 de 3 · Sugeridos'),
          Text('Te sugerimos los números', style: h3()),
          if (profile.isLoading && !profile.hasValue)
            const SkeletonBox(width: 240, height: 14, onViolet: true)
          else
            Text(
              !profile.hasValue
                  ? 'No pudimos ver tus movimientos.'
                  : profile.requireValue.hasIncome
                  ? 'Con tus cobros (${money(profile.requireValue.income)} por mes) y tus gastos '
                        '(unos ${money(profile.requireValue.spend)}). Vos elegís y podés ajustar.'
                  : 'Todavía no tenés cobros registrados. Te damos ideas iniciales; vos elegís y podés ajustar.',
              style: sans(13.5, color: RamasColors.onViolet, height: 1.4),
            ),
        ],
      ),
      body: profile.ui(
        loading: const Skeleton(rows: Skeleton.history),
        (p) => ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            OptionRow(
              Icons.flag_outlined,
              '¿Tenés un objetivo?',
              'Decinos para qué juntar y te mostramos caminos',
              onTap: () => context.push('/plan/objetivo'),
            ),
            const SizedBox(height: 8),
            for (final s in suggestedPlans(p)) _SuggestionCard(s),
            const SizedBox(height: 4),
            Text(
              'Cuentas con tus movimientos. No son recomendaciones de inversión: '
              'se prueban con tus últimos 6 meses antes de activar.',
              style: sans(12.5, color: RamasColors.inkSoft, height: 1.4),
            ),
          ],
        ),
        retry: () => ref.invalidate(profileProvider),
      ),
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard(this.s);
  final Suggestion s;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: PressScale(
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RamasRadius.s),
          side: const BorderSide(color: RamasColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () =>
              context.push('/plan/rama', extra: (s.rule, s.why, 'sugerido')),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.template.name.toUpperCase(), style: monoLabel()),
                      const SizedBox(height: 4),
                      Text(
                        s.rule.title,
                        style: sans(
                          15.5,
                          w: FontWeight.w700,
                          ls: -.02,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.why,
                        style: sans(
                          13,
                          color: RamasColors.inkSoft,
                          height: 1.4,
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
  );
}

/// Tipos de plan para personalizar, con un valor inicial que la persona cambia.
/// Los 7 tipos de plan, con números de partida que después se ajustan.
const planKinds = [
  (
    Icons.percent_rounded,
    'Guardar un % de cada cobro',
    PlanRule(kind: RuleKind.savePct, value: 20),
  ),
  (
    Icons.savings_outlined,
    'Guardar un monto fijo de cada cobro',
    PlanRule(kind: RuleKind.saveFixed, value: 100),
  ),
  (
    Icons.event_repeat_rounded,
    'Comprar dólares todos los meses',
    PlanRule(kind: RuleKind.buyMonthly, value: 100),
  ),
  (
    Icons.trending_down_rounded,
    'Comprar dólares si baja',
    PlanRule(kind: RuleKind.buyOnRate, value: 1250),
  ),
  (
    Icons.flag_outlined,
    'Juntar para una meta',
    PlanRule(kind: RuleKind.saveGoal, value: 20, goal: 2000),
  ),
  (
    Icons.trending_up_rounded,
    'Poner a rendir lo que no uso',
    PlanRule(kind: RuleKind.yieldIdle, value: 7),
  ),
  (
    Icons.currency_exchange_rounded,
    'Pasar a pesos si el dólar baja',
    PlanRule(kind: RuleKind.convertOnRate, value: 1250),
  ),
];
