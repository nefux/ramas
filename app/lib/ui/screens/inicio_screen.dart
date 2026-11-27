import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../components/money_text.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

class InicioScreen extends ConsumerWidget {
  const InicioScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final acc = ref.watch(accountProvider);
    final pending = ref.watch(proposalsProvider).value?.length ?? 0;
    final t = Theme.of(context).textTheme;
    return RamasScaffold(
      header: acc.when(
        data: (a) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tu plata',
              style: t.labelLarge?.copyWith(color: RamasColors.cream),
            ),
            MoneyText(
              a.total,
              style: t.displaySmall?.copyWith(
                color: RamasColors.lime,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        loading: () => const SizedBox(height: 60),
        error: (_, _) => const SizedBox(height: 60),
      ),
      body: acc.ui(
        (a) => ListView(
          children: [
            _Row('Pesos', a.pesos),
            _Row('Dólares', a.dolares),
            _Row('Rendimiento', a.rendimiento, color: RamasColors.green),
            const SizedBox(height: 24),
            RamasButton(
              'Probar un plan',
              onPressed: () => context.push('/plan/nuevo'),
            ),
            if (pending > 0) ...[
              const SizedBox(height: 8),
              RamasButton(
                'Ver pendientes ($pending)',
                kind: RamasButtonKind.soft,
                onPressed: () => context.go('/aprobar'),
              ),
            ],
          ],
        ),
        retry: () => ref.invalidate(accountProvider),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.color});
  final String label;
  final num value;
  final Color? color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label),
        MoneyText(
          value,
          style: TextStyle(fontWeight: FontWeight.w700, color: color),
        ),
      ],
    ),
  );
}
