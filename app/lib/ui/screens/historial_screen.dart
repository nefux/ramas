import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../components/history_tile.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

class HistorialScreen extends ConsumerWidget {
  const HistorialScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => RamasScaffold(
    header: Text(
      'Historial',
      style: Theme.of(context).textTheme.headlineLarge
          ?.copyWith(color: RamasColors.cream),
    ),
    body: ref
        .watch(historyProvider)
        .ui(
          (hs) => hs.isEmpty
              ? const EmptyState('Aún no hay movimientos.')
              : ListView(children: [for (final h in hs) HistoryTile(h)]),
          retry: () => ref.invalidate(historyProvider),
        ),
  );
}
