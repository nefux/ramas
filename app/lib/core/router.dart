import 'package:go_router/go_router.dart';

import '../data/models.dart';
import '../ui/screens/aprobar_screen.dart';
import '../ui/screens/auth_screen.dart';
import '../ui/screens/belo_screen.dart';
import '../ui/screens/empezar_screen.dart';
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
    GoRoute(
      path: '/registro',
      builder: (_, _) => const AuthScreen(register: true),
    ),
    GoRoute(
      path: '/login',
      builder: (_, _) => const AuthScreen(register: false),
    ),
    GoRoute(path: '/empezar', builder: (_, _) => const EmpezarScreen()),
    GoRoute(
      path: '/belo',
      builder: (_, s) => BeloScreen(
        from: s.uri.queryParameters['desde'],
        estado: s.uri.queryParameters['estado'],
        motivo: s.uri.queryParameters['motivo'],
      ),
    ),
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
          pill: 'Paso 2 de 3 · Sugerido para vos',
          title: 'Estos son los números',
          subtitle: why,
        ),
        (final PlanRule r, final String what, 'personalizado') =>
          PlanRamaScreen(
            r,
            from: 'personalizado',
            pill: 'Paso 2 de 3 · Tus números',
            title: 'Poné tus números',
            subtitle: what,
            compareOnEdit: false,
          ),
        (
          final PlanRule r,
          final String name,
          final String detail,
          final List<PlanRule> others,
          'objetivo',
        ) => PlanRamaScreen(
          r,
          from: name,
          pill: 'Paso 2 de 3 · Tu objetivo',
          title: 'Ajustá los números',
          subtitle: '$name · $detail',
          compareOnEdit: false,
          compare: others,
        ),
        (final PlanRule r, final String from) => PlanRamaScreen(r, from: from),
        _ => const PlanRamaScreen(PlanRule.demo, from: 'tu plan'),
      },
    ),
    GoRoute(
      path: '/plan/sugeridos',
      builder: (_, _) => const PlanSugeridosScreen(),
    ),
    // Personalizar ahora vive dentro de "Ya sé lo que quiero" (/plan/nuevo).
    GoRoute(path: '/plan/personalizar', redirect: (_, _) => '/plan/nuevo'),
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
