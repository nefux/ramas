import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout.dart';
import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/motion.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';
import 'aprobar_screen.dart' show decideProposal;

const _filters = [
  (null, 'Todo'),
  (HistoryStatus.waiting, 'Esperando'),
  (HistoryStatus.done, 'Hechos'),
  (HistoryStatus.rejected, 'Rechazados'),
];

class HistorialScreen extends ConsumerStatefulWidget {
  const HistorialScreen({super.key});
  @override
  ConsumerState<HistorialScreen> createState() => _State();
}

class _State extends ConsumerState<HistorialScreen> {
  HistoryStatus? _filter;
  String? _open;
  bool _pausing = false;

  Future<void> _decide(String id, bool ok) async {
    final p = ref
        .read(proposalsProvider)
        .value
        ?.where((p) => p.id == id)
        .firstOrNull;
    if (p == null) return;
    await decideProposal(context, ref, p, ok);
  }

  Future<void> _togglePause(ActivePlan plan) async {
    if (_pausing) return;
    setState(() => _pausing = true);
    await act<void>(
      context,
      ref,
      (r) => r.setPaused(!plan.paused),
      done: (_) => plan.paused
          ? 'Plan reanudado: tu agente vuelve a proponer.'
          : 'Plan en pausa: tu agente no propone nada.',
    );
    if (mounted) setState(() => _pausing = false);
  }

