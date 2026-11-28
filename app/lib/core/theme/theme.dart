import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../ui/components/motion_extra.dart';
import 'tokens.dart';

/// Inter con cifras tabulares. [ls] va en em (-0.045 = titulares apretados).
TextStyle sans(
  double size, {
  FontWeight w = FontWeight.w500,
  double ls = -0.01,
  Color color = RamasColors.ink,
  double? height,
}) => GoogleFonts.inter(
  fontSize: size,
  fontWeight: w,
  letterSpacing: size * ls,
  color: color,
  height: height,
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// Titular de pantalla: 800, apretado.
TextStyle h3({Color color = RamasColors.cream, double size = 28}) =>
    sans(size, w: FontWeight.w800, ls: -0.045, color: color, height: 1.05);

/// Cifra grande (lima sobre violeta).
TextStyle big({Color color = RamasColors.lime, double size = 60}) =>
    sans(size, w: FontWeight.w800, ls: -0.055, color: color, height: 1);

/// Etiquetas en mayúsculas, Fragment Mono (texto ya en mayúsculas). Mínimo 12 px:
/// más chico no se lee bien en mayúsculas espaciadas, sobre todo para gente mayor.
TextStyle monoLabel({Color color = RamasColors.inkSoft, double size = 12}) =>
    GoogleFonts.fragmentMono(
      fontSize: size,
      letterSpacing: size * .1,
      color: color,
    );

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
  return base.copyWith(
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final p in TargetPlatform.values) p: const RamasPageTransitions(),
      },
    ),
    textTheme: GoogleFonts.interTextTheme(base.textTheme)
        .apply(bodyColor: RamasColors.ink, displayColor: RamasColors.ink),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: RamasColors.ink,
      shape: const StadiumBorder(),
      contentTextStyle: sans(14, w: FontWeight.w600, color: RamasColors.cream),
    ),
    // Riel (tablet y escritorio): mismo lenguaje que la barra de abajo.
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: RamasColors.violet,
      indicatorColor: RamasColors.cream,
      selectedIconTheme: const IconThemeData(color: RamasColors.violet),
      unselectedIconTheme: IconThemeData(
        color: RamasColors.onViolet.withValues(alpha: .75),
      ),
      selectedLabelTextStyle: sans(
        14,
        w: FontWeight.w700,
        color: RamasColors.cream,
      ),
      unselectedLabelTextStyle: sans(
        14,
        w: FontWeight.w600,
        color: RamasColors.onViolet.withValues(alpha: .75),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: RamasColors.violet,
      surfaceTintColor: Colors.transparent,
      indicatorColor: RamasColors.cream,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => sans(
          12,
          w: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w600,
          color: s.contains(WidgetState.selected)
              ? RamasColors.cream
              : RamasColors.onViolet.withValues(alpha: .75),
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected)
              ? RamasColors.violet
              : RamasColors.onViolet.withValues(alpha: .75),
        ),
      ),
    ),
  );
}
