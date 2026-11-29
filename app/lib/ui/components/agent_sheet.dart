import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/layout.dart';
import '../../core/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/api_repository.dart' show ruleFromJson;
import '../../data/models.dart';
import '../../state/providers.dart';
import 'brand.dart';
import 'states.dart';

const _quickPrompts = [
  '¿Cuánto tengo en dólares?',
  '¿Qué tengo en vaults?',
  '¿Qué plan me conviene este mes?',
  '¿Qué hice los últimos meses?',
  '¿Cómo funciona Ramas?',
  '¿Cómo apruebo movimientos?',
];

/// Asistente multi-turno (`POST /api/agent/ask`, también disponible en demo y live).
/// Hoja inferior en teléfono, diálogo amplio en tablet/escritorio.
Future<void> showAgentSheet(
  BuildContext context,
  WidgetRef ref, {
  String? initialPrompt,
  String? screenContext,
}) async {
  final openNotifier = ref.read(agentSheetOpenProvider.notifier);
  openNotifier.setOpen(true);
  try {
    if (!context.windowSize.isCompact) {
      await showDialog<void>(
        context: context,
        builder: (c) {
          final maxH = (MediaQuery.sizeOf(c).height * .82).clamp(440.0, 760.0);
          return Dialog(
            backgroundColor: RamasColors.cream,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(RamasRadius.m),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 640, maxHeight: maxH),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 18),
                child: _AgentChat(
                  initialPrompt: initialPrompt,
                  screenContext: screenContext,
                  isDialog: true,
                ),
              ),
            ),
          );
        },
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: RamasColors.cream,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(RamasRadius.m)),
      ),
      builder: (c) {
        final viewInsets = MediaQuery.viewInsetsOf(c).bottom;
        final maxH = (MediaQuery.sizeOf(c).height - viewInsets - 64).clamp(
          260.0,
          680.0,
        );
        return Padding(
          padding: EdgeInsets.only(bottom: viewInsets),
          child: SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                child: _AgentChat(
                  initialPrompt: initialPrompt,
                  screenContext: screenContext,
                  isDialog: false,
                ),
              ),
            ),
          ),
        );
      },
    );
  } finally {
    try {
      openNotifier.setOpen(false);
    } catch (_) {}
  }
}

class _AgentChat extends ConsumerStatefulWidget {
  const _AgentChat({
    this.initialPrompt,
    this.screenContext,
    required this.isDialog,
  });
  final String? initialPrompt;
  final String? screenContext;
  final bool isDialog;

  @override
  ConsumerState<_AgentChat> createState() => _AgentChatState();
}

