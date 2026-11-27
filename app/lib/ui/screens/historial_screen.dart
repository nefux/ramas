import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../components/brand.dart';
import '../components/motion.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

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

    return RamasScaffold(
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
              _Sum(money(sum(HistoryIcon.guardar)), 'guardados'),
              _Sum(money(sum(HistoryIcon.rend), signed: true), 'rendimiento'),
              _Sum(
                '$waiting',
                'esperando',
                onTap: waiting > 0 ? () => context.go('/aprobar') : null,
              ),
            ],
          ),
        ],
      ),
      body: hist.ui(
        (_) => ListView(
          children: [
            // Una sola fila deslizable: los filtros no saltan de línea.
            SingleChildScrollView(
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
            if (shown.isEmpty)
              const EmptyState('Nada por aquí con este filtro.'),
            if (shown.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Toca un movimiento para ver por qué pasó.',
                  style: sans(12.5, color: RamasColors.inkSoft),
                ),
              ),
            for (var i = 0; i < shown.length; i++) ...[
              if (i == 0 || shown[i].day != shown[i - 1].day)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
                  child: Text(
                    shown[i].day.toUpperCase(),
                    style: monoLabel(size: 11),
                  ),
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
                  onApprove: () => mutate(ref, (r) => r.approve(shown[i].id)),
                  onReject: () => mutate(ref, (r) => r.reject(shown[i].id)),
                ),
              ),
            ],
            const SizedBox(height: 14),
            RamasButton(
              'Pausar mi plan',
              kind: RamasButtonKind.soft,
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Plan pausado (demo).')),
              ),
            ),
            const SizedBox(height: 16),
          ],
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
  const _Sum(this.value, this.label, {this.onTap});
  final String value, label;
  final VoidCallback? onTap;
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
                          h.status == HistoryStatus.done
                              ? money(h.amount, signed: true)
                              : money(h.amount),
                          style: sans(16, w: FontWeight.w800, ls: -.03),
                        ),
                      Text(
                        label.toUpperCase(),
                        style: monoLabel(color: fg, size: 10),
                      ),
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
                        Text(h.tech, style: monoLabel(size: 11)),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
