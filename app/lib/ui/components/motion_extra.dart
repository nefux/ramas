import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// Transición entre pantallas: la nueva entra desde la derecha con fundido y la
/// anterior se corre un poco hacia la izquierda. Sobre el violeta no hay destellos.
class RamasPageTransitions extends PageTransitionsBuilder {
  const RamasPageTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final enter = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final leave = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return SlideTransition(
      position: Tween(
        begin: Offset.zero,
        end: const Offset(-.06, 0),
      ).animate(leave),
      child: SlideTransition(
        position: Tween(
          begin: const Offset(.1, 0),
          end: Offset.zero,
        ).animate(enter),
        child: FadeTransition(opacity: enter, child: child),
      ),
    );
  }
}

/// Se achica un poco al apretar (respuesta táctil, como en iOS).
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;
  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;
  void _set(bool v) {
    if (widget.enabled && _down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _set(true),
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(
      scale: _down ? .96 : 1,
      duration: Duration(milliseconds: _down ? 90 : 160),
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

/// Monto que se puede ocultar con un desenfoque. Lo que se desenfoca es un número
/// falso del mismo largo (todos 8): ni la captura deja adivinar el valor real.
class Masked extends StatelessWidget {
  const Masked({
    super.key,
    required this.hidden,
    required this.text,
    required this.style,
    required this.child,
  });
  final bool hidden;

  /// El monto como texto, para armar el falso del mismo largo.
  final String text;
  final TextStyle style;

  /// Lo que se ve cuando no está oculto (puede ser animado, como CountUp).
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 260),
    switchInCurve: Curves.easeOut,
    switchOutCurve: Curves.easeIn,
    layoutBuilder: (cur, prev) =>
        Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
    child: hidden
        ? Semantics(
            key: const ValueKey('oculto'),
            label: 'Monto oculto',
            excludeSemantics: true,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: (style.fontSize ?? 16) / 5,
                sigmaY: (style.fontSize ?? 16) / 5,
                tileMode: TileMode.decal,
              ),
              child: Text(text.replaceAll(RegExp(r'\d'), '8'), style: style),
            ),
          )
        : KeyedSubtree(key: const ValueKey('visible'), child: child),
  );
}
