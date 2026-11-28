import 'package:flutter/material.dart';

import '../../core/money.dart';

/// Duración que respeta "reducir movimiento" del sistema.
Duration motion(BuildContext c, int ms) => MediaQuery.disableAnimationsOf(c)
    ? Duration.zero
    : Duration(milliseconds: ms);

/// Entra con fade + subida; [i] escalona varios elementos.
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({super.key, required this.child, this.i = 0});
  final Widget child;
  final int i;

  @override
  Widget build(BuildContext context) {
    final delay = 60 * i.clamp(0, 8), total = 380 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motion(context, total),
      curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: c),
      ),
      child: child,
    );
  }
}

/// Cifra de dinero que cuenta hasta [value] (y desde el valor anterior si cambia).
class CountUp extends StatelessWidget {
  const CountUp(this.value, {super.key, this.signed = false, this.style});
  final num value;
  final bool signed;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final cents = value != value.roundToDouble();
    // Si no entra (panel angosto, letra grande), se achica en vez de cortarse.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.toDouble()),
        duration: motion(context, 900),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => Text(
          money(cents ? (v * 100).round() / 100 : v.round(), signed: signed),
          style: style,
        ),
      ),
    );
  }
}

/// Valor 0→1 al aparecer, para que las gráficas "crezcan".
class Grow extends StatelessWidget {
  const Grow({super.key, required this.builder, this.ms = 800});
  final Widget Function(double t) builder;
  final int ms;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: motion(context, ms),
    curve: Curves.easeOutCubic,
    builder: (_, t, _) => builder(t),
  );
}
