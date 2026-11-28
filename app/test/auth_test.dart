import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/core/router.dart';
import 'package:ramas/data/api_repository.dart';
import 'package:ramas/main.dart';
import 'package:ramas/state/auth.dart';
import 'package:ramas/state/providers.dart';

void main() {
  setUp(() => SessionNotifier.delay = Duration.zero);

  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  Future<void> type(WidgetTester t, String label, String text) async {
    final field = find.ancestor(
      of: find.text(label),
      matching: find.byType(Column),
    );
    await t.enterText(
      find.descendant(of: field.first, matching: find.byType(TextFormField)),
      text,
    );
  }

  test('validaciones del formulario', () {
    expect(validateUsername(''), isNotNull);
    expect(validateUsername('ab'), contains('3'));
    expect(validateUsername('ana perez'), contains('Solo'));
    expect(validateUsername('ana.perez'), contains('Solo'));
    expect(validateUsername('ana_perez_1'), isNull);
    expect(validateEmail('ana@'), isNotNull);
    expect(validateEmail('ana@ramas.app'), isNull);
    expect(validatePassword('corta1'), contains('8'));
    expect(validatePassword('solamenteletras'), contains('números'));
    expect(validatePassword('clave1234'), isNull);
    // Al entrar no se piden reglas (la cuenta ya existe).
    expect(validatePassword('x', creating: false), isNull);
  });

  testWidgets('registro: valida, crea la cuenta, entra y cierra sesión', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    router.go('/');
    await t.pumpAndSettle();
    await t.tap(find.text('Crear cuenta'));
    await t.pumpAndSettle();

    // Vacío: avisa qué falta en cada campo.
    await t.tap(find.text('Crear mi cuenta'));
    await t.pumpAndSettle();
    expect(find.text('Elegí un nombre de usuario.'), findsOneWidget);
    expect(find.text('Escribí tu email.'), findsOneWidget);
    expect(find.text('Escribí tu contraseña.'), findsOneWidget);

    await type(t, 'Nombre de usuario', 'ana_perez');
    await type(t, 'Email', 'ana@ramas.app');
    await type(t, 'Contraseña', 'clave1234');
    await t.tap(find.text('Crear mi cuenta'));
    await t.pumpAndSettle();

    // Recién creada: la guiamos a armar su primer plan.
    expect(find.text('CUENTA CREADA'), findsOneWidget);
    expect(find.text('¿CÓMO QUERÉS EMPEZAR?'), findsOneWidget);
    await t.tap(find.text('Ahora no, ir al inicio'));
    await t.pumpAndSettle();
    expect(find.text('HOLA · TU PLATA'), findsOneWidget);
    expect(find.text('A'), findsOneWidget); // avatar con la inicial

    await t.tap(find.byTooltip('@ana_perez'));
    await t.pumpAndSettle();
    expect(find.text('ana@ramas.app'), findsOneWidget);
    await t.tap(find.text('Cerrar sesión'));
    await t.pumpAndSettle();
    expect(find.text('Crear cuenta'), findsOneWidget);

    // El mismo email ya tiene cuenta en este dispositivo.
    await t.pump(const Duration(seconds: 5)); // se va el aviso de abajo
    await t.pumpAndSettle();
    await t.tap(find.text('Crear cuenta'));
    await t.pumpAndSettle();
    await type(t, 'Nombre de usuario', 'otra');
    await type(t, 'Email', 'ana@ramas.app');
    await type(t, 'Contraseña', 'clave1234');
    await t.tap(find.text('Crear mi cuenta'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('Ya hay una cuenta con ese email'),
      findsOneWidget,
    );
  });

  testWidgets('login: recuerda el usuario y pide el email para recuperar', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    router.go('/login');
    await t.pumpAndSettle();

    await t.tap(find.text('¿Olvidaste tu contraseña?'));
    await t.pumpAndSettle();
    expect(find.textContaining('Escribí tu email arriba'), findsOneWidget);

    await type(t, 'Email', 'leo@ramas.app');
    await type(t, 'Contraseña', 'lo-que-sea');
    await t.tap(find.text('Entrar'));
    await t.pumpAndSettle();
    expect(find.text('Hola de nuevo, @leo.'), findsOneWidget);

    // Volver a la bienvenida con sesión: ofrece seguir con esa cuenta.
    router.go('/');
    await t.pumpAndSettle();
    expect(find.text('Seguir como @leo'), findsOneWidget);
  });

  testWidgets('el selector cambia de modo sin perder el email escrito', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(const ProviderScope(child: RamasApp()));
    router.go('/login');
    await t.pumpAndSettle();
    expect(find.text('Nombre de usuario'), findsNothing);
    await type(t, 'Email', 'leo@ramas.app');
    await t.tap(find.text('Crear cuenta'));
    await t.pumpAndSettle();
    expect(find.text('Nombre de usuario'), findsOneWidget);
    expect(find.text('Crear mi cuenta'), findsOneWidget);
    expect(find.text('leo@ramas.app'), findsOneWidget);
  });

  testWidgets('disponibilidad de usuario en vivo con fallback offline', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          usernameCheckerProvider.overrideWithValue((name) async {
            if (name == 'ocupado') {
              return const UsernameCheck(
                available: false,
                reason: 'Ese nombre de usuario ya está en uso.',
              );
            }
            if (name == 'sin_red') return null;
            return const UsernameCheck(available: true);
          }),
        ],
        child: const RamasApp(),
      ),
    );
    router.go('/registro');
    await t.pumpAndSettle();

    await type(t, 'Nombre de usuario', 'libre_ok');
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(find.text('¡Está disponible!'), findsOneWidget);

    await type(t, 'Nombre de usuario', 'ocupado');
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(find.text('Ese nombre de usuario ya está en uso.'), findsOneWidget);

    // Si el check falla (null), no traba el formulario.
    await type(t, 'Nombre de usuario', 'sin_red');
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(find.text('Ese nombre de usuario ya está en uso.'), findsNothing);
    expect(find.text('Así te mostramos en la app.'), findsOneWidget);
  });
}
