import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/app_error.dart';
import '../../state/providers.dart';
import '../components/agent_sheet.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/ramas_button.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

/// Abre un link afuera (pestaña nueva en web, navegador en el teléfono).
Future<bool> openExternal(String url) async {
  try {
    return await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
      webOnlyWindowName: '_blank',
    );
  } on Object {
    return false;
  }
}

/// Fases del flujo de conexión.
enum _Phase { form, waiting, connecting, done }

/// `/belo`: conectar la cuenta real de belo (docs/belo-guide.md §3).
///
/// El usuario pone su belotag (opcional) y acepta qué puede hacer Ramas; la
/// autorización se hace en la web de belo (OAuth) y la app espera sola a que
/// termine. [from] = 'registro' cuando se ofrece después de crear la cuenta.
class BeloScreen extends ConsumerStatefulWidget {
  const BeloScreen({super.key, this.from, this.estado, this.motivo});
  final String? from;

  /// Vuelta del callback de belo: `conectado` o `error` (+ [motivo]).
  final String? estado, motivo;

  @override
  ConsumerState<BeloScreen> createState() => _BeloScreenState();
}

class _BeloScreenState extends ConsumerState<BeloScreen> {
  static const _pendingTagKey = 'belo_pending_tag';
  static const _pollEvery = Duration(seconds: 2);
  static const _pollFor = Duration(minutes: 3);

  final _form = GlobalKey<FormState>();
  final _tag = TextEditingController();
  bool _consent = false;
  _Phase _phase = _Phase.form;
  String? _authUrl;
  String? _error;
  String? _doneMessage;
  bool _busy = false; // sincronizar / desconectar
  Timer? _poll;
  DateTime? _pollUntil;

  bool get _fromRegistro => widget.from == 'registro';

  @override
  void initState() {
    super.initState();
    _handleReturn();
  }

  @override
  void didUpdateWidget(BeloScreen old) {
    super.didUpdateWidget(old);
    // Volvió de belo con esta pantalla ya abierta (mismo /belo, otro ?estado).
    if (old.estado != widget.estado || old.motivo != widget.motivo) {
      _handleReturn();
    }
  }