  @override
  Widget build(BuildContext context) {
    final pend = ref.watch(proposalsProvider);
    final plan = ref.watch(planProvider).value;
    final hist = ref.watch(historyProvider);
    final all = [...?pend.value?.map((p) => p.asHistory()), ...?hist.value];
    num sum(HistoryIcon i) => all
        .where((h) => h.status == HistoryStatus.done && h.icon == i)
        .fold<num>(0, (a, h) => a + h.amount);
    final waiting = all.where((h) => h.status == HistoryStatus.waiting).length;
    final shown = all
        .where((h) => _filter == null || h.status == _filter)
        .toList();

    int count(HistoryStatus? st) =>
        all.where((h) => st == null || h.status == st).length;
    return RamasScaffold(
      // Escritorio: filtros en vertical con su cantidad, y el estado del plan.
      aside: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSection(
            'MOSTRAR',
            child: Column(
              spacing: 6,
              children: [
                for (final (st, label) in _filters)
                  DeskTile(
                    icon: switch (st) {
                      null => Icons.list_rounded,
                      HistoryStatus.waiting => Icons.schedule_rounded,
                      HistoryStatus.done => Icons.check_rounded,
                      _ => Icons.block_rounded,
                    },
                    title: label,
                    trailing: '${count(st)}',
                    selected: _filter == st,
                    onTap: () => setState(() {
                      _filter = st;
                      _open = null;
                    }),
                  ),
              ],
            ),
          ),
          if (plan != null) ...[
            const SizedBox(height: 28),
            DeskSection(
              'TU PLAN',
              child: DeskCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text(
                      plan.rule.title,
                      style: sans(
                        14.5,
                        w: FontWeight.w700,
                        ls: -.02,
                        color: RamasColors.cream,
                        height: 1.3,
                      ),
                    ),
                    Text(
                      plan.paused
                          ? 'En pausa: tu agente no propone nada.'
                          : 'Activo: te pide OK antes de cada movimiento.',
                      style: sans(12.5, color: RamasColors.onViolet),
                    ),
                    OutlinedButton.icon(
                      onPressed: _pausing ? null : () => _togglePause(plan),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: RamasColors.cream,
                        side: const BorderSide(color: RamasColors.onViolet),
                      ),
                      icon: Icon(
                        plan.paused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                        size: 18,
                      ),
                      label: Text(plan.paused ? 'Reanudar' : 'Pausar'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('HISTORIAL', style: monoLabel(color: RamasColors.cream)),
              Text(
                plan == null
                    ? 'SIN PLAN'
                    : (plan.paused ? 'TU PLAN · EN PAUSA' : 'TU PLAN · ACTIVO'),
                style: monoLabel(color: RamasColors.cream),
              ),
            ],
          ),
          Text('Todo lo que hizo tu agente', style: h3()),
          Row(
            spacing: 8,
            children: [
              _Sum(
                money(sum(HistoryIcon.guardar)),
                'guardados',
                loading: hist.isLoading && !hist.hasValue,
              ),
              _Sum(
                money(sum(HistoryIcon.rend), signed: true),
                'rendimiento',
                loading: hist.isLoading && !hist.hasValue,
              ),
              _Sum(
                '$waiting',
                'esperando',
                loading: pend.isLoading && !pend.hasValue,
                onTap: waiting > 0 ? () => context.go('/aprobar') : null,
              ),
            ],
          ),
        ],
      ),
      body: hist.ui(
        loading: const Skeleton(rows: Skeleton.history),
        (_) => RefreshIndicator(
          color: RamasColors.violet,
          onRefresh: () async {
            refreshAll(ref);
            await ref
                .read(historyProvider.future)
                .catchError((_) => const <HistoryItem>[]);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              // Una sola fila deslizable: los filtros no saltan de línea.
              // En escritorio los filtros están en el panel de la izquierda.
              OnlyStacked(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 6,
                    children: [
                      for (final (st, label) in _filters)
                        ChoiceChip(
                          label: Text(
                            st == HistoryStatus.waiting
                                ? '$label ($waiting)'
                                : label,
                          ),
                          selected: _filter == st,
                          showCheckmark: false,
                          onSelected: (_) => setState(() {
                            _filter = st;
                            _open = null;
                          }),
                          shape: const StadiumBorder(),
                          side: BorderSide.none,
                          backgroundColor: RamasColors.card,
                          selectedColor: RamasColors.ink,
                          labelStyle: sans(
                            12.5,
                            w: FontWeight.w600,
                            color: _filter == st
                                ? RamasColors.cream
                                : RamasColors.ink,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (shown.isEmpty)
                EmptyState(
                  all.isEmpty
                      ? 'Todavía no hay movimientos. Cuando actives un plan o llegue un cobro, aparece todo acá.'
                      : 'Nada por aquí con este filtro.',
                ),
              if (shown.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    context.usesMouse
                        ? 'Hacé clic en un movimiento para ver por qué pasó.'
                        : 'Tocá un movimiento para ver por qué pasó.',
                    style: sans(12.5, color: RamasColors.inkSoft),
                  ),
                ),
              for (var i = 0; i < shown.length; i++) ...[
                if (i == 0 || shown[i].day != shown[i - 1].day)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
                    child: Text(shown[i].day.toUpperCase(), style: monoLabel()),
                  )
                else
                  const SizedBox(height: 8),
                FadeSlideIn(
                  key: ValueKey('${_filter}_${shown[i].id}'),
                  i: i,
                  child: _Tile(
                    shown[i],
                    open: _open == shown[i].id,
                    onTap: () => setState(
                      () => _open = _open == shown[i].id ? null : shown[i].id,
                    ),
                    onApprove: () => _decide(shown[i].id, true),
                    onReject: () => _decide(shown[i].id, false),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              // En escritorio, pausar está en el panel de la izquierda.
              if (plan != null)
                OnlyStacked(
                  child: RamasButton(
                    plan.paused ? 'Reanudar mi plan' : 'Pausar mi plan',
                    kind: RamasButtonKind.soft,
                    loading: _pausing,
                    onPressed: () => _togglePause(plan),
                  ),
                ),
              const SizedBox(height: 16),
            ],
          ),
        ),
        retry: () {
          ref.invalidate(historyProvider);
          ref.invalidate(proposalsProvider);
        },
      ),
    );
  }
}

class _Sum extends StatelessWidget {
  const _Sum(this.value, this.label, {this.onTap, this.loading = false});
  final String value, label;
  final VoidCallback? onTap;
  final bool loading;
  @override
  Widget build(BuildContext context) => Expanded(
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: RamasColors.cream.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (loading)
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: SkeletonBox(width: 56, height: 22, onViolet: true),
              )
            else
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: sans(
                    20,
                    w: FontWeight.w800,
                    ls: -.04,
                    color: RamasColors.cream,
                  ),
                ),
              ),
            Text(
              label,
              style: sans(12, color: RamasColors.cream.withValues(alpha: .85)),
            ),
          ],
        ),
      ),
    ),
  );
}

