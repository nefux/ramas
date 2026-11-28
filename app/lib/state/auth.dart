import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_error.dart';

/// MAQUETA de cuentas: login y registro funcionan de punta a punta en la app
/// (validación, carga, errores, sesión, cerrar sesión), pero la cuenta queda
/// guardada solo en este dispositivo. No llama a Supabase ni al backend.
/// Nunca se guarda la contraseña.
class AppUser {
  const AppUser({required this.username, required this.email});
  final String username, email;

  String get handle => '@$username';
  String get initial => username.isEmpty ? '?' : username[0].toUpperCase();

  Map<String, String> toJson() => {'username': username, 'email': email};
  static AppUser? fromJson(Object? j) => j is Map
      ? AppUser(username: '${j['username']}', email: '${j['email']}')
      : null;
}

/// Sesión actual (null = sin cuenta, usando la de ejemplo).
final sessionProvider = AsyncNotifierProvider<SessionNotifier, AppUser?>(
  SessionNotifier.new,
);

class SessionNotifier extends AsyncNotifier<AppUser?> {
  static const _sessionKey = 'ramas_session';
  static const _accountsKey = 'ramas_accounts'; // email → usuario

  /// Lo que tarda el "servidor" de la maqueta: se ven los estados de carga.
  static Duration delay = const Duration(milliseconds: 900);

  @override
  Future<AppUser?> build() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_sessionKey);
      return raw == null ? null : AppUser.fromJson(jsonDecode(raw));
    } on Object {
      return null;
    }
  }

  Future<Map<String, String>> _accounts(SharedPreferences p) async {
    try {
      final raw = p.getString(_accountsKey);
      if (raw == null) return {};
      return (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v'));
    } on Object {
      return {};
    }
  }

  Future<void> _save(AppUser u, {bool register = false}) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_sessionKey, jsonEncode(u.toJson()));
      if (register) {
        final accounts = await _accounts(p)
          ..[u.email] = u.username;
        await p.setString(_accountsKey, jsonEncode(accounts));
      }
    } on Object {
      // Sin almacenamiento: la sesión dura mientras la app esté abierta.
    }
    state = AsyncData(u);
  }

  Future<void> signUp({
    required String username,
    required String email,
    required String password,
  }) async {
    await Future<void>.delayed(delay);
    final e = email.trim().toLowerCase();
    final p = await SharedPreferences.getInstance();
    if ((await _accounts(p)).containsKey(e)) {
      throw const AppError(
        'Ya hay una cuenta con ese email. Probá iniciar sesión.',
        kind: AppErrorKind.conflict,
      );
    }
    await _save(
      AppUser(username: username.trim().toLowerCase(), email: e),
      register: true,
    );
  }

  Future<void> signIn({required String email, required String password}) async {
    await Future<void>.delayed(delay);
    final e = email.trim().toLowerCase();
    final p = await SharedPreferences.getInstance();
    // Maqueta: cualquier email y contraseña válidos entran. Si se registró en
    // este dispositivo, se usa su nombre de usuario.
    final username = (await _accounts(p))[e] ?? e.split('@').first;
    await _save(AppUser(username: username, email: e));
  }

  Future<void> resetPassword(String email) =>
      Future<void>.delayed(delay); // la maqueta no manda emails

  Future<void> signOut() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_sessionKey);
    } on Object {
      // nada que borrar
    }
    state = const AsyncData(null);
  }
}

// ---------------------------------------------------------------------------
// Validaciones del formulario
// ---------------------------------------------------------------------------

final _username = RegExp(r'^[a-z0-9_.]{3,20}$');
final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$');

String? validateUsername(String? v) {
  final s = (v ?? '').trim().toLowerCase();
  if (s.isEmpty) return 'Elegí un nombre de usuario.';
  if (s.length < 3) return 'Usá al menos 3 caracteres.';
  if (s.length > 20) return 'Usá 20 caracteres como máximo.';
  if (!_username.hasMatch(s)) {
    return 'Solo letras, números, punto y guion bajo (sin espacios).';
  }
  return null;
}

String? validateEmail(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Escribí tu email.';
  if (!_email.hasMatch(s)) return 'Ese email no parece válido.';
  return null;
}

/// [creating]: al registrarse se piden reglas mínimas; al entrar, solo que no esté vacía.
String? validatePassword(String? v, {bool creating = true}) {
  final s = v ?? '';
  if (s.isEmpty) return 'Escribí tu contraseña.';
  if (!creating) return null;
  if (s.length < 8) return 'Usá al menos 8 caracteres.';
  if (!RegExp('[A-Za-z]').hasMatch(s) || !RegExp('[0-9]').hasMatch(s)) {
    return 'Combiná letras y números.';
  }
  return null;
}
