import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        AuthException,
        AuthRetryableFetchException,
        GoTrueClient,
        Supabase,
        User;

import '../core/env.dart';
import '../data/app_error.dart';

/// Cuentas de la app.
///
/// - **Con Supabase configurado** (`SUPABASE_URL`/`SUPABASE_ANON_KEY`): login y
///   registro reales con Supabase Auth (docs/api.md §3.1 B). El registro manda
///   `data: {username}` y un trigger de la base crea la cuenta `live` en US$0.
/// - **Sin Supabase** (o `USE_DEMO=true`): maqueta local. La cuenta queda en el
///   dispositivo, para probar el flujo sin servidor. Nunca se guarda la contraseña.
class AppUser {
  const AppUser({required this.username, required this.email});
  final String username, email;

  String get handle => '@$username';
  String get initial => username.isEmpty ? '?' : username[0].toUpperCase();

  Map<String, String> toJson() => {'username': username, 'email': email};
  static AppUser? fromJson(Object? j) => j is Map
      ? AppUser(username: '${j['username']}', email: '${j['email']}')
      : null;

  /// Usuario de Supabase → [AppUser]. La sesión anónima ("Probar sin cuenta")
  /// no es una cuenta: devuelve null.
  static AppUser? fromSupabase(User? u) {
    if (u == null || u.isAnonymous || u.email == null) return null;
    final name = u.userMetadata?['username'];
    return AppUser(
      username: name is String && name.isNotEmpty
          ? name
          : u.email!.split('@').first,
      email: u.email!,
    );
  }
}

/// Usa Supabase Auth de verdad (si no, la maqueta local).
bool get realAuth => Env.hasSupabase && !Env.forceDemo;

/// Sesión actual (null = sin cuenta: cuenta de ejemplo).
final sessionProvider = AsyncNotifierProvider<SessionNotifier, AppUser?>(
  SessionNotifier.new,
);

class SessionNotifier extends AsyncNotifier<AppUser?> {
  static const _sessionKey = 'ramas_session';
  static const _accountsKey = 'ramas_accounts'; // maqueta: email → usuario

  /// Demora de la maqueta (se ven los estados de carga). Los tests la ponen en 0.
  static Duration delay = const Duration(milliseconds: 900);

  GoTrueClient get _auth => Supabase.instance.client.auth;

  @override
  Future<AppUser?> build() async {
    if (realAuth) {
      // Cambios de sesión (login, logout, token renovado, otra pestaña).
      final sub = _auth.onAuthStateChange.listen(
        (s) => state = AsyncData(AppUser.fromSupabase(s.session?.user)),
        onError: (_) {},
      );
      ref.onDispose(sub.cancel);
      return AppUser.fromSupabase(_auth.currentUser);
    }
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_sessionKey);
      return raw == null ? null : AppUser.fromJson(jsonDecode(raw));
    } on Object {
      return null;
    }
  }

  /// Crea la cuenta. Devuelve false si el proyecto pide confirmar el email
  /// antes de entrar (la cuenta existe, pero todavía no hay sesión).
  Future<bool> signUp({
    required String username,
    required String email,
    required String password,
  }) async {
    final name = username.trim().toLowerCase();
    final mail = email.trim().toLowerCase();
    if (realAuth) {
      return _guard(() async {
        await _leaveDemoSession();
        final res = await _auth.signUp(
          email: mail,
          password: password,
          data: {'username': name},
        );
        if (res.session == null) return false;
        state = AsyncData(AppUser.fromSupabase(res.session!.user));
        return true;
      });
    }
    await Future<void>.delayed(delay);
    final p = await SharedPreferences.getInstance();
    if ((await _localAccounts(p)).containsKey(mail)) {
      throw const AppError(
        'Ya hay una cuenta con ese email. Probá iniciar sesión.',
        kind: AppErrorKind.conflict,
      );
    }
    await _saveLocal(AppUser(username: name, email: mail), register: true);
    return true;
  }

  Future<void> signIn({required String email, required String password}) async {
    final mail = email.trim().toLowerCase();
    if (realAuth) {
      return _guard(() async {
        await _leaveDemoSession();
        final res = await _auth.signInWithPassword(
          email: mail,
          password: password,
        );
        state = AsyncData(AppUser.fromSupabase(res.user ?? res.session?.user));
      });
    }
    await Future<void>.delayed(delay);
    final p = await SharedPreferences.getInstance();
    // Maqueta: cualquier email y contraseña válidos entran.
    final name = (await _localAccounts(p))[mail] ?? mail.split('@').first;
    await _saveLocal(AppUser(username: name, email: mail));
  }

  Future<void> resetPassword(String email) async {
    if (realAuth) {
      return _guard(() => _auth.resetPasswordForEmail(email.trim()));
    }
    await Future<void>.delayed(delay); // la maqueta no manda emails
  }

  Future<void> signOut() async {
    if (realAuth) {
      await _guard(() => _auth.signOut());
      state = const AsyncData(null);
      return;
    }
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_sessionKey);
    } on Object {
      // nada que borrar
    }
    state = const AsyncData(null);
  }

  /// La sesión anónima de "Probar sin cuenta" no se mezcla con la cuenta nueva.
  Future<void> _leaveDemoSession() async {
    if (_auth.currentUser?.isAnonymous ?? false) await _auth.signOut();
  }

  Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on AppError {
      rethrow;
    } on AuthRetryableFetchException {
      throw const AppError(
        'No pudimos conectarnos. Revisá tu conexión a internet.',
        kind: AppErrorKind.offline,
      );
    } on AuthException catch (e) {
      throw AppError(authMessage(e), kind: AppErrorKind.invalid);
    } on Object catch (e) {
      throw AppError.from(e);
    }
  }

  Future<Map<String, String>> _localAccounts(SharedPreferences p) async {
    try {
      final raw = p.getString(_accountsKey);
      if (raw == null) return {};
      return (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v'));
    } on Object {
      return {};
    }
  }

  Future<void> _saveLocal(AppUser u, {bool register = false}) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_sessionKey, jsonEncode(u.toJson()));
      if (register) {
        final accounts = await _localAccounts(p)
          ..[u.email] = u.username;
        await p.setString(_accountsKey, jsonEncode(accounts));
      }
    } on Object {
      // Sin almacenamiento: la sesión dura mientras la app esté abierta.
    }
    state = AsyncData(u);
  }
}

