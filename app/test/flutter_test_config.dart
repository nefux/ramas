import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:ramas/state/seen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Carga Inter y Fragment Mono (de assets) antes de los tests, como hace `main()`.
/// Si no, la fuente termina de cargar en medio del primer test de cada archivo y
/// deja un frame pendiente ("An animation is still running…").
///
/// También marca como vistas las ayudas (tutorial y tips) para que no tapen las
/// pantallas; los tests del tutorial arrancan con [SharedPreferences] vacío.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  setUpAll(() async {
    for (final w in [400, 500, 600, 700, 800]) {
      GoogleFonts.inter(fontWeight: FontWeight.values[w ~/ 100 - 1]);
    }
    GoogleFonts.fragmentMono();
    await GoogleFonts.pendingFonts();
  });
  setUp(() => SharedPreferences.setMockInitialValues({'ramas_seen': Seen.all}));
  await testMain();
}
