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
  });
  final String label;
  final VoidCallback? onPressed;
  final RamasButtonKind kind;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (kind) {
      RamasButtonKind.primary => (RamasColors.violet, Colors.white),
      RamasButtonKind.soft => (RamasColors.softCream, RamasColors.ink),
      RamasButtonKind.onViolet => (RamasColors.cream, RamasColors.ink),
      RamasButtonKind.outline => (Colors.transparent, RamasColors.cream),
    };
    return PressScale(
      enabled: onPressed != null,
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: onPressed,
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
          ),
          child: Text(label),
        ),
      ),
    );
  }
}