  /// Lee la vuelta del callback de belo (`?estado=conectado|error`).
  void _handleReturn() {
    if (widget.estado == 'conectado') {
      // Autorización hecha: terminamos de conectar.
      _poll?.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
    } else if (widget.estado == 'error') {
      _poll?.cancel();
      _phase = _Phase.form;
      _error = widget.motivo?.isNotEmpty == true
          ? widget.motivo
          : 'belo no pudo completar la autorización. Probá de nuevo.';
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tag.dispose();
    super.dispose();
  }

  String? get _belotag {
    final t = _tag.text.trim().replaceAll('@', '').toLowerCase();
    return t.isEmpty ? null : '@$t';
  }

  /// Paso 1: ¿ya hay tokens? conectar directo. Si no, abrir belo y esperar.
  Future<void> _start() async {
    setState(() => _error = null);
    if (!(_form.currentState?.validate() ?? false)) return;
    if (!_consent) {
      setState(() => _error = 'Para conectar, marcá que estás de acuerdo.');
      return;
    }
    setState(() => _phase = _Phase.connecting);
    final repo = ref.read(repositoryProvider);
    try {
      final status = await repo.beloStatus();
      if (!status.available) {
        throw const AppError(
          'Conectar belo todavía no está disponible. Probá más tarde.',
        );
      }
      if (status.connected || status.hasTokens) return await _finish();
      await _savePendingTag();
      final url = await repo.beloAuthUrl();
      if (!mounted) return;
      setState(() {
        _authUrl = url;
        _phase = _Phase.waiting;
      });
      await openExternal(url); // si no abre, la pantalla muestra el link
      _startPolling();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _phase = _Phase.form;
          _error = AppError.from(e).message;
        });
      }
    }
  }

  void _startPolling() {
    _poll?.cancel();
    _pollUntil = DateTime.now().add(_pollFor);
    _poll = Timer.periodic(_pollEvery, (_) => _checkAuthorized());
  }

  /// Mientras espera: ¿ya autorizó? Sin errores a la vista (es automático).
  Future<void> _checkAuthorized({bool manual = false}) async {
    if (_phase != _Phase.waiting) return;
    if (_pollUntil != null && DateTime.now().isAfter(_pollUntil!)) {
      _poll?.cancel();
      if (mounted) {
        setState(() {
          _phase = _Phase.form;
          _error = 'Se terminó el tiempo de espera. Si ya autorizaste, tocá Conectar de nuevo.';
        });
      }
      return;
    }
    try {
      final s = await ref.read(repositoryProvider).beloStatus();
      if (s.connected || s.hasTokens) {
        _poll?.cancel();
        await _finish();
      } else if (manual && mounted) {
        showNotice(
          ScaffoldMessenger.of(context),
          'Todavía no vemos la autorización. Terminá en belo y volvé a tocar.',
        );
      }
    } on Object {
      // Sin conexión un momento: se reintenta en el próximo tick.
    }
  }

  /// Paso final: conectar la cuenta y traer los saldos reales.
  Future<void> _finish() async {
    if (!mounted) return;
    setState(() {
      _phase = _Phase.connecting;
      _error = null;
    });
    final repo = ref.read(repositoryProvider);
    try {
      await repo.beloConnect(belotag: _belotag ?? await _pendingTag());
      String message = 'Tu cuenta de belo quedó conectada.';
      try {
        final sync = await repo.beloSync();
        message = sync.message;
      } on Object {
        // Conectado igual; los saldos se traen al deslizar para actualizar.
      }
      await _clearPendingTag();
      refreshAll(ref);
      if (mounted) {
        setState(() {
          _doneMessage = message;
          _phase = _Phase.done;
        });
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _phase = _Phase.form;
          _error = AppError.from(e).message;
        });
      }
    }
  }

  void _cancelWaiting() {
    _poll?.cancel();
    setState(() => _phase = _Phase.form);
  }

  Future<void> _sync() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final s = await ref.read(repositoryProvider).beloSync();
      refreshAll(ref);
      showNotice(messenger, s.message);
    } on Object catch (e) {
      showNotice(messenger, AppError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: RamasColors.cream,
        title: const Text('¿Desconectar belo?'),
        content: const Text(
          'Ramas deja de leer tu cuenta y de proponerte movimientos con ella. '
          'Tu plata en belo no se toca. Podés volver a conectar cuando quieras.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: RamasColors.coralDeep,
            ),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Desconectar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(repositoryProvider).beloDisconnect();
      refreshAll(ref);
      showNotice(messenger, 'Listo: desconectaste belo.');
      if (mounted) setState(() => _phase = _Phase.form);
    } on Object catch (e) {
      showNotice(messenger, AppError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePendingTag() async {
    try {
      final p = await SharedPreferences.getInstance();
      final t = _belotag;
      t == null
          ? await p.remove(_pendingTagKey)
          : await p.setString(_pendingTagKey, t);
    } on Object {
      // sin almacenamiento: se conecta sin belotag
    }
  }

  Future<String?> _pendingTag() async {
    try {
      return (await SharedPreferences.getInstance()).getString(_pendingTagKey);
    } on Object {
      return null;
    }
  }

  Future<void> _clearPendingTag() async {
    try {
      await (await SharedPreferences.getInstance()).remove(_pendingTagKey);
    } on Object {
      // nada
    }
  }

  void _leave() {
    if (_fromRegistro) {
      context.go('/empezar');
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go('/inicio');
    }
  }

  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(beloStatusProvider);
    final account = ref.watch(accountProvider).value;
    final connected =
        (status.value?.connected ?? false) || (account?.isBelo ?? false);
    final tag = status.value?.belotag ?? account?.belotag;

    final (pill, title, sub) = switch (_phase) {
      _Phase.done => (
        'Conectado',
        '¡Listo! Tu belo\nestá conectado.',
        'Ya ves tus saldos reales. Tu agente te va a pedir OK antes de cada movimiento.',
      ),
      _ when connected => (
        'Conectado',
        'Tu belo\nestá conectado.',
        tag == null ? 'Ramas lee tu cuenta de belo.' : 'Cuenta $tag',
      ),
      _ => (
        _fromRegistro ? 'Opcional' : 'Conectar belo',
        'Conectá tu\ncuenta de belo.',
        'Ves tus saldos reales y tu agente te propone movimientos con tu plata de verdad.',
      ),
    };

    return RamasScaffold(
      back: true,
      aside: const DeskSection(
        'CÓMO SE CONECTA',
        child: DeskTimeline([
          DeskStep(
            'Poné tu belotag',
            sub: 'Opcional: así te reconocemos en belo.',
            done: true,
          ),
          DeskStep(
            'Autorizá en belo',
            sub: 'Se abre la web de belo. Ramas nunca ve tu contraseña.',
            current: true,
          ),
          DeskStep(
            'Volvé a Ramas',
            sub: 'Traemos tus saldos y tu agente empieza a ayudarte.',
          ),
        ]),
      ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Pill(
            pill,
            bg: _phase == _Phase.done || connected ? RamasColors.lime : null,
            fg: _phase == _Phase.done || connected
                ? RamasColors.ink
                : RamasColors.cream,
          ),
          Text(title, style: h3(size: 32)),
          Text(sub, style: sans(14, color: RamasColors.onViolet, height: 1.45)),
        ],
      ),
      body: status.when(
        loading: () => const Skeleton(
          rows: [(1.0, 90.0), (1.0, 56.0), (1.0, 56.0), (.6, 20.0)],
        ),
        error: (e, _) => ErrorState(
          error: e,
          onRetry: () => ref.invalidate(beloStatusProvider),
        ),
        data: (s) => !s.available && !connected
            ? _Unavailable(onBack: _leave, fromRegistro: _fromRegistro)
            : switch (_phase) {
                _Phase.done => _doneView(),
                _Phase.waiting => _waitingView(),
                _Phase.connecting => _connectingView(),
                _ when connected => _connectedView(tag),
                _ => _formView(),
              },
      ),
    );
  }

  Widget _formView() => Form(
    key: _form,
    autovalidateMode: AutovalidateMode.onUserInteraction,
    child: ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (_error != null) _Banner(_error!, error: true),
        Text('QUÉ VA A PODER HACER RAMAS', style: monoLabel()),
        const SizedBox(height: 10),
        for (final (icon, text) in const [
          (Icons.visibility_outlined, 'Ver tus saldos y movimientos de belo.'),
          (Icons.auto_awesome_rounded, 'Proponerte movimientos según tu plan.'),
          (Icons.verified_user_outlined, 'Nada se mueve sin tu OK, nunca.'),
          (Icons.link_off_rounded, 'Desconectar cuando quieras, desde acá.'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              spacing: 12,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: RamasColors.violetSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 19, color: RamasColors.violet),
                ),
                Expanded(child: Text(text, style: sans(14.5, height: 1.35))),
              ],
            ),
          ),
        const SizedBox(height: 10),
        Text('Tu belotag (opcional)', style: sans(13.5, w: FontWeight.w700)),
        const SizedBox(height: 6),
        TextFormField(
          controller: _tag,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => _start(),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_.@]')),
            LengthLimitingTextInputFormatter(31),
          ],
          validator: (v) {
            final t = (v ?? '').trim().replaceAll('@', '');
            if (t.isEmpty) return null;
            if (!RegExp(r'^[A-Za-z0-9_.]{2,30}$').hasMatch(t)) {
              return 'Solo letras, números, punto o guion bajo.';
            }
            return null;
          },
          style: sans(16, w: FontWeight.w600),
          decoration: InputDecoration(
            hintText: 'tu_usuario',
            prefixIcon: Padding(
              padding: const EdgeInsets.only(left: 16, right: 4),
              child: Text(
                '@',
                style: sans(17, w: FontWeight.w800, color: RamasColors.violet),
              ),
            ),
            prefixIconConstraints: const BoxConstraints(),
            helperText: 'Lo encontrás en tu perfil de belo.',
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(
                color: RamasColors.border,
                width: 1.5,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(
                color: RamasColors.border,
                width: 1.5,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: RamasColors.violet, width: 2),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Material(
          color: Colors.transparent,
          child: CheckboxListTile(
            value: _consent,
            onChanged: (v) => setState(() {
              _consent = v ?? false;
              if (_consent && _error != null) _error = null;
            }),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            activeColor: RamasColors.violet,
            title: Text(
              'Autorizo a Ramas a leer mi cuenta de belo y a proponerme movimientos. '
              'Nada se mueve sin mi OK.',
              style: sans(13.5, height: 1.4),
            ),
          ),
        ),
        const SizedBox(height: 10),
        RamasButton('Conectar con belo', onPressed: _start),
        if (_fromRegistro) ...[
          const SizedBox(height: 8),
          RamasButton(
            'Ahora no, más tarde',
            kind: RamasButtonKind.soft,
            onPressed: _leave,
          ),
        ],
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 6,
          children: [
            const Icon(
              Icons.lock_outline_rounded,
              size: 14,
              color: RamasColors.inkSoft,
            ),
            Flexible(
              child: Text(
                'Autorizás en la web de belo: Ramas nunca ve tu contraseña.',
                textAlign: TextAlign.center,
                style: sans(12.5, color: RamasColors.inkSoft),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _waitingView() => ListView(
    padding: const EdgeInsets.only(bottom: 16),
    children: [
      const SizedBox(height: 8),
      const Center(
        child: SizedBox.square(
          dimension: 44,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: RamasColors.violet,
          ),
        ),
      ),
      const SizedBox(height: 18),
      Text(
        'Esperando que autorices en belo…',
        textAlign: TextAlign.center,
        style: sans(17, w: FontWeight.w800, ls: -.02),
      ),
      const SizedBox(height: 6),
      Text(
        'Se abrió belo en otra pestaña. Iniciá sesión, tocá Autorizar y volvé acá: '
        'lo detectamos solos.',
        textAlign: TextAlign.center,
        style: sans(14, color: RamasColors.inkSoft, height: 1.45),
      ),
      const SizedBox(height: 22),
      RamasButton(
        'Ya autoricé',
        onPressed: () => _checkAuthorized(manual: true),
      ),
      const SizedBox(height: 8),
      RamasButton(
        'Abrir belo de nuevo',
        kind: RamasButtonKind.soft,
        onPressed: _authUrl == null ? null : () => openExternal(_authUrl!),
      ),
      if (_authUrl != null) ...[
        const SizedBox(height: 12),
        Center(
          child: TextButton.icon(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              await Clipboard.setData(ClipboardData(text: _authUrl!));
              showNotice(messenger, 'Link copiado. Pegalo en tu navegador.');
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('¿No se abrió? Copiar el link'),
          ),
        ),
      ],
      Center(
        child: TextButton(
          onPressed: _cancelWaiting,
          child: Text('Cancelar', style: sans(14, color: RamasColors.inkSoft)),
        ),
      ),
    ],
  );

  Widget _connectingView() => ListView(
    children: [
      const SizedBox(height: 24),
      const Center(
        child: SizedBox.square(
          dimension: 44,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: RamasColors.violet,
          ),
        ),
      ),
      const SizedBox(height: 18),
      Text(
        'Conectando con belo…',
        textAlign: TextAlign.center,
        style: sans(17, w: FontWeight.w800, ls: -.02),
      ),
      const SizedBox(height: 6),
      Text(
        'Traemos tus saldos y movimientos. Puede tardar unos segundos.',
        textAlign: TextAlign.center,
        style: sans(14, color: RamasColors.inkSoft, height: 1.45),
      ),
      const SizedBox(height: 22),
      const Skeleton(rows: [(1.0, 56.0), (1.0, 56.0)]),
    ],
  );

  Widget _doneView() => ListView(
    padding: const EdgeInsets.only(bottom: 16),
    children: [
      _Banner(_doneMessage ?? 'Tu cuenta de belo quedó conectada.'),
      RamasButton(
        _fromRegistro ? 'Seguir: armar mi plan' : 'Ir al inicio',
        onPressed: () => context.go(_fromRegistro ? '/empezar' : '/inicio'),
      ),
      const SizedBox(height: 8),
      RamasButton(
        'Preguntarle a mi agente',
        kind: RamasButtonKind.soft,
        onPressed: () => showAgentSheet(context, ref),
      ),
    ],
  );

  Widget _connectedView(String? tag) => ListView(
    padding: const EdgeInsets.only(bottom: 16),
    children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: RamasColors.border, width: 1.5),
        ),
        child: Row(
          spacing: 14,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                color: RamasColors.greenSoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.link_rounded, color: RamasColors.green),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'belo conectado',
                    style: sans(16, w: FontWeight.w800, ls: -.02),
                  ),
                  Text(
                    tag ?? 'Ramas lee tu cuenta y te propone movimientos.',
                    style: sans(13, color: RamasColors.inkSoft),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      RamasButton('Sincronizar ahora', loading: _busy, onPressed: _sync),
      const SizedBox(height: 8),
      RamasButton(
        'Preguntarle a mi agente',
        kind: RamasButtonKind.soft,
        onPressed: _busy ? null : () => showAgentSheet(context, ref),
      ),
      const SizedBox(height: 18),
      Center(
        child: TextButton.icon(
          onPressed: _busy ? null : _disconnect,
          style: TextButton.styleFrom(foregroundColor: RamasColors.coralDeep),
          icon: const Icon(Icons.link_off_rounded, size: 18),
          label: Text(
            'Desconectar belo',
            style: sans(14, w: FontWeight.w700, color: RamasColors.coralDeep),
          ),
        ),
      ),
    ],
  );
}

