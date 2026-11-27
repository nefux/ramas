import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/repository.dart';
import '../../state/providers.dart';
import '../components/activation_sheet.dart';
import '../components/brand.dart';
import '../components/charts.dart';
import '../components/motion.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';

class PlanesScreen extends ConsumerWidget {
  const PlanesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(planResultProvider(demoPlanText)).value;
    return RamasScaffold(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Pill(
                  'Tu plan · activo',
                  bg: RamasColors.lime,
                  fg: RamasColors.ink,
                ),
              ),
              Pill('Desde 1 oct'),
            ],
          ),
          Text(demoPlanText, style: h3(size: 26)),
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
      body: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Text('LO QUE TU AGENTE RESPETA', style: monoLabel()),
          const SizedBox(height: 8),
          for (final (i, (k, v)) in planRules.indexed)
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
          FadeSlideIn(
            i: 3,
            child: Column(
              children: [
                RamasButton(
                  'Ver cómo le fue',
                  onPressed: () => context.push('/plan/resultado'),
                ),
                const SizedBox(height: 8),
                RamasButton(
                  'Probar otro plan',
                  kind: RamasButtonKind.soft,
                  onPressed: () => context.push('/plan/nuevo'),
                ),
                const SizedBox(height: 8),
                RamasButton(
                  'Pausar mi plan',
                  kind: RamasButtonKind.soft,
                  onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Plan pausado (demo).')),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
