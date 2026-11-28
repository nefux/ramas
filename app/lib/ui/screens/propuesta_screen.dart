import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';
import 'aprobar_screen.dart';

/// `/aprobar/:id`: operaciones, cotización, explicación y qué pasa si no apruebas.
class PropuestaScreen extends ConsumerStatefulWidget {
  const PropuestaScreen(this.id, {super.key});
  final String id;
  @override
  ConsumerState<PropuestaScreen> createState() => _PropuestaState();
}

class _PropuestaState extends ConsumerState<PropuestaScreen> {
  Timer? _tick;

  /// Qué se está enviando (true = aprobar, false = ahora no).
  bool? _busy;

  @override
  void initState() {
    super.initState();
    // Cuenta regresiva del vencimiento.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String _left(DateTime at) {
    final d = at.difference(DateTime.now());
    if (d.isNegative) return 'vencida';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.inHours} h ${two(d.inMinutes % 60)} min ${two(d.inSeconds % 60)} s';
  }

  @override
  Widget build(BuildContext context) {
    final ps = ref.watch(proposalsProvider);
    final p = ps.value?.where((p) => p.id == widget.id).firstOrNull;
    final loading = ps.isLoading && !ps.hasValue;
    return RamasScaffold(
      back: true,
      // Escritorio: cuánto falta para que venza y qué pasa después de decidir.
      aside: p == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DeskStats([
                  DeskStat(_left(p.expiresAt), 'para que venza'),
                  DeskStat(ars(p.rate), 'cotización fijada'),
                ]),
                const SizedBox(height: 28),
                const DeskSection(
                  'SI APROBÁS',
                  child: DeskTimeline([
                    DeskStep(
                      'Vos aprobás',
                      sub: 'Con un toque. Nada se mueve antes.',
                      current: true,
                    ),
                    DeskStep(
                      'belo hace el movimiento',
                      sub: 'Con la cotización fijada.',
                    ),
                    DeskStep(
                      'Queda en tu historial',
                      sub: 'Con el porqué, para revisarlo cuando quieras.',
                    ),
                  ]),
                ),
              ],
            ),
      header: loading
          ? const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                SkeletonBox(width: 130, height: 28, onViolet: true, radius: 99),
                SkeletonBox(width: 260, height: 34, onViolet: true),
                SkeletonBox(width: 180, height: 14, onViolet: true),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Pill(
                  p == null ? 'Ya decidida' : 'Esperando tu OK',
                  bg: p == null ? null : RamasColors.amber,
                  fg: p == null ? RamasColors.cream : RamasColors.ink,
                ),
                Text(
                  p?.action ?? 'Esta propuesta ya no está pendiente',
                  style: h3(),
                ),
                if (p != null)
                  Text(p.title, style: sans(13.5, color: RamasColors.onViolet)),
              ],
            ),
      bottom: p == null
          ? null
          : Row(
              spacing: 8,
              children: [
                Expanded(
                  child: RamasButton(
                    'Ahora no',
                    kind: RamasButtonKind.soft,
                    loading: _busy == false,
                    onPressed: _busy != null ? null : () => _decide(false),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: RamasButton(
                    'Aprobar',
                    loading: _busy == true,
                    onPressed: _busy != null ? null : () => _decide(true),
                  ),
                ),
              ],
            ),
      body: ps.ui(
        loading: const Skeleton(rows: Skeleton.proposal),
        (_) => p == null
            ? const EmptyState(
                'Ya la aprobaste, la rechazaste o venció. Mirala en tu historial.',
              )
            : ListView(
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  Text('QUÉ SE MUEVE', style: monoLabel()),
                  const SizedBox(height: 8),
                  ProposalLines(p),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: RamasColors.card,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: RichNote(
                      '**¿Por qué?** ${p.reason}',
                      style: sans(14, height: 1.45),
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final (k, v) in [
                    ('Cotización usada', '1 US\$ = ${ars(p.rate)}'),
                    ('Vence en', _left(p.expiresAt)),
                    ('Si no apruebas', 'Tu plata se queda donde está'),
                    ('Quién aprueba', 'Vos'),
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        spacing: 12,
                        children: [
                          Text(
                            k,
                            style: sans(14.5, color: RamasColors.inkSoft),
                          ),
                          Flexible(
                            child: Text(
                              v,
                              textAlign: TextAlign.right,
                              style: sans(14.5, w: FontWeight.w600, ls: -.02),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const Divider(height: 24, color: RamasColors.border),
                  Text(
                    'exchange.fx · cotización fijada por 10 min · propuesta ${p.id}',
                    style: monoLabel(),
                  ),
                ],
              ),
        retry: () => ref.invalidate(proposalsProvider),
      ),
    );
  }

  Future<void> _decide(bool ok) async {
    final p = ref
        .read(proposalsProvider)
        .value
        ?.where((p) => p.id == widget.id)
        .firstOrNull;
    if (p == null || _busy != null) return;
    setState(() => _busy = ok);
    final done = await decideProposal(context, ref, p, ok);
    if (!mounted) return;
    setState(() => _busy = null);
    // Si falló, se queda acá: el aviso explica qué pasó y la pantalla se actualiza.
    if (done) context.canPop() ? context.pop() : context.go('/aprobar');
  }
}
