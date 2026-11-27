import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/env.dart';
import 'core/page_color.dart';
import 'core/router.dart';
import 'core/theme/theme.dart';
import 'core/theme/tokens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Inter y Fragment Mono van en assets/google_fonts: sin descarga ni salto de letra.
  GoogleFonts.config.allowRuntimeFetching = false;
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
  // Bajo las barras del navegador va el color con que termina cada pantalla:
  // violeta en la bienvenida, crema en el resto (barra de pestañas / hoja crema).
  void syncPageColor() {
    final path = router.routerDelegate.currentConfiguration.uri.path;
    setPageColor(path == '/' ? '#5717D4' : '#FFFFF2');
  }

  router.routerDelegate.addListener(syncPageColor);
  syncPageColor();
}

class RamasApp extends StatelessWidget {
  const RamasApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Ramas',
    theme: buildTheme(),
    routerConfig: router,
    // En pantallas anchas (web) la app se ve como el teléfono de los diseños.
    builder: (context, child) {
      final size = MediaQuery.sizeOf(context);
      if (size.width < 600) return child!;
      return ColoredBox(
        color: const Color(0xFFE9E3F7),
        child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(RamasRadius.l),
            child: SizedBox(
              width: 400,
              height: (size.height - 32).clamp(560, 860),
              child: child,
            ),
          ),
        ),
      );
    },
    debugShowCheckedModeBanner: false,
  );
}
