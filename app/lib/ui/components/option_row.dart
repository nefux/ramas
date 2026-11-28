import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import 'motion_extra.dart';

/// Ícono en círculo violeta suave (inspirado en Zinli, con la paleta de Ramas).
class RoundIcon extends StatelessWidget {
  const RoundIcon(this.icon, {super.key, this.size = 40});
  final IconData icon;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      color: RamasColors.violetSoft,
      shape: BoxShape.circle,
    ),
    child: Icon(icon, size: size * .5, color: RamasColors.violet),
  );
}

/// Fila de opción: ícono, título, subtítulo y flecha.
class OptionRow extends StatelessWidget {
  const OptionRow(
    this.icon,
    this.title,
    this.subtitle, {
    super.key,
    required this.onTap,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: PressScale(
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RamasRadius.s),
          side: const BorderSide(color: RamasColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              spacing: 12,
              children: [
                RoundIcon(icon),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: sans(15, w: FontWeight.w700, ls: -.02),
                      ),
                      Text(
                        subtitle,
                        style: sans(12.5, color: RamasColors.inkSoft),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: RamasColors.inkSoft,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
