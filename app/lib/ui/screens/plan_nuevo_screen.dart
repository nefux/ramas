import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';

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
    aside: const PlanStepsAside(0), // escritorio: en qué paso estás
    header: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        const Pill('Paso 1 de 3 · Tu plan'),
        Text('¿Cómo querés cuidar tu plata?', style: h3()),
        Text(
          'Escribilo con tus palabras. Después te mostramos qué habría pasado.',
          style: sans(13.5, color: RamasColors.onViolet),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: _c,
      builder: (context, _) => ListView(
        children: [
          TextField(
            controller: _c,
            maxLines: 4,
            maxLength: _max,
            buildCounter:
                (_, {required currentLength, required isFocused, maxLength}) =>
                    Padding(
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
          const SizedBox(height: 10),
          Text('O ELEGÍ UN EJEMPLO', style: monoLabel()),
          const SizedBox(height: 8),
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
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => context.push('/plan/objetivo'),
              icon: const Icon(
                Icons.flag_outlined,
                size: 18,
                color: RamasColors.violet,
              ),
              label: Text(
                '¿No sabés qué regla? Armalo con tu objetivo',
                style: sans(
                  13.5,
                  w: FontWeight.w600,
                  color: RamasColors.violet,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          RamasButton(
            'Entender mi plan',
            onPressed: _c.text.trim().isEmpty
                ? null
                : () => context.push('/plan/entendido', extra: _c.text.trim()),
          ),
          const SizedBox(height: 8),
          Text(
            _c.text.trim().isEmpty
                ? 'Escribí o elegí un plan para continuar.'
                : 'Primero te mostramos cómo lo entendimos.',
            textAlign: TextAlign.center,
            style: sans(12.5, color: RamasColors.inkSoft),
          ),
          const SizedBox(height: 16),
        ],
      ),
    ),
  );
}
