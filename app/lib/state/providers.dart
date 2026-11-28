import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/repository.dart';

/// Invalidarlo reinicia la demo (cuenta de ejemplo nueva).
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
final planProvider = FutureProvider<ActivePlan?>(
  (r) => r.watch(repositoryProvider).plan(),
);

final pastPlansProvider = FutureProvider<List<PlanVersion>>(
  (r) => r.watch(repositoryProvider).pastPlans(),
);
final profileProvider = FutureProvider<Profile>(
  (r) => r.watch(repositoryProvider).profile(),
);

final interpretProvider = FutureProvider.family<PlanRule?, String>(
  (r, text) => r.watch(repositoryProvider).interpret(text),
);
final planResultProvider = FutureProvider.family<PlanResult, PlanRule>(
  (r, rule) => r.watch(repositoryProvider).testPlan(rule),
);

/// Montos ocultos (el ojo de Inicio): útil para mostrar la app en público.
final hideAmountsProvider = NotifierProvider<HideAmounts, bool>(
  HideAmounts.new,
);

class HideAmounts extends Notifier<bool> {
  @override
  bool build() => false;
  void toggle() => state = !state;
}

/// Ejecuta una acción del repo y refresca lo que cambia. Devuelve lo que la acción devuelva.
Future<T> mutate<T>(WidgetRef ref, Future<T> Function(Repository) f) async {
  final out = await f(ref.read(repositoryProvider));
  ref
    ..invalidate(accountProvider)
    ..invalidate(proposalsProvider)
    ..invalidate(historyProvider)
    ..invalidate(planProvider)
    ..invalidate(pastPlansProvider);
  return out;
}
