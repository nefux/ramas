import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../components/brand.dart';
import '../components/money_text.dart';
import '../components/motion.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

class AprobarScreen extends ConsumerStatefulWidget {
  const AprobarScreen({super.key});
  @override
  ConsumerState<AprobarScreen> createState() => _AprobarState();
}

class _AprobarState extends ConsumerState<AprobarScreen> {
  bool _busy = false; // evita aprobar dos veces con doble toque

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide(Proposal p, bool ok) => _run(() async {
    HapticFeedback.mediumImpact();
    final messenger = ScaffoldMessenger.of(context);
    await mutate(ref, (r) => ok ? r.approve(p.id) : r.reject(p.id));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Listo: guardaste ${money(p.saved)} en dólares.'
                : 'No se movió plata. Queda anotado en tu historial.',
          ),
        ),
      );
  });

  @override
  Widget build(BuildContext context) {
    final ps = ref.watch(proposalsProvider);
    final list = ps.value ?? const <Proposal>[];
    final p = list.firstOrNull;
    final swap = motion(context, 300);
    return RamasScaffold(
      header: AnimatedSwitcher(
        duration: swap,
        layoutBuilder: (cur, prev) =>
            Stack(alignment: Alignment.topLeft, children: [...prev, ?cur]),
        child: Column(
          key: ValueKey(p?.id),
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                p != null
                    ? const Flexible(
                        child: Pill(
                          'Esperando tu OK',
                          bg: RamasColors.amber,
                          fg: RamasColors.ink,
                        ),
                      )
                    : const Pill('Al día'),
                if (list.length > 1) Pill('1 de ${list.length}'),
              ],
            ),
            Text(ps.hasValue ? (p?.title ?? 'Todo al día') : '', style: h3()),
            Text(
              p != null
                  ? 'Tu agente propone repartirlo así:'
                  : 'Cuando llegue un cobro, tu agente te pedirá OK aquí.',
              style: sans(13.5, color: RamasColors.onViolet),
            ),
          ],
        ),
      ),
      body: ps.ui(
        (_) => ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            AnimatedSwitcher(
              duration: swap,
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, .06),
                    end: Offset.zero,
                  ).animate(a),
                  child: c,
                ),
              ),
              child: p == null
                  ? const _Done(key: ValueKey('vacio'))
                  : Column(
                      key: ValueKey(p.id),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Item(
                          Icons.payments_outlined,
                          'Pasar a pesos',
                          'para tus gastos',
                          p.toPesos,
                          RamasColors.ink,
                        ),
                        const SizedBox(height: 10),
                        _Item(
                          Icons.savings_outlined,
                          'Guardar en dólares',
                          'lo que dice tu plan',
                          p.saved,
                          RamasColors.violet,
                        ),
                        const SizedBox(height: 14),
                        RichNote(
                          '**¿Por qué?** ${p.reason}',
                          style: sans(
                            13.5,
                            color: RamasColors.inkSoft,
                            height: 1.45,
                          ),
                          bold: RamasColors.ink,
                        ),
                        const SizedBox(height: 16),
                        RamasButton(
                          'Aprobar',
                          onPressed: _busy ? null : () => _decide(p, true),
                        ),
                        const SizedBox(height: 8),
                        RamasButton(
                          'Ahora no',
                          kind: RamasButtonKind.soft,
                          onPressed: _busy ? null : () => _decide(p, false),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          spacing: 6,
                          children: [
                            const Icon(
                              Icons.lock_outline_rounded,
                              size: 16,
                              color: RamasColors.inkSoft,
                            ),
                            Expanded(
                              child: Text(
                                'Si dices "Ahora no" o no respondes en '
                                '${p.expiresAt.difference(DateTime.now()).inHours} h, tu plata no se mueve.',
                                style: sans(
                                  12.5,
                                  color: RamasColors.inkSoft,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 24),
            _DemoBox(
              highlight: p == null,
              onSimulate: _busy
                  ? null
                  : () => _run(() => mutate(ref, (r) => r.simulateIncome(920))),
            ),
          ],
        ),
        retry: () => ref.invalidate(proposalsProvider),
      ),
    );
  }
}

/// Herramienta solo de demo (§4.4), separada de las acciones reales.
class _DemoBox extends StatelessWidget {
  const _DemoBox({required this.highlight, required this.onSimulate});
  final bool highlight;
  final VoidCallback? onSimulate;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(RamasRadius.s),
      border: Border.all(color: RamasColors.border, width: 1.5),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('MODO DEMO', style: monoLabel()),
        const SizedBox(height: 4),
        Text(
          'Simula que te llega un cobro de \$920 para ver cómo te pide OK tu agente.',
          style: sans(13.5, color: RamasColors.inkSoft, height: 1.4),
        ),
        const SizedBox(height: 10),
        RamasButton(
          'Simular un cobro',
          kind: highlight ? RamasButtonKind.primary : RamasButtonKind.soft,
          onPressed: onSimulate,
        ),
      ],
    ),
  );
}

class _Done extends StatelessWidget {
  const _Done({super.key});
  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SizedBox(height: 12),
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: motion(context, 600),
        curve: Curves.elasticOut,
        builder: (_, t, c) => Transform.scale(scale: t, child: c),
        child: Container(
          width: 72,
          height: 72,
          decoration: const BoxDecoration(
            color: RamasColors.greenSoft,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.check_rounded,
            size: 36,
            color: RamasColors.green,
          ),
        ),
      ),
      const EmptyState('Nada por aprobar. Te avisamos cuando llegue un cobro.'),
    ],
  );
}

class _Item extends StatelessWidget {
  const _Item(this.icon, this.label, this.sub, this.amount, this.color);
  final IconData icon;
  final String label, sub;
  final num amount;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(
      color: RamasColors.card,
      borderRadius: BorderRadius.circular(RamasRadius.s),
    ),
    child: Row(
      spacing: 12,
      children: [
        Icon(icon, color: color, size: 22),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: sans(16, w: FontWeight.w600, ls: -.02)),
              Text(sub, style: sans(12.5, color: RamasColors.inkSoft)),
            ],
          ),
        ),
        MoneyText(amount, style: TextStyle(color: color)),
      ],
    ),
  );
}