/// Backend sin la integración o sin conexión: explica y deja seguir.
class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.onBack, required this.fromRegistro});
  final VoidCallback onBack;
  final bool fromRegistro;

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      const SizedBox(height: 8),
      Center(
        child: Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(
            color: RamasColors.card,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.hourglass_empty_rounded,
            color: RamasColors.inkSoft,
            size: 28,
          ),
        ),
      ),
      const SizedBox(height: 14),
      Text(
        'Conectar belo todavía no está disponible',
        textAlign: TextAlign.center,
        style: sans(17, w: FontWeight.w800, ls: -.02),
      ),
      const SizedBox(height: 6),
      Text(
        'Estamos terminando la conexión. Mientras tanto, armá y probá tus planes: '
        'cuando esté lista, la vas a encontrar acá.',
        textAlign: TextAlign.center,
        style: sans(14, color: RamasColors.inkSoft, height: 1.45),
      ),
      const SizedBox(height: 20),
      RamasButton(fromRegistro ? 'Seguir' : 'Volver', onPressed: onBack),
    ],
  );
}

class _Banner extends StatelessWidget {
  const _Banner(this.text, {this.error = false});
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: error ? RamasColors.coralSoft : RamasColors.greenSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Icon(
            error ? Icons.error_outline_rounded : Icons.check_circle_rounded,
            color: error ? RamasColors.coralDeep : RamasColors.green,
            size: 20,
          ),
          Expanded(
            child: Text(text, style: sans(14, w: FontWeight.w600, height: 1.4)),
          ),
        ],
      ),
    ),
  );
}
