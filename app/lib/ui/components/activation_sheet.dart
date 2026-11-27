import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import 'ramas_button.dart';

/// Reglas fijas del plan de ejemplo (límites que el agente nunca cruza).
const planRules = [
  ('Límite por movimiento', r'$500'),
  ('Nunca tocar', r'$150 en pesos'),
  ('Quién aprueba', 'Tú, cada movimiento'),
];

/// Hoja "Activar mi plan". Devuelve true si el usuario confirma.
Future<bool> showActivationSheet(BuildContext context, String plan) async =>
    await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: RamasColors.cream,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(RamasRadius.m),
        ),
      ),
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ACTIVAR', style: monoLabel()),
              const SizedBox(height: 6),
              Text(plan, style: h3(color: RamasColors.ink, size: 24)),
              const SizedBox(height: 14),
              for (final (k, v) in planRules)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(k, style: sans(15, color: RamasColors.inkSoft)),
                      Flexible(
                        child: Text(
                          v,
                          textAlign: TextAlign.right,
                          style: sans(15, w: FontWeight.w600, ls: -.02),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'Tu agente nunca mueve plata sin tu OK. Puedes pausarlo cuando quieras.',
                style: sans(13.5, color: RamasColors.inkSoft, height: 1.45),
              ),
              const SizedBox(height: 16),
              RamasButton('Activar', onPressed: () => Navigator.pop(c, true)),
              const SizedBox(height: 8),
              RamasButton(
                'Ahora no',
                kind: RamasButtonKind.soft,
                onPressed: () => Navigator.pop(c, false),
              ),
            ],
          ),
        ),
      ),
    ) ??
    false;
