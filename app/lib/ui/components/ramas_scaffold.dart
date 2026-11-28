import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout.dart';
import '../../core/theme/tokens.dart';
import 'brand.dart';

/// Alto de la cabecera más alta (Inicio: logo, etiqueta, cifra grande y texto).
const headerMinHeight = 176.0;

/// Franja violeta arriba (lo importante) + tarjeta crema (detalle y botones).
/// Al desplazar se mueve toda la pantalla: primero se va la cabecera y la tarjeta
/// crece hasta arriba; recién ahí corre el contenido. [back] ("volver") y [bottom]
/// (la acción principal) quedan siempre a la vista.
class RamasScaffold extends StatelessWidget {
  const RamasScaffold({
    super.key,
    required this.header,
    required this.body,
    this.back = false,
    this.bottom,
    this.wide = false,
    this.aside,
    this.brand = true,
  });
  final Widget header;
  final Widget body;
  final bool back;
  final Widget? bottom;

  /// El detalle se arma en dos columnas ([AdaptiveColumns]) y puede ocupar más
  /// ancho en pantallas grandes. Si no, una columna con ancho de lectura.
  final bool wide;

  /// Solo escritorio: va en el panel violeta, debajo de la cabecera, para
  /// aprovechar el alto (lista de pendientes, línea de tiempo, filtros…).
  /// En teléfono y tablet no se muestra: ese contenido ya está en [body].
  final Widget? aside;

  /// Muestra el logo arriba (la marca no se pierde al navegar). Inicio lo
  /// apaga porque ya lo tiene en su cabecera; con riel, el riel lo muestra.
  final bool brand;

  /// Logo visible: siempre en pantallas con "volver" (fuera de las pestañas,
  /// sin riel); en las pestañas, solo si no hay riel que ya lo muestre.
  bool _showLogo(BuildContext context) =>
      brand && (back || !context.windowSize.hasRail);

