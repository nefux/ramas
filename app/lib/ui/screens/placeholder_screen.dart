import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../components/ramas_scaffold.dart';

/// Pantalla provisional hasta implementar cada ruta del §4.4 del planning.
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen(this.title, {super.key, this.actions = const []});
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => RamasScaffold(
    header: Text(
      title,
      style: Theme.of(context).textTheme.headlineLarge
          ?.copyWith(color: RamasColors.cream),
    ),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Spacer(),
        for (final a in actions)
          Padding(padding: const EdgeInsets.only(top: 12), child: a),
      ],
    ),
  );
}
