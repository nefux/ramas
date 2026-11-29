import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/plan_parser.dart' show planExamples;
import '../components/agent_sheet.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/option_row.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import 'plan_opciones_screen.dart' show planKinds;

export '../../data/plan_parser.dart' show planExamples;

const _max = 280;

class PlanNuevoScreen extends ConsumerStatefulWidget {
  const PlanNuevoScreen({super.key});
  @override
  ConsumerState<PlanNuevoScreen> createState() => _State();
}

class _State extends ConsumerState<PlanNuevoScreen> {
  final _c = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _open() {
    final text = _c.text.trim();
    if (text.isEmpty) return;
    context.push('/plan/entendido', extra: text);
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
    bottom: ListenableBuilder(
      listenable: _c,
      builder: (context, _) => RamasButton(
        'Entender mi plan',
        onPressed: _c.text.trim().isEmpty ? null : _open,
      ),
    ),
    body: ListenableBuilder(
      listenable: Listenable.merge([_c, _focus]),
      builder: (context, _) {
        final hasText = _c.text.trim().isNotEmpty;
        final focused = _focus.hasFocus;
        return ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            // Escritorio: escribir a la izquierda, tipos de plan a la derecha.
            AdaptiveColumns(
              breakpoint: 760,
              primaryFlex: 1,
              secondaryFlex: 1,
              primary: [
                Text('CONTALO CON TUS PALABRAS', style: monoLabel()),
                const SizedBox(height: 8),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(RamasRadius.s),
                    border: Border.all(
                      color: focused ? RamasColors.violet : RamasColors.border,
                      width: focused ? 2 : 1.5,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _c,
                        focusNode: _focus,
                        maxLines: 4,
                        minLines: 3,
                        maxLength: _max,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _open(),
                        buildCounter: (
                          _, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => null,
                        style: sans(15.5, height: 1.4),
                        decoration: InputDecoration(
                          hintText:
                              'Ej.: guardar el 30 % de lo que cobro en dólares',
                          hintStyle: sans(15.5, color: RamasColors.inkSoft),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.fromLTRB(
                            14,
                            14,
                            10,
                            10,
                          ),
                          suffixIcon: _c.text.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Limpiar texto',
                                  onPressed: _c.clear,
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: RamasColors.inkSoft,
                                  ),
                                )
                              : null,
                        ),
                      ),
                      const Divider(height: 1, color: RamasColors.border),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                        child: Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: Text(
                                hasText
                                    ? '${_c.text.length}/$_max · Enter para probar'
                                    : 'Usá un %, un monto en US\$ o días',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: sans(12, color: RamasColors.inkSoft),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => showAgentSheet(
                                context,
                                ref,
                                screenContext: 'Crear plan',
                                initialPrompt: hasText
                                    ? 'Quiero armar un plan así: ${_c.text.trim()}'
                                    : null,
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: RamasColors.violet,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                minimumSize: const Size(0, 32),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(
                                Icons.auto_awesome_rounded,
                                size: 15,
                              ),
                              label: Text(
                                'Preguntar al asistente',
                                style: sans(
                                  12.5,
                                  w: FontWeight.w700,
                                  color: RamasColors.violet,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text('EJEMPLOS RÁPIDOS', style: monoLabel()),
                const SizedBox(height: 8),
                _ExamplesGrid(
                  examples: planExamples,
                  selected: _c.text.trim(),
                  onSelect: (e) {
                    _c.text = e;
                    _c.selection = TextSelection.collapsed(offset: e.length);
                  },
                ),
                const SizedBox(height: 20),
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
        );
      },
    ),
  );
}

class _ExamplesGrid extends StatelessWidget {
  const _ExamplesGrid({
    required this.examples,
    required this.selected,
    required this.onSelect,
  });
  final List<String> examples;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final twoCols = box.maxWidth >= 420;
      if (!twoCols) {
        return Column(
          spacing: 8,
          children: [
            for (final e in examples)
              _ExampleCard(
                text: e,
                selected: e == selected,
                onTap: () => onSelect(e),
              ),
          ],
        );
      }
      final w = (box.maxWidth - 8) / 2;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final e in examples)
            SizedBox(
              width: w,
              child: _ExampleCard(
                text: e,
                selected: e == selected,
                onTap: () => onSelect(e),
              ),
            ),
        ],
      );
    },
  );
}

class _ExampleCard extends StatelessWidget {
  const _ExampleCard({
    required this.text,
    required this.selected,
    required this.onTap,
  });
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? RamasColors.violetSoft : RamasColors.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(
        color: selected ? RamasColors.violet : RamasColors.border,
        width: selected ? 1.5 : 1,
      ),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          spacing: 8,
          children: [
            Icon(
              Icons.north_west_rounded,
              size: 15,
              color: selected ? RamasColors.violet : RamasColors.inkSoft,
            ),
            Expanded(
              child: Text(
                text,
                style: sans(
                  13,
                  w: FontWeight.w600,
                  color: selected ? RamasColors.violet : RamasColors.ink,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
