import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../ui/components/ramas_button.dart';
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
        _branch(
          '/inicio',
          'Inicio',
          actions: (c) => [
            RamasButton(
              'Probar un plan',
              onPressed: () => c.push('/plan/nuevo'),
            ),
          ],
        ),
        _branch('/planes', 'Mis planes'),
        _branch('/aprobar', 'Esperando tu OK'),
        _branch('/historial', 'Historial'),
      ],
    ),
  ],
);

StatefulShellBranch _branch(
  String path,
  String title, {
  List<Widget> Function(BuildContext)? actions,
}) => StatefulShellBranch(
  routes: [
    GoRoute(
      path: path,
      builder: (c, _) =>
          PlaceholderScreen(title, actions: actions?.call(c) ?? const []),
    ),
  ],
);
