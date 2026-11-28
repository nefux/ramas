import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Carga Inter y Fragment Mono (de assets) antes de los tests, como hace `main()`.
/// Si no, la fuente termina de cargar en medio del primer test de cada archivo y
/// deja un frame pendiente ("An animation is still running…").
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
  await testMain();
}
