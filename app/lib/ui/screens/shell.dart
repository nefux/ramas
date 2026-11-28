import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../state/providers.dart';

/// Barra inferior: Inicio · Planes · Aprobar (con pendientes) · Historial.
/// Al cambiar de pestaña, la nueva aparece con un fundido corto y sube un poco.
class Shell extends ConsumerStatefulWidget {
  const Shell(this.shell, {super.key});
  final StatefulNavigationShell shell;
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell>
    with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );

  StatefulNavigationShell get shell => widget.shell;

  @override
  void didUpdateWidget(Shell old) {
    super.didUpdateWidget(old);
    if (old.shell.currentIndex != shell.currentIndex &&
        !MediaQuery.disableAnimationsOf(context)) {
      _fade.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pending = ref.watch(proposalsProvider).value?.length ?? 0;
    final t = CurvedAnimation(parent: _fade, curve: Curves.easeOutCubic);
    return Scaffold(
      backgroundColor: RamasColors.violet,
      body: FadeTransition(
        opacity: Tween<double>(begin: .35, end: 1).animate(t),
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, .015),
            end: Offset.zero,
          ).animate(t),
          child: shell,
        ),
      ),
      bottomNavigationBar: NavigationBar(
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
    );
  }
}
