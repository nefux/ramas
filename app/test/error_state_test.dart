import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ramas/data/app_error.dart';
import 'package:ramas/data/models.dart';
import 'package:ramas/data/repository.dart';
import 'package:ramas/state/providers.dart';
import 'package:ramas/ui/screens/inicio_screen.dart';

/// Repo de ejemplo cuya cuenta falla las primeras [fails] veces.
class FlakyRepository extends DemoRepository {
  FlakyRepository(this.fails);
  int fails;

  @override
  Future<Account> account() async {
    if (fails-- > 0) {
      throw const AppError(
        'El servidor tardó demasiado en responder. Probá de nuevo.',
        kind:
            AppErrorKind.invalid, // no reintenta solo: el test controla cuándo
      );
    }
    return super.account();
  }
}

void main() {
  testWidgets('si la cuenta falla, explica qué pasó y deja reintentar', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    await t.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(FlakyRepository(1))],
        child: const MaterialApp(home: InicioScreen()),
      ),
    );
    await t.pump();
    await t.pump();
    expect(find.textContaining('tardó demasiado'), findsOneWidget);
    expect(find.text('Tu plata no se movió.'), findsOneWidget);

    await t.tap(find.text('Reintentar'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('tardó demasiado'), findsNothing);
    expect(find.text('ARMÁ TU PLAN'), findsOneWidget);
    await t.pumpAndSettle(); // deja terminar las animaciones de entrada
  });
}
