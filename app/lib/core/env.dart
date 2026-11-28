import 'package:flutter/foundation.dart';

/// Valores públicos (van en el bundle). Nunca poner service_role aquí.
/// Se inyectan con --dart-define=SUPABASE_URL=... etc.
class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const apiBase = String.fromEnvironment(
    'API_BASE',
    defaultValue: '/api',
  );

  /// `--dart-define=USE_DEMO=true` fuerza la cuenta de ejemplo local.
  static const forceDemo = bool.fromEnvironment('USE_DEMO');

  static bool get hasSupabase =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// Hay backend alcanzable: con Supabase (para la sesión) y una URL usable.
  /// Fuera de web, `/api` relativo no apunta a ningún lado: hace falta una URL completa.
  static bool get hasApi =>
      !forceDemo && hasSupabase && (kIsWeb || apiBase.startsWith('http'));
}
