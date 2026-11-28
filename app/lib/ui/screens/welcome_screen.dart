import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../state/auth.dart';
import '../../state/providers.dart';
import '../components/brand.dart';
import '../components/onboarding.dart';
import '../components/motion.dart';
import '../components/ramas_button.dart';
import '../components/states.dart';

/// Bienvenida animada: el logo se dibuja (continúa el splash) y entra el texto.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});
  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeState();
}

class _WelcomeState extends ConsumerState<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this);
  bool _connecting = false;

  /// Abre sesión y prueba el backend; si no responde, entra igual con la cuenta local.
  Future<void> _start() async {
    if (_connecting) return;
    setState(() => _connecting = true);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final s = await ref.read(dataSourceProvider.notifier).connect();
    if (!mounted) return;
    setState(() => _connecting = false);
    router.go('/inicio');
    if (s.isFallback) {
      showNotice(
        messenger,
        '${s.fallbackReason} Mientras tanto, usás una cuenta de ejemplo en este teléfono.',
        error: true,
      );
    }
  }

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

  Widget _link(String text, VoidCallback? onTap) => TextButton(
    onPressed: onTap,
    child: Text(
      text,
      style: sans(
        14,
        w: FontWeight.w600,
        color: onTap == null
            ? RamasColors.onViolet.withValues(alpha: .6)
            : RamasColors.cream,
      ),
    ),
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
    final wide = !context.windowSize.isCompact;
    final session = ref.watch(sessionProvider);
    final loadingSession = session.isLoading && !session.hasValue;
    final user = session.value;
    final decoSize = wide ? 620.0 : 320.0;
    return Scaffold(
      backgroundColor: RamasColors.violet,
      body: Column(
        children: [
          // Arriba violeta: marca y promesa.
          Expanded(
            child: Stack(
              children: [
                // En teléfono, arriba a la derecha: abajo quedaba detrás de
                // los botones y ensuciaba el texto.
                Positioned(
                  right: wide ? -decoSize * .12 : -120,
                  top: wide ? null : 70,
                  bottom: wide ? -decoSize * .2 : null,
                  child: Opacity(
                    opacity: .16,
                    child: AnimatedBuilder(
                      animation: deco,
                      builder: (_, _) => CustomPaint(
                        size: Size.square(decoSize),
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
                      // En pantallas anchas, una columna de lectura centrada.
                      padding: EdgeInsets.fromLTRB(
                        wide ? ((box.maxWidth - 560) / 2).clamp(40, 2000) : 30,
                        wide ? 48 : 30,
                        wide ? ((box.maxWidth - 560) / 2).clamp(40, 2000) : 30,
                        wide ? 40 : 26,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: box.maxHeight - (wide ? 88 : 56),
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
                                    style: h3(size: wide ? 60 : 44),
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
                              const SizedBox(height: 28),
                              // Con sesión: seguir. Sin sesión: crear cuenta o
                              // entrar; probar sin cuenta queda como atajo.
                              _in(
                                .55,
                                .9,
                                loadingSession
                                    ? const SkeletonBox(
                                        height: 52,
                                        onViolet: true,
                                        radius: 99,
                                      )
                                    : user != null
                                    ? RamasButton(
                                        'Seguir como ${user.handle}',
                                        kind: RamasButtonKind.onViolet,
                                        loading: _connecting,
                                        onPressed: _start,
                                      )
                                    : RamasButton(
                                        'Crear cuenta',
                                        kind: RamasButtonKind.onViolet,
                                        onPressed: () =>
                                            context.push('/registro'),
                                      ),
                              ),
                              const SizedBox(height: 10),
                              _in(
                                .65,
                                1,
                                loadingSession
                                    ? const SizedBox(height: 52)
                                    : user != null
                                    ? RamasButton(
                                        'Cómo funciona',
                                        kind: RamasButtonKind.outline,
                                        onPressed: () =>
                                            showOnboarding(context, ref),
                                      )
                                    : RamasButton(
                                        'Iniciar sesión',
                                        kind: RamasButtonKind.outline,
                                        onPressed: () => context.push('/login'),
                                      ),
                              ),
                              const SizedBox(height: 6),
                              _in(
                                .75,
                                1,
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (user == null)
                                      _connecting
                                          ? const Padding(
                                              padding: EdgeInsets.all(12),
                                              child: SizedBox.square(
                                                dimension: 18,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: RamasColors.cream,
                                                    ),
                                              ),
                                            )
                                          : _link(
                                              'Probar con cuenta de ejemplo',
                                              _start,
                                            ),
                                    if (user == null)
                                      _link(
                                        'Cómo funciona',
                                        () => showOnboarding(context, ref),
                                      ),
                                    _link(
                                      'Conectar mi belo',
                                      () => context.push('/belo'),
                                    ),
                                  ],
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
        ],
      ),
    );
  }
}
