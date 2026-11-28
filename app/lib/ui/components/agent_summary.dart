import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';

/// Tarjeta violeta "Lo que hizo tu agente" (gráficas, diseño v4).
class AgentSummary extends StatelessWidget {
  const AgentSummary({
    super.key,
    required this.history,
    required this.pending,
    this.hidden = false,
  });
  final bool hidden;
  final List<HistoryItem> history;
  final int pending;

  @override
  Widget build(BuildContext context) {
    final done = history.where((h) => h.status == HistoryStatus.done);
    num sum(HistoryIcon i) =>
        done.where((h) => h.icon == i).fold<num>(0, (a, h) => a + h.amount);
    Widget row(String k, String v, {bool lime = false}) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: sans(15, color: RamasColors.cream)),
          Text(
            v,
            style: sans(
              15,
              w: FontWeight.w600,
              ls: -.02,
              color: lime ? RamasColors.lime : RamasColors.cream,
            ),
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: RamasColors.violet,
        borderRadius: BorderRadius.circular(RamasRadius.m),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'LO QUE HIZO TU AGENTE',
            style: monoLabel(color: RamasColors.onViolet),
          ),
          const SizedBox(height: 6),
          Text('Hasta hoy', style: h3(size: 24)),
          const SizedBox(height: 8),
          row('Movimientos aprobados', '${done.length}'),
          row(
            'Plata guardada en dólares',
            hidden ? '••••' : money(sum(HistoryIcon.guardar)),
            lime: true,
          ),
          row(
            'Ganado por rendimiento',
            hidden ? '••••' : money(sum(HistoryIcon.rend), signed: true),
            lime: true,
          ),
          row('Esperando tu OK', '$pending'),
          const SizedBox(height: 14),
          Text(
            'Datos de ejemplo. El pasado no garantiza el futuro.',
            style: sans(13.5, color: RamasColors.onViolet),
          ),
        ],
      ),
    );
  }
}
