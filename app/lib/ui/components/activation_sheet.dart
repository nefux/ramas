import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import 'brand.dart';
import 'ramas_button.dart';

/// Lo que el agente respeta de un plan, en filas para mostrar.
List<(String, String)> planRows(PlanRule r) => [
  ('Cuándo', r.when),
  ('A dónde', r.where),
  ('Límite por movimiento', money(r.limit)),
  ('Nunca tocar', '${ars(r.cushion)} en pesos'),
  ('Quién aprueba', 'Vos, en cada movimiento'),
];

/// Hoja "Activar mi plan". Devuelve true si el usuario confirma.
Future<bool> showActivationSheet(BuildContext context, PlanRule rule) async =>
    await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: RamasColors.cream,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(RamasRadius.m),
        ),
      ),
      builder: (c) => SheetBody(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ACTIVAR', style: monoLabel()),
              const SizedBox(height: 6),
              Text(rule.title, style: h3(color: RamasColors.ink, size: 24)),
              const SizedBox(height: 14),
              for (final (k, v) in planRows(rule))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    spacing: 12,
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
                'Tu agente nunca mueve plata sin tu OK. Podés pausarlo cuando quieras. '
                'Si ya tenías un plan, este lo reemplaza.',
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