/// Mensajes de Supabase Auth en lenguaje simple. Para "datos incorrectos" no se
/// dice cuál de los dos falló: así no se puede averiguar qué emails tienen cuenta.
String authMessage(AuthException e) {
  final code = e.code ?? '';
  final msg = e.message.toLowerCase();
  if (code == 'invalid_credentials' || msg.contains('invalid login')) {
    return 'El email o la contraseña no son correctos.';
  }
  if (code == 'user_already_exists' ||
      code == 'email_exists' ||
      msg.contains('already registered')) {
    return 'Ya hay una cuenta con ese email. Probá iniciar sesión.';
  }
  // El trigger de la base rechaza el username (repetido o con formato inválido).
  if (msg.contains('database error saving new user') ||
      msg.contains('username')) {
    return 'Ese nombre de usuario ya está en uso o no es válido. Probá con otro.';
  }
  if (code == 'email_not_confirmed' || msg.contains('not confirmed')) {
    return 'Todavía no confirmaste tu email. Revisá tu correo y tocá el enlace.';
  }
  if (code == 'weak_password' || msg.contains('password should')) {
    return 'La contraseña es muy débil. Usá al menos 8 caracteres, con letras y números.';
  }
  if (code == 'over_email_send_rate_limit' ||
      code == 'over_request_rate_limit' ||
      e.statusCode == '429') {
    return 'Hiciste muchos intentos seguidos. Esperá un minuto y probá de nuevo.';
  }
  if (code == 'email_address_invalid' || msg.contains('invalid email')) {
    return 'Ese email no parece válido.';
  }
  if (code == 'signup_disabled') {
    return 'Por ahora no se pueden crear cuentas nuevas.';
  }
  return 'No pudimos completar la operación. Probá de nuevo en unos segundos.';
}

// ---------------------------------------------------------------------------
// Validaciones del formulario (mismas reglas que la base: ^[a-z0-9_]{3,20}$)
// ---------------------------------------------------------------------------

final _username = RegExp(r'^[a-z0-9_]{3,20}$');
final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$');

/// Lo que se puede tipear en el usuario (las mayúsculas se pasan a minúsculas).
final usernameChars = RegExp('[A-Za-z0-9_]');

String? validateUsername(String? v) {
  final s = (v ?? '').trim().toLowerCase();
  if (s.isEmpty) return 'Elegí un nombre de usuario.';
  if (s.length < 3) return 'Usá al menos 3 caracteres.';
  if (s.length > 20) return 'Usá 20 caracteres como máximo.';
  if (!_username.hasMatch(s)) {
    return 'Solo letras, números y guion bajo (sin espacios ni puntos).';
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
