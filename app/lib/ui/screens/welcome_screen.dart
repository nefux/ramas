import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../components/brand.dart';
import '../components/how_it_works.dart';
import '../components/motion.dart';
import '../components/ramas_button.dart';

/// Bienvenida animada: el logo se dibuja (continúa el splash) y entra el texto.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});
  @override
  State<WelcomeScreen> createState() => _WelcomeState();
}

class _WelcomeState extends State<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c.duration = motion(context, 1800);
    if (!_c.isAnimating && _c.value == 0) _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Animation<double> _iv(double a, double b) => CurvedAnimation(
    parent: _c,
    curve: Interval(a, b, curve: Curves.easeOutCubic),
  );

  Widget _in(double a, double b, Widget child) {
    final t = _iv(a, b);
    return FadeTransition(
      opacity: t,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, .25),
          end: Offset.zero,
        ).animate(t),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final logo = _iv(0, .45), deco = _iv(.2, 1);
    return Scaffold(
      backgroundColor: RamasColors.violet,
      body: Stack(
        children: [
          Positioned(
            right: -50,
            bottom: -60,
            child: Opacity(
              opacity: .16,
              child: AnimatedBuilder(
                animation: deco,
                builder: (_, _) => CustomPaint(
                  size: const Size.square(320),
                  painter: LogoPainter(
                    Colors.transparent,
                    RamasColors.lime,
                    progress: .5 + deco.value / 2,
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                padding: const EdgeInsets.all(30),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight - 60),
                  child: IntrinsicHeight(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedBuilder(
                          animation: logo,
                          builder: (_, _) => Opacity(
                            opacity: logo.value,
                            child: Row(
                              children: [
                                CustomPaint(
                                  size: const Size.square(46),
                                  painter: LogoPainter(
                                    RamasColors.cream,
                                    RamasColors.lime,
                                    // El splash ya lo dibujó: aquí solo aparece.
                                    progress: 1,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  'ramas',
                                  style: sans(
                                    28,
                                    w: FontWeight.w800,
                                    ls: -.045,
                                    color: RamasColors.cream,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        _in(
                          .3,
                          .65,
                          Text.rich(
                            TextSpan(
                              style: h3(size: 46),
                              children: const [
                                TextSpan(text: 'Prueba tu plan\n'),
                                TextSpan(
                                  text: 'antes de usar tu plata.',
                                  style: TextStyle(color: RamasColors.lime),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _in(
                          .45,
                          .8,
                          Text(
                            'Cuéntale a tu agente cómo cuidar tu plata. Antes de empezar, '
                            'mira qué habría pasado. Tú decides cada movimiento.',
                            style: sans(
                              17,
                              color: RamasColors.cream,
                              height: 1.5,
                            ),
                          ),
                        ),
                        const SizedBox(height: 28),
                        _in(
                          .6,
                          1,
                          RamasButton(
                            'Probar con cuenta de ejemplo',
                            kind: RamasButtonKind.onViolet,
                            onPressed: () => context.go('/inicio'),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _in(
                          .7,
                          1,
                          RamasButton(
                            'Cómo funciona',
                            kind: RamasButtonKind.outline,
                            onPressed: () => showHowItWorks(context),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
