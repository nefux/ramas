import 'package:flutter/material.dart';

import 'motion_extra.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';

enum RamasButtonKind { primary, soft, onViolet, outline }

class RamasButton extends StatelessWidget {
  const RamasButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.kind = RamasButtonKind.primary,
    this.loading = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final RamasButtonKind kind;

  /// Muestra un indicador y no deja tocar de nuevo mientras espera al servidor.
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (kind) {
      RamasButtonKind.primary => (RamasColors.violet, Colors.white),
      RamasButtonKind.soft => (RamasColors.softCream, RamasColors.ink),
      RamasButtonKind.onViolet => (RamasColors.cream, RamasColors.ink),
      RamasButtonKind.outline => (Colors.transparent, RamasColors.cream),
    };
    return PressScale(
      enabled: onPressed != null && !loading,
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: loading ? null : onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: bg,
            foregroundColor: fg,
            minimumSize: const Size.fromHeight(52),
            shape: StadiumBorder(
              side: kind == RamasButtonKind.outline
                  ? BorderSide(
                      color: RamasColors.cream.withValues(alpha: .5),
                      width: 1.5,
                    )
                  : BorderSide.none,
            ),
            textStyle: sans(16, w: FontWeight.w600),
            // Mientras carga conserva sus colores (no se ve "apagado").
            disabledBackgroundColor: loading ? bg : null,
            disabledForegroundColor: loading ? fg : null,
          ),
          child: loading
              ? Semantics(
                  label: '$label, cargando',
                  child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: fg,
                    ),
                  ),
                )
              : Text(label),
        ),
      ),
    );
  }
}
