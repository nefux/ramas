import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import 'brand.dart';
import 'ramas_button.dart';

const _steps = [
  (
    Icons.edit_note_rounded,
    'Escribí tu plan',
    'Con tus palabras: "guardar el 30 % de lo que cobro en dólares".',
  ),
  (
    Icons.insights_rounded,
    'Mirá qué habría pasado',
    'Lo probamos con tus últimos 6 meses antes de usar un peso.',
  ),
  (
    Icons.verified_user_rounded,
    'Vos aprobás cada movimiento',
    'Tu agente propone; nada se mueve sin tu OK.',
  ),
];

/// Hoja "Cómo funciona": los 3 pasos de ramas.
Future<void> showHowItWorks(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: RamasColors.cream,
  showDragHandle: true,
  isScrollControlled: true,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(RamasRadius.m)),
  ),
  builder: (c) => SheetBody(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('CÓMO FUNCIONA', style: monoLabel()),
          const SizedBox(height: 6),
          Text(
            'Tres pasos, y vos decidís',
            style: h3(color: RamasColors.ink, size: 24),
          ),
          const SizedBox(height: 16),
          for (final (i, (icon, title, text)) in _steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: RamasColors.violetSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, color: RamasColors.violet, size: 22),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${i + 1}. $title',
                          style: sans(16, w: FontWeight.w700, ls: -.02),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          text,
                          style: sans(
                            14,
                            color: RamasColors.inkSoft,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          // El nombre viene de las ramas de Git; aquí se cuenta sin jerga.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: RamasColors.violetSoft,
              borderRadius: BorderRadius.circular(RamasRadius.s),
            ),
            child: RichNote(
              '**¿Por qué "ramas"?** Cada plan es una rama de tu plata: la probás aparte, '
              'sin tocar lo que tenés. Si te convence, la activás.',
              style: sans(14, height: 1.45),
            ),
          ),
          const SizedBox(height: 14),
          RamasButton('Entendido', onPressed: () => Navigator.pop(c)),
        ],
      ),
    ),
  ),
);
