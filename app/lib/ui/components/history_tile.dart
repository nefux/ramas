import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import 'money_text.dart';
import 'status_pill.dart';

class HistoryTile extends StatelessWidget {
  const HistoryTile(this.h, {super.key});
  final HistoryItem h;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    shape: const Border(),
    title: Text(h.title),
    subtitle: Align(
      alignment: Alignment.centerLeft,
      child: StatusPill(
        h.status == HistoryStatus.done ? PillStatus.done : PillStatus.rejected,
      ),
    ),
    trailing: MoneyText(h.amount, signed: true),
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    children: [Text(h.why, style: const TextStyle(color: RamasColors.inkSoft))],
  );
}
