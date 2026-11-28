import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';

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
  });
  final Widget header;
  final Widget body;
  final bool back;
  final Widget? bottom;

  static const _r = Radius.circular(RamasRadius.m);

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: RamasColors.violet,
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          if (back)
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  tooltip: 'Volver',
                  style: IconButton.styleFrom(
                    backgroundColor: RamasColors.cream.withValues(alpha: .14),
                    foregroundColor: RamasColors.cream,
                  ),
                  onPressed: () =>
                      context.canPop() ? context.pop() : context.go('/inicio'),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              ),
            ),
          Expanded(
            child: NestedScrollView(
              headerSliverBuilder: (context, _) => [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(22, back ? 6 : 24, 22, 26),
                    // Alto mínimo común: la tarjeta empieza a la misma altura en todas las pestañas.
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: double.infinity,
                        minHeight: headerMinHeight,
                      ),
                      child: Align(alignment: Alignment.topLeft, child: header),
                    ),
                  ),
                ),
              ],
              // Parte de arriba de la tarjeta: lo que se desplaza.
              body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Container(
                  width: double.infinity,
                  clipBehavior: Clip.antiAlias,
                  padding: const EdgeInsets.fromLTRB(14, 22, 14, 0),
                  decoration: const BoxDecoration(
                    color: RamasColors.cream,
                    borderRadius: BorderRadius.vertical(top: _r),
                  ),
                  child: body,
                ),
              ),
            ),
          ),
          // Parte de abajo de la tarjeta, fija: acción principal y esquinas redondeadas.
          Padding(
            padding: EdgeInsets.fromLTRB(
              8,
              0,
              8,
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
              child: bottom,
            ),
          ),
        ],
      ),
    ),
  );
}
