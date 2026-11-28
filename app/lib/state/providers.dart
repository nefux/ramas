import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/env.dart';
import '../data/api_repository.dart';
import '../data/app_error.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../ui/components/states.dart';
import 'auth.dart';

/// De dónde salen los datos: el backend o la cuenta de ejemplo en el teléfono.
enum DataMode { api, local }

class DataSource {
  const DataSource(this.mode, {this.fallbackReason});
  final DataMode mode;

  /// Por qué se usa la cuenta local cuando debería ser el backend (null = a propósito).
  final String? fallbackReason;

  bool get isApi => mode == DataMode.api;
  bool get isFallback => fallbackReason != null;
}

final dataSourceProvider = NotifierProvider<DataSourceNotifier, DataSource>(
  DataSourceNotifier.new,
);

class DataSourceNotifier extends Notifier<DataSource> {
  @override
  DataSource build() => DataSource(Env.hasApi ? DataMode.api : DataMode.local);

  /// Prueba el backend y la sesión. Si no responde, sigue con la cuenta local
  /// y lo avisa (la app nunca queda trabada en una pantalla de error).
  Future<DataSource> connect() async {
    if (!Env.hasApi) return state = const DataSource(DataMode.local);
    try {
      await ApiRepository().ping();
      state = const DataSource(DataMode.api);
    } on Object catch (e) {
      state = DataSource(
        DataMode.local,
        fallbackReason: AppError.from(e).message,
      );
    }
    return state;
  }

  /// Seguir con la cuenta de ejemplo local (p. ej. sin conexión).
  void useLocal(String reason) =>
      state = DataSource(DataMode.local, fallbackReason: reason);
}

/// Invalidarlo reinicia la demo local (cuenta de ejemplo nueva).
final repositoryProvider = Provider<Repository>(
  (ref) => switch (ref.watch(dataSourceProvider.select((s) => s.mode))) {
    DataMode.api => ApiRepository(),
    DataMode.local => DemoRepository(),
  },
);

/// Reintenta solo lo que puede arreglarse solo (red, demora, servidor), 2 veces.
Duration? retryPolicy(int count, Object error) {
  if (count >= 2 || !AppError.from(error).retryable) return null;
  return Duration(milliseconds: 600 * (count + 1));
}

final accountProvider = FutureProvider<Account>(
  (r) => r.watch(repositoryProvider).account(),
  retry: retryPolicy,
);
final proposalsProvider = FutureProvider<List<Proposal>>(
  (r) => r.watch(repositoryProvider).proposals(),
  retry: retryPolicy,
);
final historyProvider = FutureProvider<List<HistoryItem>>(
  (r) => r.watch(repositoryProvider).history(),
  retry: retryPolicy,
);
final planProvider = FutureProvider<ActivePlan?>(
  (r) => r.watch(repositoryProvider).plan(),
  retry: retryPolicy,
);

final pastPlansProvider = FutureProvider<List<PlanVersion>>(
  (r) => r.watch(repositoryProvider).pastPlans(),
  retry: retryPolicy,
);
final profileProvider = FutureProvider<Profile>(
  (r) => r.watch(repositoryProvider).profile(),
  retry: retryPolicy,
);

final interpretProvider = FutureProvider.family<PlanRule?, String>(
  (r, text) => r.watch(repositoryProvider).interpret(text),
  retry: retryPolicy,
);
final planResultProvider = FutureProvider.family<PlanResult, PlanRule>(
  (r, rule) => r.watch(repositoryProvider).testPlan(rule),
  retry: retryPolicy,
);

/// Cuenta de ejemplo (con simulador). Mientras carga asume `live` si ya hay
/// sesión real (evita que "SIMULAR" aparezca y desaparezca), o `demo` si no.
final isDemoProvider = Provider<bool>((r) {
  final acc = r.watch(accountProvider).value;
  if (acc != null) return acc.isDemo;
  return !(realAuth && r.watch(sessionProvider).value != null);
});

/// Estado de la conexión con belo. Sin backend o sin la integración:
/// [BeloStatus.unavailable] (el botón "Conectar mi belo" queda como "pronto").
final beloStatusProvider = FutureProvider<BeloStatus>((r) async {
  try {
    return await r.watch(repositoryProvider).beloStatus();
  } on Object {
    return const BeloStatus.unavailable();
  }
});

/// Verifica si un nombre de usuario está libre (null = no hay backend para
/// preguntar; el formulario sigue sin esa ayuda).
typedef UsernameChecker = Future<UsernameCheck?> Function(String username);

final usernameCheckerProvider = Provider<UsernameChecker?>(
  (r) => r.watch(dataSourceProvider).isApi ? checkUsernameAvailable : null,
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

/// Vuelve a pedir todo lo que muestra la cuenta.
void refreshAll(WidgetRef ref) => ref
  ..invalidate(accountProvider)
  ..invalidate(profileProvider)
  ..invalidate(proposalsProvider)
  ..invalidate(historyProvider)
  ..invalidate(planProvider)
  ..invalidate(pastPlansProvider)
  ..invalidate(beloStatusProvider);

/// Ejecuta una acción del repo y refresca lo que cambia (también si falla: si la
/// propuesta venció o cambió el precio, la lista nueva lo muestra). Lanza [AppError].
Future<T> mutate<T>(WidgetRef ref, Future<T> Function(Repository) f) async {
  try {
    return await f(ref.read(repositoryProvider));
  } catch (e) {
    throw AppError.from(e);
  } finally {
    refreshAll(ref);
  }
}

/// [mutate] para botones: avisa el resultado o el error en una barra abajo.
/// Devuelve true si salió bien.
Future<bool> act<T>(
  BuildContext context,
  WidgetRef ref,
  Future<T> Function(Repository) f, {
  String? Function(T out)? done,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final out = await mutate(ref, f);
    final msg = done?.call(out);
    if (msg != null && messenger != null) showNotice(messenger, msg);
    return true;
  } on AppError catch (e) {
    if (messenger != null) showNotice(messenger, e.message, error: true);
    return false;
  }
}

/// Reinicia la cuenta de ejemplo: en el servidor si hay backend, si no la local.
Future<void> resetDemo(WidgetRef ref) async {
  final repo = ref.read(repositoryProvider);
  try {
    if (repo is ApiRepository) await repo.resetDemo();
  } finally {
    ref.invalidate(repositoryProvider);
  }
}
