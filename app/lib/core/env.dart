/// Valores públicos (van en el bundle). Nunca poner service_role aquí.
/// Se inyectan con --dart-define=SUPABASE_URL=... etc.
class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const apiBase = String.fromEnvironment(
    'API_BASE',
    defaultValue: '/api',
  );
  static bool get hasSupabase =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
