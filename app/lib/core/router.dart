import 'package:go_router/go_router.dart';

import '../data/repository.dart';
import '../ui/screens/aprobar_screen.dart';
import '../ui/screens/historial_screen.dart';
import '../ui/screens/inicio_screen.dart';
import '../ui/screens/planes_screen.dart';
import '../ui/screens/plan_nuevo_screen.dart';
import '../ui/screens/plan_resultado_screen.dart';
import '../ui/screens/shell.dart';
import '../ui/screens/welcome_screen.dart';

final router = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (_, _) => const WelcomeScreen()),
    GoRoute(path: '/plan/nuevo', builder: (_, _) => const PlanNuevoScreen()),
    GoRoute(
      path: '/plan/resultado',
      builder: (_, s) =>
          PlanResultadoScreen(s.extra as String? ?? demoPlanText),
    ),
    StatefulShellRoute.indexedStack(
      builder: (c, s, shell) => Shell(shell),
      branches: [
        _branch('/inicio', (_, _) => const InicioScreen()),
        _branch('/planes', (_, _) => const PlanesScreen()),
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
