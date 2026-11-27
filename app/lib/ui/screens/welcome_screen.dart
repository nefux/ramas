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
    final sheet = _iv(.5, 1);
    return Scaffold(
      backgroundColor: RamasColors.violet,
      body: Column(
        children: [
          // Arriba violeta: marca y promesa.
          Expanded(
            child: Stack(
              children: [
                Positioned(
                  right: -50,
                  bottom: -90,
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
                  bottom: false,
                  child: LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(30, 30, 30, 26),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: box.maxHeight - 56,
                        ),
                        child: IntrinsicHeight(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FadeTransition(
                                opacity: logo,
                                child: const Row(
                                  children: [
                                    RamasLogo(size: 46),
                                    SizedBox(width: 12),
                                    // Ramas es una función pensada para vivir dentro de belo.
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.centerRight,
                                        child: Pill('para belo'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Spacer(),
                              _in(
                                .3,
                                .65,
                                Text.rich(
                                  TextSpan(
                                    style: h3(size: 44),
                                    children: const [
                                      TextSpan(text: 'Probá tu plan\n'),
                                      TextSpan(
                                        text: 'antes de usar tu plata.',
                                        style: TextStyle(
                                          color: RamasColors.lime,
                                        ),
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
                                  'Contale a tu agente cómo cuidar tu plata. Antes de empezar, '
                                  'mirá qué habría pasado. Vos decidís cada movimiento.',
                                  style: sans(
                                    17,
                                    color: RamasColors.cream,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Abajo crema: las acciones (como el resto de la app).
          SlideTransition(
            position: Tween(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(sheet),
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: RamasColors.cream,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(RamasRadius.m),
                ),
              ),
              padding: EdgeInsets.fromLTRB(
                22,
                22,
                22,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RamasButton(
                    'Probar con cuenta de ejemplo',
                    onPressed: () => context.go('/inicio'),
                  ),
                  const SizedBox(height: 8),
                  RamasButton(
                    'Cómo funciona',
                    kind: RamasButtonKind.soft,
                    onPressed: () => showHowItWorks(context),
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    // P1: conexión real con el MCP de belo.
                    onPressed: null,
                    child: Text(
                      'Conectar mi belo · pronto',
                      style: sans(
                        14,
                        w: FontWeight.w600,
                        color: RamasColors.inkSoft,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
