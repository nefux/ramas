import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';

class EmptyState extends StatelessWidget {
  const EmptyState(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: sans(14, color: RamasColors.inkSoft),
      ),
    ),
  );
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('No pude cargar esto.'),
        TextButton(onPressed: onRetry, child: const Text('Reintentar')),
      ],
    ),
  );
}

/// Resuelve un AsyncValue en cargando / error / datos.
extension AsyncUi<T> on AsyncValue<T> {
  Widget ui(Widget Function(T) data, {required VoidCallback retry}) => when(
    data: data,
    loading: () => const Skeleton(),
    error: (_, _) => ErrorState(onRetry: retry),
  );
}

/// Bloques crema que laten mientras carga (en vez de un spinner).
class Skeleton extends StatefulWidget {
  const Skeleton({super.key});
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Cargando',
    child: FadeTransition(
      opacity: Tween<double>(begin: .45, end: 1).animate(_c),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          for (final (w, h) in [
            (.5, 14.0),
            (1.0, 64.0),
            (1.0, 64.0),
            (.8, 64.0),
          ])
            FractionallySizedBox(
              widthFactor: w,
              child: Container(
                height: h,
                decoration: BoxDecoration(
                  color: RamasColors.card,
                  borderRadius: BorderRadius.circular(RamasRadius.s),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
