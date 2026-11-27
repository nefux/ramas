import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/env.dart';
import 'core/router.dart';
import 'core/theme/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
    debugShowCheckedModeBanner: false,
  );
}
