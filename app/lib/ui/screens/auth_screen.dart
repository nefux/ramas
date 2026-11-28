import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/api_repository.dart' show UsernameCheck;
import '../../data/app_error.dart';
import '../../state/auth.dart';
import '../../state/providers.dart';
import '../components/brand.dart';
import '../components/ramas_button.dart';
import '../components/states.dart';

/// `/login` y `/registro`: una sola pantalla con selector arriba, así cambiar
/// de "entrar" a "crear cuenta" no te saca de donde estás ni borra lo escrito.
/// Teléfono: marca arriba y tarjeta con el formulario. Escritorio: panel de
/// marca a la izquierda y formulario centrado a la derecha.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, required this.register});
  final bool register;
  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  late bool _register = widget.register;
  bool _busy = false;
  bool _forgotBusy = false;
  bool _demoBusy = false;
  bool _showPass = false;

  /// Disponibilidad del usuario (registro): se consulta al dejar de tipear.
  final _userField = GlobalKey<FormFieldState<String>>();
  Timer? _debounce;
  bool _checking = false;
  UsernameCheck? _check;

  /// Aviso informativo (no error): p. ej. "confirmá tu email".
  String? _info;

  /// Error general (no de un campo): cuenta existente, sin conexión…
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    _email.dispose();
    _pass.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  /// Al tipear el usuario: espera 450 ms sin cambios y pregunta si está libre.
  /// Sin backend (o sin conexión) no muestra nada: la base lo verifica igual.
  void _onUsernameChanged(String value) {
    _debounce?.cancel();
    final name = value.trim().toLowerCase();
    final checker = ref.read(usernameCheckerProvider);
    setState(() {
      _check = null;
      _checking = checker != null && validateUsername(name) == null;
    });
    if (!_checking) return;
    _debounce = Timer(const Duration(milliseconds: 450), () async {
      final result = await checker!(name);
      if (!mounted || _user.text.trim().toLowerCase() != name) return;
      setState(() {
        _checking = false;
        _check = result;
      });
      _userField.currentState?.validate();
    });
  }

  String? _validateUsername(String? v) {
    final format = validateUsername(v);
    if (format != null) return format;
    if (_check != null && !_check!.available) {
      return _check!.reason ?? 'Ese nombre de usuario ya está en uso.';
    }
    return null;
  }

  void _setMode(bool register) {
    if (register == _register || _busy) return;
    setState(() {
      _register = register;
      _error = null;
      _info = null;
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _error = null;
      _info = null;
    });
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _busy = true);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final session = ref.read(sessionProvider.notifier);
    try {
      if (_register) {
        final signedIn = await session.signUp(
          username: _user.text,
          email: _email.text,
          password: _pass.text,
        );
        if (!signedIn) {
          // El proyecto pide confirmar el email: queda listo para entrar.
          if (mounted) {
            setState(() {
              _register = false;
              _info =
                  'Te mandamos un email a ${_email.text.trim()} para confirmar tu cuenta. '
                  'Cuando lo confirmes, entrá acá.';
            });
          }
          return;
        }
      } else {
        await session.signIn(email: _email.text, password: _pass.text);
      }
      TextInput.finishAutofillContext(); // el navegador ofrece guardar la clave
      refreshAll(ref);
      final u = ref.read(sessionProvider).value;
      if (_register) {
        // Recién creada: la llevamos a armar su primer plan.
        router.go('/empezar');
      } else {
        router.go('/inicio');
        showNotice(messenger, 'Hola de nuevo, ${u?.handle ?? ''}.');
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = AppError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    if (_busy || _forgotBusy) return;
    if (validateEmail(_email.text) != null) {
      setState(
        () => _error = 'Escribí tu email arriba y te ayudamos a recuperarla.',
      );
      return;
    }
    setState(() {
      _forgotBusy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(sessionProvider.notifier).resetPassword(_email.text);
      if (!mounted) return;
      showNotice(
        messenger,
        'Si hay una cuenta con ese email, te mandamos un enlace para crear una contraseña nueva.',
      );
    } on Object catch (e) {
      if (mounted) setState(() => _error = AppError.from(e).message);
    } finally {
      if (mounted) setState(() => _forgotBusy = false);
    }
  }

  Future<void> _tryDemo() async {
    if (_demoBusy) return;
    setState(() => _demoBusy = true);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (ref.read(sessionProvider).value != null) {
        await ref.read(sessionProvider.notifier).signOut();
      }
      final s = await ref.read(dataSourceProvider.notifier).connect();
      if (!mounted) return;
      refreshAll(ref);
      router.go('/inicio');
      if (s.isFallback) {
        showNotice(
          messenger,
          '${s.fallbackReason} Mientras tanto, usás una cuenta de ejemplo en este teléfono.',
          error: true,
        );
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = AppError.from(e).message);
    } finally {
      if (mounted) setState(() => _demoBusy = false);
    }
  }

  void _back() => context.canPop() ? context.pop() : context.go('/');

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: RamasColors.violet,
    body: LayoutBuilder(
      builder: (context, box) =>
          box.maxWidth >= 900 ? _desktop(box) : _phone(box),
    ),
  );

  // ---------------------------------------------------------------------------
  // Teléfono y tablet: marca arriba, tarjeta crema con el formulario.
  // ---------------------------------------------------------------------------
  Widget _phone(BoxConstraints box) => SafeArea(
    bottom: false,
    child: SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: box.maxHeight - MediaQuery.paddingOf(context).top,
        ),
        child: IntrinsicHeight(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 22, 0),
                child: Row(
                  children: [
                    _BackButton(onTap: _back),
                    const Spacer(),
                    const RamasLogo(size: 26),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(26, 22, 26, 26),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: _Hero(register: _register),
                  ),
                ),
              ),
              Expanded(
                child: Container(
                  decoration: const BoxDecoration(
                    color: RamasColors.cream,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(RamasRadius.m),
                    ),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    20,
                    20,
                    20 + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: _formBody(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  // ---------------------------------------------------------------------------
  // Escritorio: panel de marca (izquierda) + formulario centrado (derecha).
  // ---------------------------------------------------------------------------
  Widget _desktop(BoxConstraints box) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(flex: 5, child: _BrandPanel(onBack: _back)),
      Expanded(
        flex: 4,
        child: ColoredBox(
          color: RamasColors.cream,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 40),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _register ? 'Creá tu cuenta' : 'Iniciá sesión',
                      style: h3(color: RamasColors.ink, size: 32),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _register
                          ? 'Tus planes quedan guardados y los ves desde cualquier dispositivo.'
                          : 'Qué bueno verte de nuevo.',
                      style: sans(15, color: RamasColors.inkSoft, height: 1.4),
                    ),
                    const SizedBox(height: 24),
                    _formBody(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );

  // ---------------------------------------------------------------------------
  // Formulario (compartido)
  // ---------------------------------------------------------------------------
  Widget _formBody() => Form(
    key: _form,
    autovalidateMode: AutovalidateMode.onUserInteraction,
    child: AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ModeSwitch(register: _register, onChanged: _setMode),
          const SizedBox(height: 20),
          if (_error != null) _ErrorBanner(_error!),
          if (_info != null) _InfoBanner(_info!),
          // El usuario aparece/desaparece sin saltos al cambiar de modo.
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_register
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: _Field(
                      fieldKey: _userField,
                      label: 'Nombre de usuario',
                      controller: _user,
                      hint: 'ana_perez',
                      helper: _check?.available == true
                          ? '¡Está disponible!'
                          : 'Así te mostramos en la app.',
                      helperColor: _check?.available == true
                          ? RamasColors.green
                          : null,
                      prefix: '@',
                      validator: _validateUsername,
                      onChanged: _onUsernameChanged,
                      autofill: const [AutofillHints.newUsername],
                      suffix: _checking
                          ? const Padding(
                              padding: EdgeInsets.all(14),
                              child: SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: RamasColors.violet,
                                ),
                              ),
                            )
                          : _check?.available == true
                          ? const Icon(
                              Icons.check_circle_rounded,
                              color: RamasColors.green,
                            )
                          : null,
                      formatters: [
                        FilteringTextInputFormatter.allow(usernameChars),
                        // Como la base: siempre en minúsculas.
                        TextInputFormatter.withFunction(
                          (_, v) => v.copyWith(text: v.text.toLowerCase()),
                        ),
                        LengthLimitingTextInputFormatter(20),
                      ],
                    ),
                  ),
          ),
          _Field(
            label: 'Email',
            controller: _email,
            hint: 'vos@ejemplo.com',
            icon: Icons.mail_outline_rounded,
            keyboard: TextInputType.emailAddress,
            validator: validateEmail,
            autofill: const [AutofillHints.email],
          ),
          const SizedBox(height: 14),
          _Field(
            label: 'Contraseña',
            controller: _pass,
            hint: _register ? 'Al menos 8 caracteres' : 'Tu contraseña',
            icon: Icons.lock_outline_rounded,
            obscure: !_showPass,
            last: true,
            onSubmit: _submit,
            validator: (v) => validatePassword(v, creating: _register),
            autofill: [
              _register ? AutofillHints.newPassword : AutofillHints.password,
            ],
            suffix: IconButton(
              tooltip: _showPass ? 'Ocultar contraseña' : 'Mostrar contraseña',
              onPressed: () => setState(() => _showPass = !_showPass),
              icon: Icon(
                _showPass
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                color: RamasColors.inkSoft,
              ),
            ),
          ),
          if (_register)
            ListenableBuilder(
              listenable: _pass,
              builder: (context, _) => _PasswordRules(_pass.text),
            )
          else
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _busy || _forgotBusy ? null : _forgot,
                child: Text(
                  _forgotBusy
                      ? 'Enviando enlace…'
                      : '¿Olvidaste tu contraseña?',
                  style: sans(
                    13.5,
                    w: FontWeight.w600,
                    color: RamasColors.violet,
                  ),
                ),
              ),
            ),
          SizedBox(height: _register ? 22 : 8),
          RamasButton(
            _register ? 'Crear mi cuenta' : 'Entrar',
            loading: _busy,
            onPressed: _submit,
          ),
          const SizedBox(height: 18),
          Row(
            spacing: 12,
            children: [
              const Expanded(child: Divider(color: RamasColors.border)),
              Text('o', style: sans(13, color: RamasColors.inkSoft)),
              const Expanded(child: Divider(color: RamasColors.border)),
            ],
          ),
          const SizedBox(height: 14),
          RamasButton(
            'Probar sin cuenta',
            kind: RamasButtonKind.soft,
            loading: _demoBusy,
            onPressed: _busy ? null : _tryDemo,
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.shield_outlined,
                  size: 14,
                  color: RamasColors.inkSoft,
                ),
              ),
              Flexible(
                child: Text(
                  realAuth
                      ? 'Tu cuenta queda guardada y podés entrar desde cualquier dispositivo.'
                      : 'Versión de prueba: la cuenta queda guardada solo en este dispositivo.',
                  textAlign: TextAlign.center,
                  style: sans(12, color: RamasColors.inkSoft, height: 1.4),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Título de la pantalla en teléfono: mismo acento lima que la bienvenida.
class _Hero extends StatelessWidget {
  const _Hero({required this.register});
  final bool register;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220),
    layoutBuilder: (cur, prev) =>
        Stack(alignment: Alignment.topLeft, children: [...prev, ?cur]),
    child: Column(
      key: ValueKey(register),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            style: h3(size: 36),
            children: [
              TextSpan(text: register ? 'Creá tu cuenta\n' : 'Hola\n'),
              TextSpan(
                text: register ? 'en un minuto.' : 'de nuevo.',
                style: const TextStyle(color: RamasColors.lime),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          register
              ? 'Guardá tus planes y probalos antes de usar tu plata.'
              : 'Entrá para ver tus planes y lo que espera tu OK.',
          style: sans(15, color: RamasColors.onViolet, height: 1.45),
        ),
      ],
    ),
  );
}

