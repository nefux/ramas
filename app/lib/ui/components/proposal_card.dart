import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import 'money_text.dart';
import 'ramas_button.dart';
import 'status_pill.dart';

class ProposalCard extends StatelessWidget {
  const ProposalCard(
    this.p, {
    super.key,
    required this.onApprove,
    required this.onReject,
  });
  final Proposal p;
  final VoidCallback onApprove, onReject;

  @override
  Widget build(BuildContext context) {
    final hours = p.expiresAt.difference(DateTime.now()).inHours;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: RamasColors.card,
        borderRadius: BorderRadius.circular(RamasRadius.s),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const StatusPill(PillStatus.waiting),
          const SizedBox(height: 12),
          Text(p.title, style: Theme.of(context).textTheme.titleLarge),
          MoneyText(
            p.amount,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          Text(p.why, style: const TextStyle(color: RamasColors.inkSoft)),
          Text(
            'Vence en $hours h',
            style: const TextStyle(color: RamasColors.inkSoft),
          ),
          const SizedBox(height: 16),
          RamasButton('Aprobar', onPressed: onApprove),
          const SizedBox(height: 8),
          RamasButton(
            'Ahora no',
            kind: RamasButtonKind.soft,
            onPressed: onReject,
          ),
        ],
      ),
    );
  }
}
