import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout.dart';
import '../../core/theme/theme.dart';
import '../../core/router.dart';
import '../../data/app_error.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../core/money.dart';
import '../components/brand.dart';
import 'belo_screen.dart' show openExternal;
import '../components/desk.dart';
import '../components/demo_panel.dart';
import '../components/money_text.dart';
import '../components/onboarding.dart';
import '../../state/seen.dart';
import '../components/motion.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';
import 'plan_opciones_screen.dart' show showPlanChooser;

/// Aprueba o rechaza y avisa qué pasó (compartido por la lista, el detalle y el
/// historial). Si falla (venció, cambió el precio, sin conexión) lo explica y la
/// lista se actualiza sola. Devuelve true si salió bien.
Future<bool> decideProposal(
  BuildContext context,
  WidgetRef ref,
  Proposal p,
  bool ok,
) {
  HapticFeedback.mediumImpact();
  final seen = ref.read(seenProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  return mutate<void>(ref, (r) => ok ? r.approve(p.id) : r.reject(p.id))
      .then((_) {
        showNotice(
          messenger,
          ok
              ? 'Listo: ${p.doneTitle.isEmpty ? 'hecho' : '${p.doneTitle[0].toLowerCase()}${p.doneTitle.substring(1)}'}.'
              : 'No se movió plata. Queda anotado en tu historial.',
        );
        if (ok) seen.mark(Seen.stepAprobar); // primeros pasos
        return true;
      })
      .catchError((Object e) {
        final err = AppError.from(e);
        // belo: aprobar en su app (biometría/PIN), o volver a autorizar.
        final action = err.awaitingBelo && err.link != null
            ? SnackBarAction(
                label: 'Abrir belo',
                textColor: Colors.white,
                onPressed: () => openExternal(err.link!),
              )
            : err.status == 401 &&
                  ref.read(accountProvider).value?.isBelo == true
            ? SnackBarAction(
                label: 'Reconectar',
                textColor: Colors.white,
                onPressed: () => router.push('/belo'),
              )
            : null;
        showNotice(
          messenger,
          err.message,
          error: !err.awaitingBelo,
          action: action,
        );
        return false;
      });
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
          'Si decís "Ahora no" o no respondés en '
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
  /// Qué se está enviando (true = aprobar, false = ahora no); evita el doble toque.
  bool? _busy;

  /// Escritorio: la propuesta elegida en la lista del panel (null = la primera).
  String? _selected;

  Future<void> _decide(Proposal p, bool ok) async {
    if (_busy != null) return;
    setState(() => _busy = ok);
    try {
      await decideProposal(context, ref, p, ok);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ps = ref.watch(proposalsProvider);
    final list = ps.value ?? const <Proposal>[];
    final p =
        list.where((q) => q.id == _selected).firstOrNull ?? list.firstOrNull;
    final hidden = ref.watch(hideAmountsProvider);
    final swap = motion(context, 300);
    return RamasScaffold(
      wide: true,
      // Escritorio: lista de pendientes (maestro) a la izquierda, detalle a la derecha.
      aside: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSection(
            list.isEmpty ? 'PENDIENTES' : 'PENDIENTES · ${list.length}',
            child: list.isEmpty
                ? DeskCard(
                    child: Text(
                      ps.isLoading ? 'Buscando propuestas…' : 'Nada por aprobar. Cuando llegue un cobro o cambie el dólar, aparece acá.',
                      style: sans(
                        13.5,
                        color: RamasColors.onViolet,
                        height: 1.4,
                      ),
                    ),
                  )
                : Column(
                    spacing: 8,
                    children: [
                      for (final q in list)
                        DeskTile(
                          icon: Icons.swap_horiz_rounded,
                          title: q.action,
                          sub:
                              '${q.title} · vence en ${q.expiresAt.difference(DateTime.now()).inHours} h',
                          trailing: hidden ? '•••' : money(q.amount),
                          selected: q.id == p?.id,
                          onTap: () => setState(() => _selected = q.id),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 28),
          const DeskSection(
            'CÓMO DECIDE TU AGENTE',
            child: DeskKeyValues([
              ('Sin tu OK', 'No se mueve nada'),
              ('Si no respondés', 'Vence y todo queda igual'),
              ('Cotización', 'Fijada por 10 min'),
              ('Límite', 'El de tu plan'),
            ]),
          ),
        ],
      ),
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
                ps.isLoading && !ps.hasValue
                    ? const SkeletonBox(
                        width: 110,
                        height: 26,
                        onViolet: true,
                        radius: 99,
                      )
                    : p != null
                    ? const Flexible(
                        child: Pill(
                          'Esperando tu OK',
                          bg: RamasColors.amber,
                          fg: RamasColors.ink,
                        ),
                      )
                    : const Pill('Al día'),
                if (list.length > 1 && p != null)
                  Pill('${list.indexOf(p) + 1} de ${list.length}'),
              ],
            ),
            if (ps.isLoading && !ps.hasValue)
              const SkeletonBox(width: 240, height: 34, onViolet: true)
            else
              Text(
                ps.hasValue
                    ? (p?.title ?? 'Todo al día')
                    : 'No pudimos ver tus propuestas',
                style: h3(),
              ),
            if (ps.isLoading && !ps.hasValue)
              const SkeletonBox(width: 210, height: 14, onViolet: true)
            else
              Text(
                !ps.hasValue
                    ? 'Probá de nuevo en unos segundos.'
                    : p != null
                    ? 'Tu agente propone esto:'
                    : 'Cuando pase algo, tu agente te pedirá OK aquí.',
                style: sans(13.5, color: RamasColors.onViolet),
              ),
          ],
        ),
      ),
      body: ps.ui(
        loading: const Skeleton(rows: Skeleton.proposal),
        (_) => RefreshIndicator(
          color: RamasColors.violet,
          onRefresh: () async {
            refreshAll(ref);
            await ref.read(proposalsProvider.future).catchError((_) => list);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              // En pantallas anchas: la propuesta a la izquierda, el simulador al lado.
              AdaptiveColumns(
                breakpoint: 760,
                primary: [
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
                              const TipCard(
                                Seen.tipAprobar,
                                '**Revisá qué se mueve y por qué.** Aprobar lo hace en belo; '
                                '**Ahora no** lo descarta. Si no respondés a tiempo, vence y tu plata queda igual.',
                              ),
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
                                  onPressed: () =>
                                      context.push('/aprobar/${p.id}'),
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
                                loading: _busy == true,
                                onPressed: _busy != null
                                    ? null
                                    : () => _decide(p, true),
                              ),
                              const SizedBox(height: 8),
                              RamasButton(
                                'Ahora no',
                                kind: RamasButtonKind.soft,
                                loading: _busy == false,
                                onPressed: _busy != null
                                    ? null
                                    : () => _decide(p, false),
                              ),
                              const SizedBox(height: 10),
                              NoMoveNote(p),
                            ],
                          ),
                  ),
                ],
                secondary: [
                  if (ref.watch(isDemoProvider)) ...[
                    const SizedBox(height: 24),
                    _DemoBox(highlight: p == null),
                  ],
                ],
              ),
            ],
          ),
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
          'Simulá un cobro, un cambio del dólar o que pasen 7 días para ver cómo te pide OK tu agente.',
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

class _Done extends ConsumerWidget {
  const _Done({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final demo = ref.watch(isDemoProvider);
    final plan = ref.watch(planProvider);
    final needsPlan = !demo && plan.hasValue && plan.value == null;
    return Column(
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
        const EmptyState(
          'Nada por aprobar. Te avisamos cuando llegue un cobro.',
        ),
        if (needsPlan) ...[
          const SizedBox(height: 8),
          RamasButton(
            'Armar mi primer plan',
            kind: RamasButtonKind.soft,
            onPressed: () => showPlanChooser(context),
          ),
        ],
      ],
    );
  }
}