/// Escritorio: la promesa de la app, grande, con el logo de fondo.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel({required this.onBack});
  final VoidCallback onBack;

  static const _points = [
    (Icons.insights_rounded, 'Probás tu plan con tus últimos 6 meses.'),
    (Icons.verified_user_outlined, 'Nada se mueve sin tu OK.'),
    (Icons.call_split_rounded, 'Comparás variantes antes de decidir.'),
  ];

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      children: [
        Positioned(
          right: -120,
          bottom: -140,
          child: Opacity(
            opacity: .14,
            child: CustomPaint(
              size: const Size.square(560),
              painter: LogoPainter(Colors.transparent, RamasColors.lime),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(48, 32, 48, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _BackButton(onTap: onBack),
                  const SizedBox(width: 16),
                  const RamasLogo(size: 32),
                ],
              ),
              const Spacer(),
              Text.rich(
                TextSpan(
                  style: h3(size: 56),
                  children: const [
                    TextSpan(text: 'Probá tu plan\n'),
                    TextSpan(
                      text: 'antes de usar\ntu plata.',
                      style: TextStyle(color: RamasColors.lime),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              for (final (icon, text) in _points)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    spacing: 14,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: RamasColors.cream.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(icon, color: RamasColors.lime, size: 20),
                      ),
                      Flexible(
                        child: Text(
                          text,
                          style: sans(
                            16,
                            w: FontWeight.w600,
                            color: RamasColors.cream,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const Spacer(flex: 2),
              Text(
                'Una función pensada para vivir dentro de belo.',
                style: sans(13, color: RamasColors.onViolet),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Volver',
    style: IconButton.styleFrom(
      backgroundColor: RamasColors.cream.withValues(alpha: .14),
      foregroundColor: RamasColors.cream,
    ),
    onPressed: onTap,
    icon: const Icon(Icons.arrow_back_rounded),
  );
}

/// Selector "Iniciar sesión | Crear cuenta" con la opción elegida en blanco.
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.register, required this.onChanged});
  final bool register;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: RamasColors.softCream,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      children: [
        for (final (value, label) in [
          (false, 'Iniciar sesión'),
          (true, 'Crear cuenta'),
        ])
          Expanded(
            child: Semantics(
              button: true,
              selected: register == value,
              child: GestureDetector(
                onTap: () => onChanged(value),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    decoration: BoxDecoration(
                      color: register == value ? Colors.white : null,
                      borderRadius: BorderRadius.circular(99),
                      boxShadow: register == value
                          ? const [
                              BoxShadow(
                                color: Color(0x14000000),
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: sans(
                        14.5,
                        w: register == value
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: register == value
                            ? RamasColors.ink
                            : RamasColors.inkSoft,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Campo con etiqueta arriba (no flotante: se lee mejor) y estilo de la app.
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    required this.validator,
    required this.autofill,
    this.hint,
    this.helper,
    this.helperColor,
    this.fieldKey,
    this.onChanged,
    this.prefix,
    this.icon,
    this.suffix,
    this.keyboard,
    this.obscure = false,
    this.last = false,
    this.onSubmit,
    this.formatters,
  });
  final String label;
  final TextEditingController controller;
  final FormFieldValidator<String> validator;
  final List<String> autofill;
  final String? hint, helper, prefix;
  final Color? helperColor;
  final GlobalKey<FormFieldState<String>>? fieldKey;
  final ValueChanged<String>? onChanged;
  final IconData? icon;
  final Widget? suffix;
  final TextInputType? keyboard;
  final bool obscure, last;
  final VoidCallback? onSubmit;
  final List<TextInputFormatter>? formatters;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: c, width: w),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: sans(13.5, w: FontWeight.w700, ls: -.01)),
        const SizedBox(height: 6),
        TextFormField(
          key: fieldKey,
          controller: controller,
          onChanged: onChanged,
          validator: validator,
          obscureText: obscure,
          keyboardType: keyboard,
          autofillHints: autofill,
          autocorrect: false,
          enableSuggestions: !obscure && keyboard != TextInputType.emailAddress,
          inputFormatters: formatters,
          textInputAction: last ? TextInputAction.done : TextInputAction.next,
          onFieldSubmitted: last && onSubmit != null
              ? (_) => onSubmit!()
              : null,
          style: sans(16, w: FontWeight.w600),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: sans(
              16,
              color: RamasColors.inkSoft.withValues(alpha: .7),
            ),
            helperText: helper,
            helperStyle: sans(
              12.5,
              w: helperColor == null ? FontWeight.w500 : FontWeight.w700,
              color: helperColor ?? RamasColors.inkSoft,
            ),
            errorStyle: sans(
              12.5,
              w: FontWeight.w600,
              color: RamasColors.coralDeep,
            ),
            errorMaxLines: 2,
            // "@" o ícono siempre visibles a la izquierda.
            prefixIcon: prefix != null
                ? Padding(
                    padding: const EdgeInsets.only(left: 16, right: 4),
                    child: Text(
                      prefix!,
                      style: sans(
                        17,
                        w: FontWeight.w800,
                        color: RamasColors.violet,
                      ),
                    ),
                  )
                : icon != null
                ? Icon(icon, size: 20, color: RamasColors.violet)
                : null,
            prefixIconConstraints: prefix != null
                ? const BoxConstraints()
                : const BoxConstraints(minWidth: 48, minHeight: 48),
            suffixIcon: suffix,
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 16,
            ),
            border: border(RamasColors.border, 1.5),
            enabledBorder: border(RamasColors.border, 1.5),
            focusedBorder: border(RamasColors.violet, 2),
            errorBorder: border(RamasColors.coralDeep, 1.5),
            focusedErrorBorder: border(RamasColors.coralDeep, 2),
          ),
        ),
      ],
    );
  }
}

/// Reglas de la contraseña nueva, que se tildan mientras escribís.
class _PasswordRules extends StatelessWidget {
  const _PasswordRules(this.value);
  final String value;

  @override
  Widget build(BuildContext context) {
    final rules = [
      ('8 caracteres o más', value.length >= 8),
      (
        'Letras y números',
        RegExp('[A-Za-z]').hasMatch(value) && RegExp('[0-9]').hasMatch(value),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 14,
        runSpacing: 6,
        children: [
          for (final (text, ok) in rules)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Icon(
                  ok
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked,
                  size: 16,
                  color: ok ? RamasColors.green : RamasColors.inkSoft,
                ),
                Text(
                  text,
                  style: sans(
                    12.5,
                    w: ok ? FontWeight.w600 : FontWeight.w500,
                    color: ok ? RamasColors.ink : RamasColors.inkSoft,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: RamasColors.coralSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: RamasColors.coralDeep,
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

class _InfoBanner extends StatelessWidget {
  const _InfoBanner(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: RamasColors.violetSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          const Icon(
            Icons.mark_email_read_outlined,
            color: RamasColors.violet,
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
