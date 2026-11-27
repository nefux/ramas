import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../state/providers.dart';

/// Barra inferior: Inicio · Planes · Aprobar (con pendientes) · Historial.
class Shell extends ConsumerWidget {
  const Shell(this.shell, {super.key});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(proposalsProvider).value?.length ?? 0;
    return Scaffold(
      body: Stack(
        children: [
          shell,
          // Degradado crema: lo que sigue abajo se pierde suave, no se corta en seco.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 28,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      RamasColors.cream.withValues(alpha: 0),
                      RamasColors.cream,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: RamasColors.border)),
        ),
        child: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: (i) =>
              shell.goBranch(i, initialLocation: i == shell.currentIndex),
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.home_outlined),
              label: 'Inicio',
            ),
            const NavigationDestination(
              icon: Icon(Icons.call_split_rounded),
              label: 'Planes',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: pending > 0,
                label: Text('$pending'),
                backgroundColor: RamasColors.amber,
                textColor: RamasColors.ink,
                child: const Icon(Icons.check_circle_outline),
              ),
              label: 'Aprobar',
            ),
            const NavigationDestination(
              icon: Icon(Icons.history),
              label: 'Historial',
            ),
          ],
        ),
      ),
    );
  }
}
