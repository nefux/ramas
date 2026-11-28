import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/layout.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/app_error.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import 'brand.dart';
import 'states.dart';

const _suggestions = [
  '¿Cuánto tengo en dólares?',
  '¿Cuánto rindió mi plata este mes?',
  '¿Qué me conviene hacer con mi próximo cobro?',
];

/// "Preguntarle a mi agente" (`POST /api/agent/ask`). Hoja en teléfono,
/// diálogo en escritorio. Usa los datos reales de belo.
Future<void> showAgentSheet(BuildContext context, WidgetRef ref) {
  if (!context.windowSize.isCompact) {
    return showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: RamasColors.cream,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RamasRadius.m),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
          child: const Padding(
            padding: EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: _AgentChat(),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: RamasColors.cream,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(RamasRadius.m)),
    ),
    builder: (c) => Padding(
      // Sube con el teclado.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: const SheetBody(
        child: Padding(
          padding: EdgeInsets.fromLTRB(22, 0, 22, 16),
          child: _AgentChat(),
        ),
      ),
    ),
  );
}

class _AgentChat extends ConsumerStatefulWidget {
  const _AgentChat();
  @override
  ConsumerState<_AgentChat> createState() => _AgentChatState();
}

class _AgentChatState extends ConsumerState<_AgentChat> {
  final _q = TextEditingController();
  String? _asked;
  AgentReply? _reply;
  String? _error;
  bool _loading = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _ask([String? text]) async {
    final question = (text ?? _q.text).trim();
    if (question.isEmpty || _loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _asked = question;
      _reply = null;
      _error = null;
      _loading = true;
    });
    _q.clear();
    try {
      final r = await ref.read(repositoryProvider).askAgent(question);
      if (mounted) setState(() => _reply = r);
    } on Object catch (e) {
      if (mounted) setState(() => _error = AppError.from(e).message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('TU AGENTE', style: monoLabel()),
      const SizedBox(height: 6),
      Text(
        'Preguntale sobre tu plata',
        style: h3(color: RamasColors.ink, size: 24),
      ),
      const SizedBox(height: 4),
      Text(
        'Responde con tus datos reales de belo. No mueve plata.',
        style: sans(13.5, color: RamasColors.inkSoft),
      ),
      const SizedBox(height: 14),
      Flexible(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_asked == null)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in _suggestions)
                      ActionChip(
                        label: Text(s),
                        onPressed: () => _ask(s),
                        shape: const StadiumBorder(),
                        side: BorderSide.none,
                        backgroundColor: RamasColors.card,
                        labelStyle: sans(13, w: FontWeight.w600),
                      ),
                  ],
                )
              else ...[
                // La pregunta, como burbuja propia.
                Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    margin: const EdgeInsets.only(left: 40, bottom: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: RamasColors.violet,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      _asked!,
                      style: sans(
                        14.5,
                        w: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                if (_loading) const _Thinking(),
                if (_error != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: RamasColors.coralSoft,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _error!,
                          style: sans(14, w: FontWeight.w600, height: 1.4),
                        ),
                        TextButton.icon(
                          onPressed: () => _ask(_asked),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Reintentar'),
                        ),
                      ],
                    ),
                  ),
                if (_reply != null) _Answer(_reply!),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      Row(
        spacing: 8,
        children: [
          Expanded(
            child: TextField(
              controller: _q,
              enabled: !_loading,
              maxLength: 500,
              minLines: 1,
              maxLines: 3,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _ask(),
              buildCounter: (
                _, {
                required currentLength,
                required isFocused,
                maxLength,
              }) => null,
              style: sans(15),
              decoration: InputDecoration(
                hintText: 'Escribí tu pregunta…',
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: const BorderSide(
                    color: RamasColors.border,
                    width: 1.5,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: const BorderSide(
                    color: RamasColors.border,
                    width: 1.5,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: const BorderSide(
                    color: RamasColors.violet,
                    width: 2,
                  ),
                ),
              ),
            ),
          ),
          IconButton.filled(
            tooltip: 'Preguntar',
            onPressed: _loading ? null : _ask,
            style: IconButton.styleFrom(backgroundColor: RamasColors.violet),
            icon: const Icon(Icons.arrow_upward_rounded),
          ),
        ],
      ),
    ],
  );
}

/// Mientras el agente consulta belo: texto + bloques que laten.
class _Thinking extends StatelessWidget {
  const _Thinking();
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: 'Tu agente está mirando tu cuenta de belo',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(
          'Tu agente está mirando tu cuenta de belo…',
          style: sans(13.5, color: RamasColors.inkSoft),
        ),
        const SkeletonBox(width: 260, height: 16),
        const SkeletonBox(width: 200, height: 16),
      ],
    ),
  );
}

class _Answer extends StatelessWidget {
  const _Answer(this.r);
  final AgentReply r;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(right: 24),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: RamasColors.border, width: 1.5),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        RichNote(r.reply, style: sans(15, height: 1.5)),
        if (r.tools.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (_, ok, summary) in r.tools)
                if (summary.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: ok ? RamasColors.greenSoft : RamasColors.coralSoft,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: [
                        Icon(
                          ok ? Icons.check_rounded : Icons.close_rounded,
                          size: 14,
                          color: ok ? RamasColors.green : RamasColors.coralDeep,
                        ),
                        Text(summary, style: sans(12, w: FontWeight.w600)),
                      ],
                    ),
                  ),
            ],
          ),
        if (!r.agentUsed)
          Text(
            'Resumen armado con tus datos de belo (sin IA en este momento).',
            style: sans(12, color: RamasColors.inkSoft),
          ),
      ],
    ),
  );
}
