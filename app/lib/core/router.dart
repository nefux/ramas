import 'package:go_router/go_router.dart';

import '../data/models.dart';
import '../ui/screens/aprobar_screen.dart';
import '../ui/screens/historial_screen.dart';
import '../ui/screens/inicio_screen.dart';
import '../ui/screens/plan_entendido_screen.dart';
import '../ui/screens/plan_nuevo_screen.dart';
import '../ui/screens/plan_objetivo_screen.dart';
import '../ui/screens/plan_opciones_screen.dart';
import '../ui/screens/plan_resultado_screen.dart';
import '../ui/screens/planes_screen.dart';
import '../ui/screens/propuesta_screen.dart';
import '../ui/screens/shell.dart';
import '../ui/screens/welcome_screen.dart';

final router = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (_, _) => const WelcomeScreen()),
    GoRoute(path: '/plan/nuevo', builder: (_, _) => const PlanNuevoScreen()),
    // Sin `extra` (link directo o recarga) se usa el ejemplo de la demo.
    GoRoute(
      path: '/plan/entendido',
      builder: (_, s) =>
          PlanEntendidoScreen(s.extra as String? ?? planExamples.first),
    ),
    // extra: una regla, o (regla, ramas para comparar).
    GoRoute(
      path: '/plan/resultado',
      builder: (_, s) => switch (s.extra) {
        (final PlanRule r, final List<PlanRule> c) => PlanResultadoScreen(
          r,
          compare: c,
        ),
        final PlanRule r => PlanResultadoScreen(r),
        _ => const PlanResultadoScreen(PlanRule.demo),
      },
    ),
    // extra: (regla de origen, de dónde sale).
    GoRoute(
      path: '/plan/rama',
      builder: (_, s) => switch (s.extra) {
        (final PlanRule r, final String why, 'sugerido') => PlanRamaScreen(
          r,
          from: 'sugerido',
          pill: 'Sugerido para vos',
          title: 'Estos son los números',
          subtitle: why,
        ),
        (final PlanRule r, final String what, 'personalizado') =>
          PlanRamaScreen(
            r,
            from: 'personalizado',
            pill: 'Personalizá tu plan',
            title: 'Poné tus números',
            subtitle: what,
            compareOnEdit: false,
          ),
        (final PlanRule r, final String from) => PlanRamaScreen(r, from: from),
        _ => const PlanRamaScreen(PlanRule.demo, from: 'tu plan'),
      },
    ),
    GoRoute(
      path: '/plan/sugeridos',
      builder: (_, _) => const PlanSugeridosScreen(),
    ),
    GoRoute(
      path: '/plan/personalizar',
      builder: (_, _) => const PlanPersonalizarScreen(),
    ),
    GoRoute(
      path: '/plan/objetivo',
      builder: (_, _) => const PlanObjetivoScreen(),
    ),
    GoRoute(
      path: '/aprobar/:id',
      builder: (_, s) => PropuestaScreen(s.pathParameters['id']!),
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
