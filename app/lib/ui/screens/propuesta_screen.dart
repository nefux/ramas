import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../components/brand.dart';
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
  bool _busy = false;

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
    return RamasScaffold(
      back: true,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Pill(
            p == null ? 'Ya decidida' : 'Esperando tu OK',
            bg: p == null ? null : RamasColors.amber,
            fg: p == null ? RamasColors.cream : RamasColors.ink,
          ),
          Text(p?.action ?? 'Esta propuesta ya no está pendiente', style: h3()),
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
                    onPressed: _busy ? null : () => _decide(false),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: RamasButton(
                    'Aprobar',
                    onPressed: _busy ? null : () => _decide(true),
                  ),
                ),
              ],
            ),
      body: ps.ui(
        (_) => p == null
            ? const EmptyState(
                'Ya la aprobaste, la rechazaste o venció. Mírala en tu historial.',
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
                    ('Cotización usada', '1 dólar = ${money(p.rate)}'),
                    ('Vence en', _left(p.expiresAt)),
                    ('Si no apruebas', 'Tu plata se queda donde está'),
                    ('Quién aprueba', 'Tú'),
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
                    style: monoLabel(size: 11),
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
    if (p == null || _busy) return;
    setState(() => _busy = true);
    await decideProposal(context, ref, p, ok);
    if (mounted) context.canPop() ? context.pop() : context.go('/aprobar');
  }
}
