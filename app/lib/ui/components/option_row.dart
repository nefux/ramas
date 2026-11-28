import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/templates.dart';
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

/// Acceso rápido: tarjeta con ícono redondo y nombre debajo.
class QuickAction extends StatelessWidget {
  const QuickAction(
    this.icon,
    this.label, {
    super.key,
    required this.onTap,
    this.badge = 0,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) => PressScale(
    child: Material(
      color: RamasColors.card,
      borderRadius: BorderRadius.circular(RamasRadius.s),
      child: InkWell(
        borderRadius: BorderRadius.circular(RamasRadius.s),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            spacing: 8,
            children: [
              Badge(
                isLabelVisible: badge > 0,
                label: Text('$badge'),
                backgroundColor: RamasColors.amber,
                textColor: RamasColors.ink,
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: const BoxDecoration(
                    color: RamasColors.violet,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 21, color: RamasColors.cream),
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sans(12.5, w: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Título de sección con acción opcional a la derecha ("Ver todas").
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: sans(17, w: FontWeight.w800, ls: -.03)),
        ),
        if (action != null)
          GestureDetector(
            onTap: onAction,
            child: Text(
              action!,
              style: sans(13.5, w: FontWeight.w600, color: RamasColors.violet),
            ),
          ),
      ],
    ),
  );
}

/// Carrusel de ideas para empezar (como los "Destacados"): violeta con acento lima.
class IdeasCarousel extends StatelessWidget {
  const IdeasCarousel({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 150,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: planTemplates.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (context, i) {
        final t = planTemplates[i];
        return SizedBox(
          width: 230,
          child: PressScale(
            child: Material(
              color: RamasColors.violet,
              borderRadius: BorderRadius.circular(RamasRadius.s),
              child: InkWell(
                borderRadius: BorderRadius.circular(RamasRadius.s),
                onTap: () =>
                    context.push('/plan/rama', extra: (t.rule, t.name)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.name,
                        style: sans(
                          17,
                          w: FontWeight.w800,
                          ls: -.03,
                          color: RamasColors.cream,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Expanded(
                        child: Text(
                          t.why,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: sans(
                            12.5,
                            color: RamasColors.onViolet,
                            height: 1.35,
                          ),
                        ),
                      ),
                      Text(
                        'Probala ›',
                        style: sans(
                          13.5,
                          w: FontWeight.w700,
                          color: RamasColors.lime,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