  /// Fila de arriba: volver a la izquierda y el logo a la derecha.
  Widget _topRow(BuildContext context, EdgeInsets padding) {
    final logo = _showLogo(context);
    if (!back && !logo) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (back) _backButton(context),
          const Spacer(),
          if (logo)
            Semantics(
              label: 'Ramas',
              child: const ExcludeSemantics(child: RamasLogo(size: 24)),
            ),
        ],
      ),
    );
  }

  static const _r = Radius.circular(RamasRadius.m);

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: RamasColors.violet,
    body: WindowSizeBuilder(
      builder: (context, size) => PaneScope(
        twoPane: size.isTwoPane,
        child: size.isTwoPane ? _twoPane(context) : _stacked(context, size),
      ),
    ),
  );

  Widget _backButton(BuildContext context) => IconButton(
    tooltip: 'Volver',
    style: IconButton.styleFrom(
      backgroundColor: RamasColors.cream.withValues(alpha: .14),
      foregroundColor: RamasColors.cream,
    ),
    onPressed: () => context.canPop() ? context.pop() : context.go('/inicio'),
    icon: const Icon(Icons.arrow_back_rounded),
  );

  /// Teléfono y tablet parada: cabecera arriba, tarjeta abajo. En tablet el
  /// contenido se centra con ancho de lectura en vez de estirarse.
  Widget _stacked(BuildContext context, WindowSize size) {
    final side = size.isCompact ? 22.0 : 40.0;
    final cardSide = size.isCompact ? 8.0 : 24.0;
    Widget limit(Widget child) =>
        size.isCompact ? child : Readable(maxWidth: 720, child: child);
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          _topRow(context, EdgeInsets.fromLTRB(side, 8, side, 4)),
          Expanded(
            child: NestedScrollView(
              headerSliverBuilder: (context, _) => [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      side,
                      back || _showLogo(context) ? 6 : 24,
                      side,
                      26,
                    ),
                    // Alto mínimo común: la tarjeta empieza a la misma altura en todas las pestañas.
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: double.infinity,
                        minHeight: headerMinHeight,
                      ),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: limit(header),
                      ),
                    ),
                  ),
                ),
              ],
              // Parte de arriba de la tarjeta: lo que se desplaza.
              body: Padding(
                padding: EdgeInsets.symmetric(horizontal: cardSide),
                child: Container(
                  width: double.infinity,
                  clipBehavior: Clip.antiAlias,
                  padding: EdgeInsets.fromLTRB(
                    size.isCompact ? 14 : 28,
                    22,
                    size.isCompact ? 14 : 28,
                    0,
                  ),
                  decoration: const BoxDecoration(
                    color: RamasColors.cream,
                    borderRadius: BorderRadius.vertical(top: _r),
                  ),
                  child: limit(body),
                ),
              ),
            ),
          ),
          // Parte de abajo de la tarjeta, fija: acción principal y esquinas redondeadas.
          Padding(
            padding: EdgeInsets.fromLTRB(
              cardSide,
              0,
              cardSide,
              8 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Container(
              width: double.infinity,
              padding: bottom == null
                  ? const EdgeInsets.only(top: 14)
                  : const EdgeInsets.fromLTRB(14, 10, 14, 14),
              decoration: BoxDecoration(
                color: RamasColors.cream,
                borderRadius: const BorderRadius.vertical(bottom: _r),
                border: bottom == null
                    ? null
                    : const Border(top: BorderSide(color: RamasColors.border)),
              ),
              child: bottom == null ? null : limit(bottom!),
            ),
          ),
        ],
      ),
    );
  }

  /// Laptop y monitor: resumen violeta a la izquierda (siempre a la vista) y
  /// detalle crema a la derecha, con la acción principal fija abajo del detalle.
  Widget _twoPane(BuildContext context) => SafeArea(
    child: LayoutBuilder(
      builder: (context, box) {
        // El resumen ocupa lo justo; el resto de la pantalla es para el detalle.
        final pane = (box.maxWidth * .3).clamp(340.0, 440.0);
        final bodyWidth = wide ? maxWideWidth : maxReadableWidth;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: pane,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _topRow(context, const EdgeInsets.fromLTRB(28, 20, 28, 0)),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        32,
                        back || _showLogo(context) ? 16 : 36,
                        28,
                        32,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(alignment: Alignment.topLeft, child: header),
                          if (aside != null) ...[
                            const SizedBox(height: 32),
                            aside!,
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 16, 16, 16),
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: const BoxDecoration(
                    color: RamasColors.cream,
                    borderRadius: BorderRadius.all(_r),
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(32, 32, 32, 0),
                          child: Readable(maxWidth: bodyWidth, child: body),
                        ),
                      ),
                      if (bottom != null)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(32, 14, 32, 18),
                          decoration: const BoxDecoration(
                            border: Border(
                              top: BorderSide(color: RamasColors.border),
                            ),
                          ),
                          child: Readable(
                            maxWidth: bodyWidth,
                            child: Align(
                              alignment: Alignment.centerRight,
                              // La acción no se estira de punta a punta.
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 560,
                                ),
                                child: bottom,
                              ),
                            ),
                          ),
                        )
                      else
                        const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Le dice al contenido si la pantalla está en dos paneles (escritorio), para
/// no repetir lo que ya muestra el [RamasScaffold.aside].
class PaneScope extends InheritedWidget {
  const PaneScope({super.key, required this.twoPane, required super.child});
  final bool twoPane;

  static bool twoPaneOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaneScope>()?.twoPane ?? false;

  @override
  bool updateShouldNotify(PaneScope old) => old.twoPane != twoPane;
}

/// Muestra [child] solo en teléfono y tablet (en escritorio vive en el aside).
class OnlyStacked extends StatelessWidget {
  const OnlyStacked({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      PaneScope.twoPaneOf(context) ? const SizedBox.shrink() : child;
}
