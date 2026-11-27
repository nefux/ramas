import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../components/proposal_card.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

class AprobarScreen extends ConsumerWidget {
  const AprobarScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => RamasScaffold(
    header: Text(
      'Esperando tu OK',
      style: Theme.of(context).textTheme.headlineLarge
          ?.copyWith(color: RamasColors.cream),
    ),
    body: Column(
      children: [
        Expanded(
          child: ref
              .watch(proposalsProvider)
              .ui(
                (ps) => ps.isEmpty
                    ? const EmptyState(
                        'Nada por aprobar. Te avisamos cuando llegue un cobro.',
                      )
                    : ListView(
                        children: [
                          for (final p in ps)
                            ProposalCard(
                              p,
                              onApprove: () =>
                                  mutate(ref, (r) => r.approve(p.id)),
                              onReject: () =>
                                  mutate(ref, (r) => r.reject(p.id)),
                            ),
                        ],
                      ),
                retry: () => ref.invalidate(proposalsProvider),
              ),
        ),
        // Simulador solo demo (§4.4): dispara un cobro de ejemplo.
        RamasButton(
          'Simular: entra mi cobro',
          kind: RamasButtonKind.soft,
          onPressed: () => mutate(ref, (r) => r.simulateIncome(920)),
        ),
      ],
    ),
  );
}
