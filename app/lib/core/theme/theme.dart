import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'tokens.dart';

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: RamasColors.violet,
      primary: RamasColors.violet,
      surface: RamasColors.cream,
      brightness: Brightness.light,
    ),
    scaffoldBackgroundColor: RamasColors.cream,
  );
  final inter = GoogleFonts.interTextTheme(base.textTheme)
      .apply(bodyColor: RamasColors.ink, displayColor: RamasColors.ink);
  return base.copyWith(
    textTheme: inter.copyWith(
      headlineLarge: inter.headlineLarge?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.8,
      ),
      headlineMedium: inter.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.4,
      ),
      bodyMedium: inter.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
    ),
  );
}

/// Etiquetas en mayúsculas, Fragment Mono 11 px.
TextStyle monoLabel({Color color = RamasColors.inkSoft}) =>
    GoogleFonts.fragmentMono(fontSize: 11, letterSpacing: 0.6, color: color);
