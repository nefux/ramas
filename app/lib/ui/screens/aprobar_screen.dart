import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../components/brand.dart';
import '../components/demo_panel.dart';
import '../components/money_text.dart';
import '../components/motion.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

/// Aprueba o rechaza y avisa qué pasó (compartido por la lista y el detalle).
Future<void> decideProposal(
  BuildContext context,
  WidgetRef ref,
  Proposal p,
  bool ok,
) async {
  HapticFeedback.mediumImpact();
  final messenger = ScaffoldMessenger.of(context);
  await mutate(ref, (r) => ok ? r.approve(p.id) : r.reject(p.id));
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Listo: ${p.doneTitle[0].toLowerCase()}${p.doneTitle.substring(1)}.'
              : 'No se movió plata. Queda anotado en tu historial.',
        ),
      ),
    );
}

/// "Si dices Ahora no o no respondes en X h, tu plata no se mueve."
class NoMoveNote extends StatelessWidget {
  const NoMoveNote(this.p, {super.key});
  final Proposal p;
  @override
  Widget build(BuildContext context) => Row(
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
          style: sans(12.5, color: RamasColors.inkSoft, height: 1.4),
        ),
      ),
    ],
  );
}

/// Filas de la propuesta: qué se mueve y qué queda.
class ProposalLines extends StatelessWidget {
  const ProposalLines(this.p, {super.key});
  final Proposal p;
  @override
  Widget build(BuildContext context) => Column(
    spacing: 10,
    children: [
      for (final (label, sub, amount, main) in p.lines)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: RamasColors.card,
            borderRadius: BorderRadius.circular(RamasRadius.s),
            border: main
                ? Border.all(color: RamasColors.violet, width: 1.5)
                : null,
          ),
          child: Row(
            spacing: 12,
            children: [
              Icon(
                main
                    ? Icons.swap_horiz_rounded
                    : Icons.account_balance_wallet_outlined,
                color: main ? RamasColors.violet : RamasColors.ink,
                size: 22,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: sans(16, w: FontWeight.w600, ls: -.02)),
                    Text(sub, style: sans(12.5, color: RamasColors.inkSoft)),
                  ],
                ),
              ),
              MoneyText(
                amount,
                style: TextStyle(
                  color: main ? RamasColors.violet : RamasColors.ink,
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class AprobarScreen extends ConsumerStatefulWidget {
  const AprobarScreen({super.key});
  @override
  ConsumerState<AprobarScreen> createState() => _AprobarState();
}

class _AprobarState extends ConsumerState<AprobarScreen> {
  bool _busy = false; // evita aprobar dos veces con doble toque

  Future<void> _decide(Proposal p, bool ok) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await decideProposal(context, ref, p, ok);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
                  ? 'Tu agente propone esto:'
                  : 'Cuando pase algo, tu agente te pedirá OK aquí.',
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
                        ProposalLines(p),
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
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: RamasColors.violet,
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: () => context.push('/aprobar/${p.id}'),
                            icon: const Icon(
                              Icons.info_outline_rounded,
                              size: 18,
                            ),
                            label: Text(
                              'Ver detalle y cotización',
                              style: sans(
                                13.5,
                                w: FontWeight.w600,
                                color: RamasColors.violet,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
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
                        NoMoveNote(p),
                      ],
                    ),
            ),
            const SizedBox(height: 24),
            _DemoBox(highlight: p == null),
          ],
        ),
        retry: () => ref.invalidate(proposalsProvider),
      ),
    );
  }
}

/// Acceso al simulador (solo demo), separado de las acciones reales.
class _DemoBox extends ConsumerWidget {
  const _DemoBox({required this.highlight});
  final bool highlight;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Container(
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
          'Simula un cobro, un cambio del dólar o que pasen 7 días para ver cómo te pide OK tu agente.',
          style: sans(13.5, color: RamasColors.inkSoft, height: 1.4),
        ),
        const SizedBox(height: 10),
        RamasButton(
          'Abrir simulador',
          kind: highlight ? RamasButtonKind.primary : RamasButtonKind.soft,
          onPressed: () => showDemoPanel(context, ref),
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
