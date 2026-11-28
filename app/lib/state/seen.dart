import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Qué ayudas ya vio esta persona (tutorial, tips), guardado en el dispositivo.
/// Si el almacenamiento falla (modo privado, permisos), se arranca vacío: la
/// app sigue andando y, como mucho, vuelve a mostrar una ayuda.
final seenProvider = AsyncNotifierProvider<SeenNotifier, Set<String>>(
  SeenNotifier.new,
);

/// Ids de lo que se puede marcar como visto.
abstract final class Seen {
  static const onboarding = 'onboarding_v1';
  static const tipAprobar = 'tip_aprobar';
  static const tipResultado = 'tip_resultado';
  static const tipRamas = 'tip_ramas';

  /// Primeros pasos (lista de Inicio): se marcan al hacerlos.
  static const stepPlan = 'step_plan'; // probó un plan (vio un resultado)
  static const stepActivar = 'step_activar'; // activó un plan
  static const stepAprobar = 'step_aprobar'; // aprobó una propuesta
  static const stepsHidden = 'steps_hidden'; // ocultó la lista

  static const all = [
    onboarding,
    tipAprobar,
    tipResultado,
    tipRamas,
    stepPlan,
    stepActivar,
    stepAprobar,
    stepsHidden,
  ];
}

class SeenNotifier extends AsyncNotifier<Set<String>> {
  static const _key = 'ramas_seen';

  @override
  Future<Set<String>> build() async {
    try {
      final p = await SharedPreferences.getInstance();
      return {...?p.getStringList(_key)};
    } on Object {
      return {};
    }
  }

  Future<void> mark(String id) async {
    // Esperar a que cargue lo guardado: si no, se pisaría con solo este id.
    final current = await future;
    if (current.contains(id)) return; // ya estaba
    final next = {...current, id};
    state = AsyncData(next);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_key, next.toList());
    } on Object {
      // No se pudo guardar: queda marcado solo por esta sesión.
    }
  }
}
