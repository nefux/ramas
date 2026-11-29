import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/layout.dart';
import '../../core/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import 'agent_sheet.dart';

/// Rutas donde la burbuja no aparece (bienvenida y cuentas: todavía no hay app).
const _hiddenOn = {'/', '/login', '/registro'};

/// Pestañas con barra de navegación abajo (en teléfono la burbuja va encima).
const _tabs = {'/inicio', '/planes', '/aprobar', '/historial'};

/// Qué pantalla está viendo, para que el asistente responda con contexto.
String _screenContext(String path) => switch (path) {
  '/inicio' => 'Inicio',
  '/planes' => 'Planes',
  '/aprobar' => 'Aprobar',
  '/historial' => 'Historial',
  '/plan/nuevo' => 'Crear plan',
  '/plan/entendido' => 'Así lo entendimos',
  '/plan/rama' => 'Ajustar números del plan',
  '/plan/resultado' => 'Resultado de la simulación',
  '/plan/objetivo' => 'Armar por objetivo',
  '/plan/sugeridos' => 'Planes sugeridos',
  '/belo' => 'Conectar belo',
  '/empezar' => 'Primeros pasos',
  _ when path.startsWith('/aprobar/') => 'Detalle de una propuesta',
  _ => 'Ramas',
};

/// Burbuja flotante del asistente IA, disponible en toda la app.
///
/// Va sobre el Navigator (en `MaterialApp.builder`), así que abre el chat con
/// el contexto del navegador. Se ubica sobre la barra de navegación y sobre la
/// acción principal de cada pantalla, y se esconde con el teclado abierto.
class AgentBubble extends ConsumerWidget {
  const AgentBubble({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sheetOpen = ref.watch(agentSheetOpenProvider);
    return ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) {
        final path = router.routerDelegate.currentConfiguration.uri.path;
        final mq = MediaQuery.of(context);
        if (sheetOpen || _hiddenOn.contains(path) || mq.viewInsets.bottom > 0) {
          return const SizedBox.shrink();
        }
      final compact = WindowSize.of(mq.size.width).isCompact;
      final inTabs = _tabs.contains(path);

      void openChat() {
        final ctx = router.routerDelegate.navigatorKey.currentContext;
        if (ctx == null) return;
        showAgentSheet(ctx, ref, screenContext: _screenContext(path));
      }

      // Teléfono fuera de pestañas: pill compacto en la franja violeta superior
      // (a la izquierda del logo) para no tapar nunca sliders, cifras ni el CTA.
      if (compact && !inTabs) {
        return Positioned(
          right: 114,
          top: mq.padding.top + 8,
          child: _Bubble(
            compact: false,
            mini: true,
            onTap: openChat,
          ),
        );
      }

      // Escritorio fuera de pestañas: alineado a la izquierda en la barra
      // inferior de la tarjeta crema, frente al CTA principal, sin tapar contenido.
      if (!compact && !inTabs) {
        final pane = (mq.size.width * .3).clamp(340.0, 440.0);
        return Positioned(
          left: pane + 28,
          bottom: mq.padding.bottom + 30,
          child: _Bubble(
            compact: false,
            mini: mq.size.width < 1180,
            onTap: openChat,
          ),
        );
      }

        // Pestañas: abajo a la derecha (sobre NavigationBar en teléfono).
        return Positioned(
          right: compact ? 14 : 32,
          bottom: mq.padding.bottom + (compact ? 78.0 : 28.0),
          child: _Bubble(
            compact: compact,
            onTap: openChat,
          ),
        );
      },
    );
  }
}

class _Bubble extends StatefulWidget {
  const _Bubble({
    required this.compact,
    required this.onTap,
    this.mini = false,
  });
  final bool compact;
  final bool mini;
  final VoidCallback onTap;
  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: 'Preguntarle a mi agente',
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reduce ? 1 : .6, end: 1),
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutBack,
        builder: (_, t, child) => Transform.scale(scale: t, child: child),
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: AnimatedScale(
            scale: _hover ? 1.05 : 1,
            duration: const Duration(milliseconds: 150),
            child: Material(
              key: const ValueKey('agent-bubble'),
              color: RamasColors.violet,
              elevation: 8,
              shadowColor: RamasColors.violet.withValues(alpha: .45),
              shape: widget.compact
                  ? const CircleBorder(
                      side: BorderSide(color: RamasColors.lime, width: 2),
                    )
                  : StadiumBorder(
                      side: BorderSide(
                        color: RamasColors.lime,
                        width: widget.mini ? 1.5 : 2,
                      ),
                    ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: widget.onTap,
                child: Padding(
                  padding: widget.compact
                      ? const EdgeInsets.all(11)
                      : widget.mini
                      ? const EdgeInsets.fromLTRB(10, 6, 12, 6)
                      : const EdgeInsets.fromLTRB(16, 13, 20, 13),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: widget.mini ? 5 : 10,
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        color: RamasColors.lime,
                        size: widget.mini ? 16 : (widget.compact ? 22 : 24),
                      ),
                      if (!widget.compact)
                        Text(
                          widget.mini ? 'IA' : 'Preguntale a tu IA',
                          style: sans(
                            widget.mini ? 13 : 15,
                            w: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
