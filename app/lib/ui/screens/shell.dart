import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout.dart';
import '../../core/router.dart';
import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../components/agent_sheet.dart';
import '../components/brand.dart';
import '../components/onboarding.dart';
import '../components/states.dart';
import '../../state/seen.dart';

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
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _firstVisit());
  }

  /// Primera vez en la app: tutorial corto (se puede saltar).
  Future<void> _firstVisit() async {
    final seen = await ref.read(seenProvider.future);
    if (!mounted || seen.contains(Seen.onboarding)) return;
    // Solo si está en Inicio: si desde /empezar ya eligió un camino, no lo tapamos.
    final path = router.routerDelegate.currentConfiguration.uri.path;
    if (path != '/inicio') return;
    await showOnboarding(context, ref);
  }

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

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Inicio'),
    (Icons.call_split_rounded, Icons.call_split_rounded, 'Planes'),
    (Icons.check_circle_outline, Icons.check_circle_rounded, 'Aprobar'),
    (Icons.history, Icons.history_rounded, 'Historial'),
  ];

  void _go(int i) =>
      shell.goBranch(i, initialLocation: i == shell.currentIndex);

  /// Ícono con el número de pendientes en "Aprobar".
  Widget _icon(int i, int pending, {bool selected = false}) {
    final (off, on, _) = _items[i];
    final icon = Icon(selected ? on : off);
    if (i != 2) return icon;
    return Badge(
      isLabelVisible: pending > 0,
      label: Text('$pending'),
      backgroundColor: RamasColors.amber,
      textColor: RamasColors.ink,
      child: icon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pending = ref.watch(proposalsProvider).value?.length ?? 0;
    final offline = ref.watch(dataSourceProvider.select((s) => s.isFallback));
    final size = context.windowSize;
    final t = CurvedAnimation(parent: _fade, curve: Curves.easeOutCubic);
    final content = Column(
      children: [
        if (offline) const OfflineBanner(),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: offline,
            child: FadeTransition(
              opacity: Tween<double>(begin: .35, end: 1).animate(t),
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, .015),
                  end: Offset.zero,
                ).animate(t),
                child: shell,
              ),
            ),
          ),
        ),
      ],
    );

    if (!size.hasRail) {
      return Scaffold(
        backgroundColor: RamasColors.violet,
        body: content,
        bottomNavigationBar: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: _go,
          destinations: [
            for (var i = 0; i < _items.length; i++)
              NavigationDestination(
                icon: _icon(i, pending),
                selectedIcon: _icon(i, pending, selected: true),
                label: _items[i].$3,
              ),
          ],
        ),
      );
    }

    // Tablet, laptop y monitor: riel a la izquierda (con nombres si hay lugar).
    final wide = size.hasWideRail;
    return Scaffold(
      backgroundColor: RamasColors.violet,
      body: Row(
        children: [
          SafeArea(
            right: false,
            child: NavigationRail(
              extended: wide,
              minExtendedWidth: 220,
              labelType: wide
                  ? NavigationRailLabelType.none
                  : NavigationRailLabelType.all,
              groupAlignment: -.85,
              selectedIndex: shell.currentIndex,
              onDestinationSelected: _go,
              leading: Padding(
                padding: const EdgeInsets.fromLTRB(0, 20, 0, 28),
                child: wide
                    ? const SizedBox(
                        width: 188,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: RamasLogo(size: 34),
                        ),
                      )
                    : const CustomPaint(
                        size: Size.square(34),
                        painter: LogoPainter(
                          RamasColors.cream,
                          RamasColors.lime,
                        ),
                      ),
              ),
              trailing: Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        if (wide)
                          TextButton.icon(
                            onPressed: () => showAgentSheet(context, ref),
                            style: TextButton.styleFrom(
                              foregroundColor: RamasColors.lime,
                            ),
                            icon: const Icon(Icons.auto_awesome_rounded),
                            label: const Text('Asistente'),
                          )
                        else
                          IconButton(
                            tooltip: 'Asistente',
                            color: RamasColors.lime,
                            onPressed: () => showAgentSheet(context, ref),
                            icon: const Icon(Icons.auto_awesome_rounded),
                          ),
                        // Sin "deslizar para actualizar" con mouse: botón a mano.
                        if (wide)
                          TextButton.icon(
                            onPressed: () => refreshAll(ref),
                            style: TextButton.styleFrom(
                              foregroundColor: RamasColors.onViolet,
                            ),
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Actualizar'),
                          )
                        else
                          IconButton(
                            tooltip: 'Actualizar',
                            color: RamasColors.onViolet,
                            onPressed: () => refreshAll(ref),
                            icon: const Icon(Icons.refresh_rounded),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              destinations: [
                for (var i = 0; i < _items.length; i++)
                  NavigationRailDestination(
                    icon: _icon(i, pending),
                    selectedIcon: _icon(i, pending, selected: true),
                    label: Text(_items[i].$3),
                    padding: const EdgeInsets.symmetric(vertical: 4),
                  ),
              ],
            ),
          ),
          Expanded(child: content),
        ],
      ),
    );
  }
}
