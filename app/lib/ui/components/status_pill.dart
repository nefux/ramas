import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../core/theme/theme.dart';

enum PillStatus { waiting, done, rejected, plan }

class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key});
  final PillStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      PillStatus.waiting => ('ESPERANDO TU OK', RamasColors.amber),
      PillStatus.done => ('HECHO', RamasColors.green),
      PillStatus.rejected => ('RECHAZADO', RamasColors.coral),
      PillStatus.plan => ('PLAN', RamasColors.violet),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .15),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(label, style: monoLabel(color: color)),
    );
  }
}