class _AgentChatState extends ConsumerState<_AgentChat> {
  final _q = TextEditingController();
  final _scroll = ScrollController();
  int _lastCount = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final notifier = ref.read(agentMessagesProvider.notifier);
      notifier.setContext(widget.screenContext);
      final p = widget.initialPrompt?.trim();
      if (p != null && p.isNotEmpty) {
        notifier.send(p, screenContext: widget.screenContext);
      }
    });
  }

  @override
  void dispose() {
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send([String? text]) async {
    final question = (text ?? _q.text).trim();
    if (question.isEmpty) return;
    FocusScope.of(context).unfocus();
    if (text == null) _q.clear();
    await ref
        .read(agentMessagesProvider.notifier)
        .send(question, screenContext: widget.screenContext);
  }

  void _runAction(BuildContext context, AgentAction action) {
    Navigator.of(context).pop();
    switch (action.kind) {
      case 'simulate_rule' || 'open_result':
        final rawRule = action.payload['rule'];
        final rule = rawRule is Map
            ? ruleFromJson(rawRule.cast<String, dynamic>())
            : PlanRule.demo;
        router.push('/plan/resultado', extra: rule);
        return;
      case 'interpret_plan':
        final text = action.payload['text'];
        router.push(
          '/plan/entendido',
          extra: text is String && text.trim().isNotEmpty ? text : null,
        );
        return;
      case 'open_goal':
        router.push('/plan/objetivo');
        return;
      case 'open_belo':
        router.push('/belo');
        return;
    }
    final path = action.payload['path'];
    if (path is String && path.isNotEmpty) {
      if (const {
        '/inicio',
        '/planes',
        '/aprobar',
        '/historial',
      }.contains(path)) {
        router.go(path);
      } else {
        router.push(path);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(agentMessagesProvider);
    final acc = ref.watch(accountProvider).value;
    final defaultMode = acc == null
        ? 'demo'
        : (acc.isBelo ? 'belo' : (acc.isDemo ? 'demo' : 'live'));

    final itemCount =
        chat.messages.length +
        (chat.loading ? 1 : 0) +
        (chat.error != null ? 1 : 0);
    if (itemCount != _lastCount) {
      _lastCount = itemCount;
      _scrollToBottom();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 4,
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('TU ASISTENTE', style: monoLabel()),
                  _ModeBadge(defaultMode),
                ],
              ),
            ),
            if (chat.messages.isNotEmpty)
              Tooltip(
                message: 'Nueva charla',
                child: TextButton.icon(
                  onPressed: chat.loading
                      ? null
                      : () => ref.read(agentMessagesProvider.notifier).clear(),
                  style: TextButton.styleFrom(
                    foregroundColor: RamasColors.violet,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.add_comment_outlined, size: 16),
                  label: Text(
                    MediaQuery.sizeOf(context).width < 430
                        ? 'Nueva'
                        : 'Nueva charla',
                    style: sans(
                      12.5,
                      w: FontWeight.w700,
                      color: RamasColors.violet,
                    ),
                  ),
                ),
              ),
            if (widget.isDialog)
              IconButton(
                tooltip: 'Cerrar',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(
                  Icons.close_rounded,
                  color: RamasColors.inkSoft,
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Preguntale sobre Ramas o tu plata',
          style: h3(color: RamasColors.ink, size: 22),
        ),
        const SizedBox(height: 2),
        Text(
          acc?.isBelo == true
              ? 'Lee tus datos reales de belo y tu plan. Nunca mueve plata sin tu OK.'
              : acc?.isDemo != false
              ? 'Usa tu cuenta simulada de belo y tus últimos 6 meses. Nunca mueve plata.'
              : 'Responde sobre Ramas y tu cuenta. Nunca mueve plata sin tu OK.',
          style: sans(13, color: RamasColors.inkSoft),
        ),
        const SizedBox(height: 12),
        Flexible(
          child: chat.messages.isEmpty && !chat.loading && chat.error == null
              ? SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: RamasColors.border,
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 10,
                          children: [
                            const _AgentAvatar(),
                            Expanded(
                              child: Text(
                                'Podés preguntarme tanto cómo usar Ramas y sus ramas, como revisar tus saldos, rendimientos en vaults o qué plan te conviene.',
                                style: sans(14, height: 1.45),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text('IDEAS PARA ARRANCAR', style: monoLabel()),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final s in _quickPrompts)
                            ActionChip(
                              label: Text(s),
                              onPressed: () => _send(s),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                              shape: const StadiumBorder(),
                              side: const BorderSide(color: RamasColors.border),
                              backgroundColor: Colors.white,
                              labelStyle: sans(12.5, w: FontWeight.w600),
                            ),
                        ],
                      ),
                    ],
                  ),
                )
              : ListView(
                  controller: _scroll,
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 4),
                  children: [
                    for (final m in chat.messages)
                      if (m.role == 'user')
                        _UserBubble(m.content)
                      else
                        _AssistantBubble(
                          message: m,
                          fallbackMode: defaultMode,
                          onAction: (a) => _runAction(context, a),
                          onSuggestion: chat.loading ? null : _send,
                        ),
                    if (chat.loading) const _Thinking(),
                    if (chat.error != null)
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: RamasColors.coralSoft,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              chat.error!,
                              style: sans(14, w: FontWeight.w600, height: 1.4),
                            ),
                            TextButton.icon(
                              onPressed: () => ref
                                  .read(agentMessagesProvider.notifier)
                                  .retryLast(),
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Reintentar'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 12),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: TextField(
                controller: _q,
                enabled: !chat.loading,
                maxLength: 500,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                style: sans(15),
                decoration: InputDecoration(
                  hintText: chat.messages.isEmpty
                      ? 'Escribí tu pregunta…'
                      : 'Seguí la charla o preguntá otra cosa…',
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
              onPressed: chat.loading ? null : () => _send(),
              style: IconButton.styleFrom(backgroundColor: RamasColors.violet),
              icon: const Icon(Icons.arrow_upward_rounded),
            ),
          ],
        ),
      ],
    );
  }
}

