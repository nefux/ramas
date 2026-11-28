import 'package:flutter/widgets.dart';

/// Clases de tamaño de ventana de Material 3 (m3.material.io/foundations/layout).
/// Se decide por el ancho disponible, no por el tipo de aparato: una laptop con
/// la ventana angosta se ve como tablet, y una tablet acostada como laptop.
enum WindowSize {
  /// < 600: teléfonos. Barra abajo, una columna.
  compact,

  /// 600–839: tablets paradas, teléfonos plegables abiertos. Riel a la izquierda.
  medium,

  /// 840–1199: tablets acostadas, laptops chicas. Dos paneles.
  expanded,

  /// 1200–1599: laptops y monitores. Riel con nombres.
  large,

  /// ≥ 1600: monitores grandes. El contenido no se estira más allá de [maxAppWidth].
  extraLarge;

  static WindowSize of(double width) => switch (width) {
    < 600 => compact,
    < 840 => medium,
    < 1200 => expanded,
    < 1600 => large,
    _ => extraLarge,
  };

  bool get isCompact => this == compact;

  /// Tiene lugar para resumen (violeta) y detalle (crema) lado a lado.
  bool get isTwoPane => index >= expanded.index;

  /// Riel de navegación en vez de barra abajo.
  bool get hasRail => index >= medium.index;

  /// Riel abierto, con nombres al lado de los íconos.
  bool get hasWideRail => index >= large.index;
}

/// Ancho máximo de toda la app en monitores gigantes (riel + paneles). Más allá,
/// las filas quedan tan lejos que cuesta seguirlas con la vista.
const maxAppWidth = 2200.0;

/// Ancho cómodo de lectura para una sola columna (~70 caracteres por línea).
const maxReadableWidth = 760.0;

/// Ancho máximo del detalle cuando se arma en dos columnas ([AdaptiveColumns]).
const maxWideWidth = 1320.0;

extension WindowSizeX on BuildContext {
  WindowSize get windowSize => WindowSize.of(MediaQuery.sizeOf(this).width);

  /// Escritorio: se usa mouse, así que los textos dicen "hacé clic", no "tocá".
  bool get usesMouse => windowSize.isTwoPane;
}

/// Mide el ancho que le dan (no el de la pantalla) y elige la clase de tamaño.
/// Sirve dentro de paneles: un panel de 700 px se arma como "medium".
class WindowSizeBuilder extends StatelessWidget {
  const WindowSizeBuilder({super.key, required this.builder});
  final Widget Function(BuildContext context, WindowSize size) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => builder(context, WindowSize.of(box.maxWidth)),
  );
}

/// Centra [child] y lo limita a [maxWidth] (por defecto, ancho de lectura).
class Readable extends StatelessWidget {
  const Readable({
    super.key,
    required this.child,
    this.maxWidth = maxReadableWidth,
  });
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// Dos columnas cuando hay lugar (lo principal a la izquierda, lo de apoyo a la
/// derecha) y una sola, una debajo de otra, cuando no. Se decide por el ancho
/// disponible, así funciona igual dentro de un panel que en toda la pantalla.
class AdaptiveColumns extends StatelessWidget {
  const AdaptiveColumns({
    super.key,
    required this.primary,
    required this.secondary,
    this.breakpoint = 880,
    this.gap = 32,
    this.primaryFlex = 3,
    this.secondaryFlex = 2,
  });
  final List<Widget> primary, secondary;
  final double breakpoint, gap;
  final int primaryFlex, secondaryFlex;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth < breakpoint) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [...primary, ...secondary],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: primaryFlex,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: primary,
            ),
          ),
          SizedBox(width: gap),
          Expanded(
            flex: secondaryFlex,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: secondary,
            ),
          ),
        ],
      );
    },
  );
}
