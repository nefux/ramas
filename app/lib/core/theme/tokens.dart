import 'package:flutter/material.dart';

/// Tokens de la identidad v4.
abstract final class RamasColors {
  static const violet = Color(0xFF5717D4);
  static const cream = Color(0xFFFFFFF2);
  static const card = Color(0xFFF1EEE1);
  static const softCream = Color(0xFFECE8DA);
  static const border = Color(0xFFE6E2D3);
  static const ink = Color(0xFF0F0F0F);
  static const inkSoft = Color(0xFF5E5A4F); // ≥ 6:1 sobre crema
  static const lime = Color(0xFF99FF5E); // solo sobre violeta
  static const onViolet = Color(0xFFE4DBFF); // texto secundario sobre violeta
  static const amber = Color(0xFFFFB020); // esperando tu OK
  static const coral = Color(0xFFE0603F); // perdió / rechazado
  static const green = Color(
    0xFF1F7A43,
  ); // rendimiento (oscuro: no se confunde con el ocre)
  static const ochre = Color(0xFFC08A3E); // lo que hiciste
  static const amberSoft = Color(0xFFFFF3D6);
  static const greenSoft = Color(0xFFE4F5EA);
  static const coralDeep = Color(
    0xFFB4442A,
  ); // avisos de error (texto blanco legible)
  static const coralSoft = Color(0xFFFCE7E1);
  static const violetSoft = Color(0xFFECE4FF);
}

abstract final class RamasRadius {
  static const s = 18.0;
  static const m = 30.0;
  static const l = 40.0;
}
