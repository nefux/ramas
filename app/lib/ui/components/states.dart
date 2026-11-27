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
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (_, _) => ErrorState(onRetry: retry),
  );
}
