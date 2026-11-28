import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/layout.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../../state/seen.dart';
import 'brand.dart';
import 'ramas_button.dart';

/// Los pasos del tutorial: el modelo mental, no cada botón (eso lo cuentan los
/// tips en contexto). Cortos a propósito: 4 pasos, una idea por paso.
const _steps = [
  (
    Icons.auto_awesome_rounded,
    'Tu agente cuida tu plata',
    'Le contás con tus palabras qué querés, por ejemplo: '
        '**"guardar el 30 % de cada cobro en dólares"**.',
  ),
  (
    Icons.insights_rounded,
    'Probalo antes de usar tu plata',
    'Te mostramos qué habría pasado con tus **últimos 6 meses**. '
        'Probar no mueve plata.',
  ),
  (
    Icons.verified_user_rounded,
    'Nada se mueve sin tu OK',
    'Cuando llega un cobro o cambia el dólar, tu agente te propone algo. '
        'Vos elegís **Aprobar** o **Ahora no**. Si no respondés, vence y no pasa nada.',
  ),
  (
    Icons.call_split_rounded,
    'Cada plan es una rama',
    'Podés crear **variantes** de un plan, compararlas y quedarte con la que te convenza.',
  ),
];

/// Tutorial de bienvenida. En teléfono, hoja desde abajo; en tablet y escritorio,
/// diálogo centrado. Se puede saltar en cualquier momento.
Future<void> showOnboarding(BuildContext context, WidgetRef ref) async {
  final demo = ref.read(isDemoProvider);
  final wide = !context.windowSize.isCompact;
  if (wide) {
    await showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: RamasColors.cream,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RamasRadius.m),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 28, 28, 20),
            child: _Onboarding(demo: demo),
          ),
        ),
      ),
    );
  } else {
    await showModalBottomSheet<void>(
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
          child: _Onboarding(demo: demo),
        ),
      ),
    );
  }
  // Cerrado de cualquier forma (Empezar, Saltar, tocar afuera): ya lo vio.
  await ref.read(seenProvider.notifier).mark(Seen.onboarding);
}

class _Onboarding extends StatefulWidget {
  const _Onboarding({required this.demo});

  /// Cuenta de ejemplo: el último paso cuenta que existe el simulador.
  final bool demo;
  @override
  State<_Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<_Onboarding> {
  int _i = 0;
  bool _forward = true;

  bool get _last => _i == _steps.length - 1;

  void _go(int i) {
    if (i < 0 || i >= _steps.length) return;
    setState(() {
      _forward = i > _i;
      _i = i;
    });
  }

  void _next() => _last ? Navigator.pop(context) : _go(_i + 1);

  @override
  Widget build(BuildContext context) {
    final (icon, title, base) = _steps[_i];
    final text = _last && widget.demo
        ? '$base En esta cuenta de ejemplo, con **Simular** probás un cobro o un cambio del dólar.'
        : base;
    final dur = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    // Flechas del teclado en escritorio; deslizar en teléfono.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(_i + 1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(_i - 1),
      },
      child: Focus(
        autofocus: true,
        child: GestureDetector(
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v < -200) _go(_i + 1);
            if (v > 200) _go(_i - 1);
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'CÓMO FUNCIONA · ${_i + 1} DE ${_steps.length}',
                    style: monoLabel(),
                  ),
                  const Spacer(),
                  if (!_last)
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        'Saltar',
                        style: sans(
                          14,
                          w: FontWeight.w600,
                          color: RamasColors.inkSoft,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              AnimatedSize(
                duration: dur,
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: dur,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(
                        begin: Offset(
                          child.key == ValueKey(_i)
                              ? (_forward ? .08 : -.08)
                              : 0,
                          0,
                        ),
                        end: Offset.zero,
                      ).animate(a),
                      child: child,
                    ),
                  ),
                  child: Semantics(
                    key: ValueKey(_i),
                    liveRegion: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          height: 132,
                          decoration: BoxDecoration(
                            color: RamasColors.violet,
                            borderRadius: BorderRadius.circular(RamasRadius.s),
                          ),
                          child: Icon(icon, size: 56, color: RamasColors.lime),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          title,
                          style: h3(color: RamasColors.ink, size: 26),
                        ),
                        const SizedBox(height: 8),
                        RichNote(
                          text,
                          style: sans(
                            15.5,
                            color: RamasColors.inkSoft,
                            height: 1.45,
                          ),
                          bold: RamasColors.ink,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              // Puntos: también se tocan para saltar a un paso.
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var k = 0; k < _steps.length; k++)
                    Semantics(
                      button: true,
                      selected: k == _i,
                      label: 'Paso ${k + 1}',
                      child: GestureDetector(
                        onTap: () => _go(k),
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: AnimatedContainer(
                            duration: dur,
                            margin: const EdgeInsets.all(4),
                            width: k == _i ? 22 : 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: k == _i
                                  ? RamasColors.violet
                                  : RamasColors.border,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                spacing: 8,
                children: [
                  if (_i > 0)
                    Expanded(
                      child: RamasButton(
                        'Atrás',
                        kind: RamasButtonKind.soft,
                        onPressed: () => _go(_i - 1),
                      ),
                    ),
                  Expanded(
                    flex: 2,
                    child: RamasButton(
                      _last ? 'Empezar' : 'Siguiente',
                      onPressed: _next,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ayuda en contexto: aparece una vez, dentro del contenido (no tapa nada) y
/// se cierra con "Entendido". Funciona igual en cualquier tamaño de pantalla.
class TipCard extends ConsumerWidget {
  const TipCard(
    this.id,
    this.text, {
    super.key,
    this.icon = Icons.lightbulb_outline_rounded,
  });
  final String id;

  /// Admite **negrita**.
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seen = ref.watch(seenProvider);
    // Mientras carga no se muestra (evita que aparezca y desaparezca).
    final show = seen.hasValue && !seen.requireValue.contains(id);
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      alignment: Alignment.topCenter,
      child: !show
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 6, 6),
                decoration: BoxDecoration(
                  color: RamasColors.violetSoft,
                  borderRadius: BorderRadius.circular(RamasRadius.s),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            icon,
                            color: RamasColors.violet,
                            size: 20,
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: RichNote(
                              text,
                              style: sans(14, height: 1.45),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () =>
                            ref.read(seenProvider.notifier).mark(id),
                        child: Text(
                          'Entendido',
                          style: sans(
                            13.5,
                            w: FontWeight.w700,
                            color: RamasColors.violet,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
