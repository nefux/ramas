import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../../state/seen.dart';
import '../screens/plan_opciones_screen.dart' show showPlanChooser;
import 'onboarding.dart';

/// Un paso de la guía: qué hacer, por qué, y adónde lleva tocarlo.
typedef _Step = (
  String id,
  IconData icon,
  String title,
  String sub,
  void Function(BuildContext, WidgetRef) go,
);

final List<_Step> _steps = [
  (
    Seen.onboarding,
    Icons.play_circle_outline_rounded,
    'Mirá cómo funciona',
    '4 pasos cortos: tu agente, probar antes y tu OK.',
    (c, r) => showOnboarding(c, r),
  ),
  (
    Seen.stepPlan,
    Icons.insights_rounded,
    'Probá tu primer plan',
    'Elegí cómo armarlo y mirá qué habría pasado en 6 meses.',
    (c, _) => showPlanChooser(c),
  ),
  (
    Seen.stepActivar,
    Icons.rocket_launch_outlined,
    'Activalo',
    'Si te convence, tu agente empieza a proponerte movimientos.',
    (c, _) => c.go('/planes'),
  ),
  (
    Seen.stepAprobar,
    Icons.verified_user_outlined,
    'Aprobá tu primera propuesta',
    'Cuando llegue un cobro, revisá qué se mueve y por qué.',
    (c, _) => c.go('/aprobar'),
  ),
];

/// "Primeros pasos": guía después de crear la cuenta (o al entrar por
/// primera vez). Se tilda sola a medida que hacés cada cosa y se puede ocultar.
class FirstStepsCard extends ConsumerWidget {
  const FirstStepsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seen = ref.watch(seenProvider);
    if (!seen.hasValue) return const SizedBox.shrink();
    final done = seen.requireValue;
    if (done.contains(Seen.stepsHidden)) return const SizedBox.shrink();
    final count = _steps.where((s) => done.contains(s.$1)).length;
    final next = _steps.where((s) => !done.contains(s.$1)).firstOrNull;
    final hide = ref.read(seenProvider.notifier);
    final demo = ref.watch(isDemoProvider);
    final steps = [
      for (final s in _steps)
        if (s.$1 == Seen.stepAprobar && demo)
          (
            s.$1,
            s.$2,
            s.$3,
            'Revisá qué se mueve y por qué. Con Simular llega un cobro de ejemplo.',
            s.$5,
          )
        else
          s,
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: RamasColors.border, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  next == null
                      ? 'PRIMEROS PASOS · LISTO'
                      : 'PRIMEROS PASOS · $count DE ${_steps.length}',
                  style: monoLabel(color: RamasColors.violet),
                ),
              ),
              TextButton(
                onPressed: () => hide.mark(Seen.stepsHidden),
                child: Text(
                  next == null ? 'Cerrar' : 'Ocultar',
                  style: sans(
                    13,
                    w: FontWeight.w600,
                    color: RamasColors.inkSoft,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Semantics(
              label: '$count de ${_steps.length} pasos hechos',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: count / _steps.length),
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, _) => LinearProgressIndicator(
                    value: v,
                    minHeight: 6,
                    color: RamasColors.violet,
                    backgroundColor: RamasColors.violetSoft,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          if (next == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
              child: Text(
                '¡Listo! Ya sabés usar Ramas. Tu agente te va a pedir OK cuando haga falta.',
                style: sans(14, height: 1.45),
              ),
            )
          else
            for (final s in steps)
              _StepRow(s, done: done.contains(s.$1), next: s.$1 == next.$1),
        ],
      ),
    );
  }
}

class _StepRow extends ConsumerWidget {
  const _StepRow(this.step, {required this.done, required this.next});
  final _Step step;
  final bool done, next;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (_, icon, title, sub, go) = step;
    return Semantics(
      checked: done,
      button: !done,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: done ? null : () => go(context, ref),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            spacing: 12,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: done
                      ? RamasColors.greenSoft
                      : next
                      ? RamasColors.violet
                      : RamasColors.card,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  done ? Icons.check_rounded : icon,
                  size: 19,
                  color: done
                      ? RamasColors.green
                      : next
                      ? RamasColors.lime
                      : RamasColors.inkSoft,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style:
                          sans(
                            15,
                            w: FontWeight.w700,
                            ls: -.02,
                            color: done ? RamasColors.inkSoft : RamasColors.ink,
                          ).copyWith(
                            decoration: done
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                    ),
                    if (!done)
                      Text(
                        sub,
                        style: sans(
                          12.5,
                          color: RamasColors.inkSoft,
                          height: 1.35,
                        ),
                      ),
                  ],
                ),
              ),
              if (!done)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    color: next ? RamasColors.violet : RamasColors.inkSoft,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