(String, Color, Color) _style(HistoryStatus s) => switch (s) {
  HistoryStatus.waiting => (
    'Esperando tu OK',
    const Color(0xFF8A5A00),
    RamasColors.amberSoft,
  ),
  HistoryStatus.done => ('Hecho', RamasColors.green, RamasColors.greenSoft),
  HistoryStatus.rejected => (
    'Rechazado',
    RamasColors.coral,
    RamasColors.coralSoft,
  ),
  HistoryStatus.expired => ('Venció', RamasColors.inkSoft, RamasColors.card),
  HistoryStatus.plan => ('Plan', RamasColors.violet, RamasColors.violetSoft),
};

IconData _icon(HistoryIcon i) => switch (i) {
  HistoryIcon.guardar => Icons.south_rounded,
  HistoryIcon.rend => Icons.trending_up_rounded,
  HistoryIcon.no => Icons.close_rounded,
  HistoryIcon.espera => Icons.schedule_rounded,
  HistoryIcon.plan => Icons.call_split_rounded,
  HistoryIcon.pesos => Icons.currency_exchange_rounded,
};

class _Tile extends StatelessWidget {
  const _Tile(
    this.h, {
    required this.open,
    required this.onTap,
    required this.onApprove,
    required this.onReject,
  });
  final HistoryItem h;
  final bool open;
  final VoidCallback onTap, onApprove, onReject;

  @override
  Widget build(BuildContext context) {
    final (label, fg, bg) = _style(h.status);
    final iconFg = h.status == HistoryStatus.waiting ? RamasColors.ink : fg;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: RamasColors.border),
        borderRadius: BorderRadius.circular(22),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                spacing: 12,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(_icon(h.icon), size: 20, color: iconFg),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          h.title,
                          style: sans(
                            15,
                            w: FontWeight.w700,
                            ls: -.02,
                            height: 1.25,
                          ),
                        ),
                        Text(
                          h.time.isEmpty ? h.sub : '${h.sub} · ${h.time}',
                          style: sans(12.5, color: RamasColors.inkSoft),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (h.amount != 0)
                        Text(
                          // Solo el rendimiento es plata nueva (+). Guardar o
                          // pasar a pesos es mover tu plata: sin signo.
                          h.status == HistoryStatus.done &&
                                  h.icon == HistoryIcon.rend
                              ? money(h.amount, signed: true)
                              : money(h.amount),
                          style: sans(16, w: FontWeight.w800, ls: -.03),
                        ),
                      Text(label.toUpperCase(), style: monoLabel(color: fg)),
                    ],
                  ),
                  AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: motion(context, 200),
                    child: const Icon(
                      Icons.expand_more_rounded,
                      color: RamasColors.inkSoft,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: motion(context, 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: RamasColors.card,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: RichNote(h.why, style: sans(14, height: 1.45)),
                        ),
                        for (final (k, v) in h.kv)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 10,
                            children: [
                              Text(
                                k,
                                style: sans(13.5, color: RamasColors.inkSoft),
                              ),
                              Flexible(
                                child: Text(
                                  v,
                                  textAlign: TextAlign.right,
                                  style: sans(13.5),
                                ),
                              ),
                            ],
                          ),
                        if (h.status == HistoryStatus.waiting)
                          Row(
                            spacing: 8,
                            children: [
                              Expanded(
                                child: RamasButton(
                                  'Aprobar',
                                  onPressed: onApprove,
                                ),
                              ),
                              Expanded(
                                child: RamasButton(
                                  'Ahora no',
                                  kind: RamasButtonKind.soft,
                                  onPressed: onReject,
                                ),
                              ),
                            ],
                          ),
                        const Divider(height: 1, color: RamasColors.border),
                        Text(h.tech, style: monoLabel()),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
