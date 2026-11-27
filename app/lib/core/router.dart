import 'package:go_router/go_router.dart';

import '../ui/components/ramas_button.dart';
import '../ui/screens/aprobar_screen.dart';
import '../ui/screens/historial_screen.dart';
import '../ui/screens/inicio_screen.dart';
import '../ui/screens/placeholder_screen.dart';
import '../ui/screens/shell.dart';

final router = GoRouter(
  routes: [
    GoRoute(
      path: '/',
      builder: (c, _) => PlaceholderScreen(
        'Prueba tu plan antes de usar tu plata',
        actions: [
          RamasButton(
            'Probar con cuenta de ejemplo',
            onPressed: () => c.go('/inicio'),
          ),
        ],
      ),
    ),
    GoRoute(
      path: '/plan/nuevo',
      builder: (c, _) => PlaceholderScreen(
        'Escribe tu plan',
        actions: [
          RamasButton(
            'Volver',
            kind: RamasButtonKind.soft,
            onPressed: () => c.go('/inicio'),
          ),
        ],
      ),
    ),
    StatefulShellRoute.indexedStack(
      builder: (c, s, shell) => Shell(shell),
      branches: [
        _branch('/inicio', (_, _) => const InicioScreen()),
        _branch('/planes', (_, _) => const PlaceholderScreen('Mis planes')),
        _branch('/aprobar', (_, _) => const AprobarScreen()),
        _branch('/historial', (_, _) => const HistorialScreen()),
      ],
    ),
  ],
);

StatefulShellBranch _branch(String path, GoRouterWidgetBuilder builder) =>
    StatefulShellBranch(
      routes: [GoRoute(path: path, builder: builder)],
    );
