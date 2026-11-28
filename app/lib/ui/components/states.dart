import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/app_error.dart';
import '../../state/providers.dart';

class EmptyState extends StatelessWidget {
  const EmptyState(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: sans(14, color: RamasColors.inkSoft),
      ),
    ),
  );
}

/// Qué pasó, en simple, y qué se puede hacer: reintentar o, si no hay conexión,
/// seguir con la cuenta de ejemplo del teléfono.
class ErrorState extends ConsumerWidget {
  const ErrorState({super.key, this.error, required this.onRetry});
  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = AppError.from(error ?? const AppError(''));
    final message = e.message.isEmpty ? 'No pudimos cargar esto.' : e.message;
    final canGoLocal = e.isConnection && ref.watch(dataSourceProvider).isApi;
    final icon = switch (e.kind) {
      AppErrorKind.offline => Icons.wifi_off_rounded,
      AppErrorKind.timeout => Icons.hourglass_bottom_rounded,
      AppErrorKind.session => Icons.lock_clock_outlined,
      _ => Icons.error_outline_rounded,
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  color: RamasColors.card,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: RamasColors.inkSoft, size: 26),
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: sans(15, w: FontWeight.w600, height: 1.4),
              ),
              const SizedBox(height: 4),
              Text(
                'Tu plata no se movió.',
                textAlign: TextAlign.center,
                style: sans(13, color: RamasColors.inkSoft),
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Reintentar'),
              ),
              if (canGoLocal)
                TextButton(
                  onPressed: () =>
                      ref.read(dataSourceProvider.notifier).useLocal(message),
                  child: Text(
                    'Seguir con la cuenta de ejemplo',
                    style: sans(
                      13.5,
                      w: FontWeight.w600,
                      color: RamasColors.violet,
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

/// Resuelve un AsyncValue en cargando / error / datos.
extension AsyncUi<T> on AsyncValue<T> {
  Widget ui(
    Widget Function(T) data, {
    required VoidCallback retry,
    Widget loading = const Skeleton(),
  }) => when(
    data: data,
    loading: () => loading,
    error: (e, _) => ErrorState(error: e, onRetry: retry),
  );
}

/// Late suave mientras carga (respeta "reducir movimiento").
class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.child});
  final Widget child;
  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween<double>(begin: .45, end: 1).animate(_c),
    child: widget.child,
  );
}

/// Un bloque de "cargando". [onViolet] para la cabecera violeta.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.onViolet = false,
    this.radius = RamasRadius.s,
  });
  final double? width;
  final double height;
  final bool onViolet;
  final double radius;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Cargando',
    child: Pulse(
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: onViolet
              ? RamasColors.cream.withValues(alpha: .18)
              : RamasColors.card,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    ),
  );
}

/// Bloques crema que laten mientras carga (en vez de un spinner).
/// [rows]: (fracción del ancho, alto) de cada bloque.
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.rows = _list});

  static const _list = [(.5, 14.0), (1.0, 64.0), (1.0, 64.0), (.8, 64.0)];

  /// Lista de movimientos (Historial).
  static const history = [
    (.3, 12.0),
    (1.0, 58.0),
    (1.0, 58.0),
    (.3, 12.0),
    (1.0, 58.0),
    (1.0, 58.0),
  ];

  /// Propuesta: líneas, explicación y botones.
  static const proposal = [
    (1.0, 64.0),
    (1.0, 64.0),
    (.9, 40.0),
    (1.0, 52.0),
    (1.0, 52.0),
  ];

  /// Resultado de un plan: leyenda, gráfica y barras.
  static const chart = [(.4, 14.0), (.7, 14.0), (1.0, 200.0), (1.0, 120.0)];

  final List<(double, double)> rows;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Cargando',
    child: Pulse(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          for (final (w, h) in rows)
            FractionallySizedBox(
              widthFactor: w,
              child: Container(
                height: h,
                decoration: BoxDecoration(
                  color: RamasColors.card,
                  borderRadius: BorderRadius.circular(RamasRadius.s),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Barra de aviso abajo. [error] la pinta en coral con ícono.
void showNotice(
  ScaffoldMessengerState messenger,
  String message, {
  bool error = false,
  SnackBarAction? action,
}) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      backgroundColor: error ? RamasColors.coralDeep : null,
      action: action,
      content: Row(
        spacing: 10,
        children: [
          if (error)
            const Icon(Icons.error_outline_rounded, color: Colors.white),
          Expanded(child: Text(message)),
        ],
      ),
    ),
  );

/// Franja arriba cuando el backend no respondió y se usa la cuenta local.
class OfflineBanner extends ConsumerStatefulWidget {
  const OfflineBanner({super.key});
  @override
  ConsumerState<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends ConsumerState<OfflineBanner> {
  bool _busy = false;

  Future<void> _retry() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final s = await ref.read(dataSourceProvider.notifier).connect();
    if (!mounted) return;
    setState(() => _busy = false);
    showNotice(
      messenger,
      s.isApi
          ? 'Listo: conectado. Ya ves tu cuenta del servidor.'
          : 'Seguimos sin conexión. Usá la cuenta de ejemplo mientras tanto.',
      error: !s.isApi,
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    color: RamasColors.amber,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
        child: Row(
          spacing: 8,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 18,
              color: RamasColors.ink,
            ),
            Expanded(
              child: Text(
                'Sin conexión: estás viendo una cuenta de ejemplo en este teléfono.',
                style: sans(12.5, w: FontWeight.w600, height: 1.3),
              ),
            ),
            _busy
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: RamasColors.ink,
                      ),
                    ),
                  )
                : TextButton(
                    onPressed: _retry,
                    style: TextButton.styleFrom(
                      foregroundColor: RamasColors.ink,
                    ),
                    child: Text(
                      'Reintentar',
                      style: sans(13, w: FontWeight.w700),
                    ),
                  ),
          ],
        ),
      ),
    ),
  );
}