class _AgentAvatar extends StatelessWidget {
  const _AgentAvatar();
  @override
  Widget build(BuildContext context) => Container(
    width: 30,
    height: 30,
    decoration: const BoxDecoration(
      color: RamasColors.violet,
      shape: BoxShape.circle,
    ),
    child: const Icon(
      Icons.auto_awesome_rounded,
      size: 16,
      color: RamasColors.lime,
    ),
  );
}

class _ModeBadge extends StatelessWidget {
  const _ModeBadge(this.mode);
  final String mode;

  @override
  Widget build(BuildContext context) {
    final (label, bg, fg) = switch (mode) {
      'belo' => ('Belo en vivo', RamasColors.greenSoft, RamasColors.green),
      'live' => ('Cuenta Ramas', RamasColors.violetSoft, RamasColors.violet),
      _ => (
        'Cuenta simulada · Demo',
        RamasColors.amberSoft,
        const Color(0xFF8A5A00),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: sans(11, w: FontWeight.w700, color: fg),
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      margin: const EdgeInsets.only(left: 44, bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: RamasColors.violet,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        text,
        style: sans(14.5, w: FontWeight.w600, color: Colors.white, height: 1.4),
      ),
    ),
  );
}

class _AssistantBubble extends StatelessWidget {
  const _AssistantBubble({
    required this.message,
    required this.fallbackMode,
    required this.onAction,
    required this.onSuggestion,
  });
  final AgentChatMessage message;
  final String fallbackMode;
  final ValueChanged<AgentAction> onAction;
  final ValueChanged<String>? onSuggestion;

  @override
  Widget build(BuildContext context) {
    final r = message.reply;
    return Container(
      margin: const EdgeInsets.only(right: 20, bottom: 12),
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
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const _AgentAvatar(),
              Text(
                'Asistente Ramas',
                style: sans(13, w: FontWeight.w700, color: RamasColors.ink),
              ),
            ],
          ),
          RichNote(message.content, style: sans(14.5, height: 1.5)),
          if (r != null && r.tools.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (_, ok, summary) in r.tools)
                  if (summary.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: ok
                            ? RamasColors.greenSoft
                            : RamasColors.coralSoft,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          Icon(
                            ok ? Icons.check_rounded : Icons.close_rounded,
                            size: 13,
                            color: ok
                                ? RamasColors.green
                                : RamasColors.coralDeep,
                          ),
                          Text(summary, style: sans(11.5, w: FontWeight.w600)),
                        ],
                      ),
                    ),
              ],
            ),
          if (r != null && r.actions.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final a in r.actions)
                  FilledButton.tonalIcon(
                    onPressed: () => onAction(a),
                    style: FilledButton.styleFrom(
                      backgroundColor: RamasColors.violetSoft,
                      foregroundColor: RamasColors.violet,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: sans(12.5, w: FontWeight.w700),
                    ),
                    icon: const Icon(Icons.arrow_forward_rounded, size: 15),
                    label: Text(a.label),
                  ),
              ],
            ),
          if (r != null && r.suggestions.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in r.suggestions)
                  ActionChip(
                    label: Text(s),
                    onPressed: onSuggestion == null
                        ? null
                        : () => onSuggestion!(s),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    shape: const StadiumBorder(),
                    side: const BorderSide(color: RamasColors.border),
                    backgroundColor: RamasColors.cream,
                    labelStyle: sans(12, w: FontWeight.w600),
                  ),
              ],
            ),
          if (r != null && !r.agentUsed)
            Text(
              'Respuesta armada sin IA en este momento, con los datos de tu cuenta.',
              style: sans(11.5, color: RamasColors.inkSoft),
            ),
        ],
      ),
    );
  }
}

/// Mientras el agente consulta la cuenta: texto + bloques que laten.
class _Thinking extends StatelessWidget {
  const _Thinking();
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: 'Tu asistente está revisando tu cuenta',
    child: Container(
      margin: const EdgeInsets.only(right: 28, bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: RamasColors.border, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            spacing: 8,
            children: [
              const _AgentAvatar(),
              Text(
                'Pensando con tus datos…',
                style: sans(13, w: FontWeight.w600, color: RamasColors.inkSoft),
              ),
            ],
          ),
          const SkeletonBox(width: 240, height: 14),
          const SkeletonBox(width: 180, height: 14),
        ],
      ),
    ),
  );
}
