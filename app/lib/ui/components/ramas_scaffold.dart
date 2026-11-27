import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';

/// Franja violeta arriba (lo importante) + hoja crema abajo (detalle y botones).
/// [back] muestra "volver" (o vuelve a Inicio si se entró directo por URL).
/// [bottom] queda fijo abajo: la acción principal siempre a la vista.
/// Alto de la cabecera más alta (Inicio: logo, etiqueta, cifra grande y texto).
const headerMinHeight = 176.0;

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

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: RamasColors.violet,
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(22, back ? 8 : 24, 22, 26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (back) ...[
                  IconButton(
                    tooltip: 'Volver',
                    style: IconButton.styleFrom(
                      backgroundColor: RamasColors.cream.withValues(alpha: .14),
                      foregroundColor: RamasColors.cream,
                    ),
                    onPressed: () => context.canPop()
                        ? context.pop()
                        : context.go('/inicio'),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(height: 10),
                ],
                // Alto mínimo común: la hoja crema empieza a la misma altura en todas las pestañas.
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: double.infinity,
                    minHeight: headerMinHeight,
                  ),
                  child: Align(alignment: Alignment.topLeft, child: header),
                ),
              ],
            ),
          ),
          // Tarjeta crema flotando sobre el violeta: arriba, abajo (pestañas) y bajo
          // las barras del navegador todo es violeta, sin cortes de color.
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                8,
                0,
                8,
                8 + MediaQuery.paddingOf(context).bottom,
              ),
              child: Container(
                width: double.infinity,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: RamasColors.cream,
                  borderRadius: BorderRadius.circular(RamasRadius.m),
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 22, 14, 0),
                        child: body,
                      ),
                    ),
                    if (bottom != null)
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: RamasColors.border),
                          ),
                        ),
                        child: bottom,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
