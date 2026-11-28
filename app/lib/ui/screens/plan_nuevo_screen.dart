import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/layout.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/option_row.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import 'plan_opciones_screen.dart' show planKinds;

/// Los 4 ejemplos que entiende el intérprete de respaldo.
const planExamples = [
  'Guardar el 30 % de lo que cobro en dólares',
  'Poner a rendir lo que no use en 7 días',
  'Pasar a pesos si el dólar baja de 1.250',
  r'Guardar US$50 cada vez que me paguen',
];
const _max = 280;

class PlanNuevoScreen extends StatefulWidget {
  const PlanNuevoScreen({super.key});
  @override
  State<PlanNuevoScreen> createState() => _State();
}

class _State extends State<PlanNuevoScreen> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RamasScaffold(
    back: true,
    wide: true,
    aside: const PlanStepsAside(0), // escritorio: en qué paso estás
    header: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        const Pill('Paso 1 de 3 · Tu plan'),
        Text('¿Cómo querés cuidar tu plata?', style: h3()),
        Text(
          'Escribilo con tus palabras o elegí un tipo de plan. Después te mostramos qué habría pasado.',
          style: sans(13.5, color: RamasColors.onViolet),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: _c,
      builder: (context, _) => ListView(
        children: [
          // Escritorio: escribir a la izquierda, tipos de plan a la derecha.
          AdaptiveColumns(
            breakpoint: 760,
            primaryFlex: 1,
            secondaryFlex: 1,
            primary: [
              Text('CONTALO CON TUS PALABRAS', style: monoLabel()),
              const SizedBox(height: 8),
              TextField(
                controller: _c,
                maxLines: 4,
                maxLength: _max,
                buildCounter:
                    (
                      _, {
                      required currentLength,
                      required isFocused,
                      maxLength,
                    }) => Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '$currentLength / $maxLength',
                        style: monoLabel(),
                      ),
                    ),
                style: sans(16),
                decoration: InputDecoration(
                  hintText: 'Ej.: guardar el 30 % de lo que cobro en dólares',
                  hintStyle: sans(16, color: RamasColors.inkSoft),
                  filled: true,
                  fillColor: RamasColors.card,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(RamasRadius.s),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in planExamples)
                    ActionChip(
                      label: Text(e),
                      onPressed: () => _c.text = e,
                      shape: const StadiumBorder(),
                      side: BorderSide.none,
                      backgroundColor: RamasColors.card,
                      labelStyle: sans(12.5, w: FontWeight.w600),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              RamasButton(
                'Entender mi plan',
                onPressed: _c.text.trim().isEmpty
                    ? null
                    : () => context.push(
                        '/plan/entendido',
                        extra: _c.text.trim(),
                      ),
              ),
              const SizedBox(height: 8),
              Text(
                _c.text.trim().isEmpty
                    ? 'Escribí tu plan o tocá un ejemplo para continuar.'
                    : 'Primero te mostramos cómo lo entendimos.',
                textAlign: TextAlign.center,
                style: sans(12.5, color: RamasColors.inkSoft),
              ),
              const SizedBox(height: 22),
            ],
            secondary: [
              Text('O ELEGÍ UN TIPO DE PLAN', style: monoLabel()),
              const SizedBox(height: 8),
              for (final (icon, title, rule) in planKinds)
                OptionRow(
                  icon,
                  title,
                  rule.when,
                  onTap: () => context.push(
                    '/plan/rama',
                    extra: (rule, title, 'personalizado'),
                  ),
                ),
              const SizedBox(height: 16),
            ],
          ),
        ],
      ),
    ),
  );
}
