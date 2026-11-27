import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';

enum RamasButtonKind { primary, soft, onViolet }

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
      RamasButtonKind.onViolet => (RamasColors.cream, RamasColors.violet),
    };
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          minimumSize: const Size.fromHeight(52),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        child: Text(label),
      ),
    );
  }
}
