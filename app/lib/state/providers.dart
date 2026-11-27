import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/repository.dart';

final repositoryProvider = Provider<Repository>((_) => DemoRepository());

final accountProvider = FutureProvider<Account>(
  (r) => r.watch(repositoryProvider).account(),
);
final proposalsProvider = FutureProvider<List<Proposal>>(
  (r) => r.watch(repositoryProvider).proposals(),
);
final historyProvider = FutureProvider<List<HistoryItem>>(
  (r) => r.watch(repositoryProvider).history(),
);

final planResultProvider = FutureProvider.family<PlanResult, String>(
  (r, text) => r.watch(repositoryProvider).testPlan(text),
);

/// Ejecuta una acción del repo y refresca lo que cambia.
Future<void> mutate(WidgetRef ref, Future<void> Function(Repository) f) async {
  await f(ref.read(repositoryProvider));
  ref
    ..invalidate(accountProvider)
    ..invalidate(proposalsProvider)
    ..invalidate(historyProvider);
}
