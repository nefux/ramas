import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/env.dart';
import 'core/layout.dart';
import 'core/router.dart';
import 'core/theme/theme.dart';
import 'core/theme/tokens.dart';
import 'ui/components/agent_bubble.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Inter y Fragment Mono van en assets/google_fonts: sin descarga ni salto de letra.
  GoogleFonts.config.allowRuntimeFetching = false;
  // Las fuentes empaquetadas son OFL: su licencia aparece en la pantalla de licencias.
  LicenseRegistry.addLicense(() async* {
    for (final f in ['Inter', 'FragmentMono']) {
      yield LicenseEntryWithLineBreaks([
        'google_fonts',
      ], await rootBundle.loadString('assets/google_fonts/OFL-$f.txt'));
    }
  });
  // Precarga las variantes usadas; el splash cubre esta espera.
  for (final w in [400, 500, 600, 700, 800]) {
    GoogleFonts.inter(fontWeight: FontWeight.values[w ~/ 100 - 1]);
  }
  GoogleFonts.fragmentMono();
  await GoogleFonts.pendingFonts();
  if (Env.hasSupabase) {
    await Supabase.initialize(
      url: Env.supabaseUrl,
      publishableKey: Env.supabaseAnonKey,
    );
  }
  runApp(const ProviderScope(child: RamasApp()));
}

class RamasApp extends StatelessWidget {
  const RamasApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Ramas',
    theme: buildTheme(),
    routerConfig: router,
    // Responsive (clases de tamaño M3, ver core/layout.dart): la app ocupa la
    // ventana; en monitores gigantes se centra con un máximo de [maxAppWidth].
    builder: (context, child) {
      final width = MediaQuery.sizeOf(context).width;
      final theme = Theme.of(context);
      // Burbuja del asistente IA arriba del Navigator, en toda la app.
      Widget app = Stack(children: [child!, const AgentBubble()]);
      // Avisos de abajo: en pantallas anchas, una tarjeta angosta, no una franja.
      if (!WindowSize.of(width).isCompact) {
        app = Theme(
          data: theme.copyWith(
            snackBarTheme: theme.snackBarTheme.copyWith(width: 520),
          ),
          child: app,
        );
      }
      if (width <= maxAppWidth) return app;
      return ColoredBox(
        color: RamasColors.violet,
        child: Center(
          child: SizedBox(
            width: maxAppWidth,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                size: Size(maxAppWidth, MediaQuery.sizeOf(context).height),
              ),
              child: app,
            ),
          ),
        ),
      );
    },
    debugShowCheckedModeBanner: false,
  );
}
