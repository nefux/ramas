import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';

/// Componentes del panel violeta en escritorio (el `aside` de RamasScaffold).
/// Superficies de crema translúcida sobre violeta, con hover y foco de teclado
/// visibles, porque ahí se usa mouse y Tab.

const _surface = Color(0x1AFFFFF2); // crema al 10 %
const _surfaceHover = Color(0x2EFFFFF2); // crema al 18 %
const _line = Color(0x33FFFFF2);

/// Título de sección + contenido.
class DeskSection extends StatelessWidget {
  const DeskSection(this.label, {super.key, required this.child, this.action});
  final String label;
  final Widget child;

  /// Enlace a la derecha del título ("Ver todo").
  final Widget? action;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(label, style: monoLabel(color: RamasColors.onViolet)),
          ),
          ?action,
        ],
      ),
      const SizedBox(height: 10),
      child,
    ],
  );
}

/// Enlace chico en lima ("Ver todo →").
class DeskLink extends StatelessWidget {
  const DeskLink(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: RamasColors.lime,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      minimumSize: const Size(0, 32),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    child: Text(
      label,
      style: sans(13, w: FontWeight.w700, color: RamasColors.lime),
    ),
  );
}

/// Tarjeta translúcida; tocable si tiene [onTap].
class DeskCard extends StatelessWidget {
  const DeskCard({
    super.key,
    required this.child,
    this.onTap,
    this.selected = false,
    this.padding = const EdgeInsets.all(14),
  });
  final Widget child;
  final VoidCallback? onTap;
  final bool selected;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? RamasColors.cream : _surface,
    borderRadius: BorderRadius.circular(RamasRadius.s),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      hoverColor: selected ? null : _surfaceHover,
      focusColor: _surfaceHover,
      mouseCursor: onTap == null ? null : SystemMouseCursors.click,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// Fila de lista: ícono, título, detalle y algo a la derecha (monto).
class DeskTile extends StatelessWidget {
  const DeskTile({
    super.key,
    required this.icon,
    required this.title,
    this.sub,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.iconColor,
  });
  final IconData icon;
  final String title;
  final String? sub;
  final String? trailing;
  final VoidCallback? onTap;
  final bool selected;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? RamasColors.ink : RamasColors.cream;
    final soft = selected ? RamasColors.inkSoft : RamasColors.onViolet;
    return Semantics(
      selected: selected,
      button: onTap != null,
      child: DeskCard(
        onTap: onTap,
        selected: selected,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          spacing: 12,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: selected ? RamasColors.violetSoft : _surface,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                icon,
                size: 18,
                color: selected
                    ? RamasColors.violet
                    : iconColor ?? RamasColors.cream,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sans(14, w: FontWeight.w700, ls: -.02, color: fg),
                  ),
                  if (sub != null)
                    Text(
                      sub!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sans(12.5, color: soft),
                    ),
                ],
              ),
            ),
            if (trailing != null)
              Text(
                trailing!,
                style: sans(14, w: FontWeight.w700, ls: -.02, color: fg),
              ),
          ],
        ),
      ),
    );
  }
}

/// Cifra destacada con etiqueta (grilla de 2 columnas en el aside).
class DeskStat extends StatelessWidget {
  const DeskStat(this.value, this.label, {super.key, this.color});
  final String value, label;
  final Color? color;

  @override
  Widget build(BuildContext context) => DeskCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: sans(
              24,
              w: FontWeight.w800,
              ls: -.04,
              color: color ?? RamasColors.cream,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: sans(12.5, color: RamasColors.onViolet, height: 1.3),
        ),
      ],
    ),
  );
}

/// Grilla de [DeskStat] en 2 columnas.
class DeskStats extends StatelessWidget {
  const DeskStats(this.stats, {super.key});
  final List<Widget> stats;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = (box.maxWidth - 8) / 2;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final s in stats) SizedBox(width: w, child: s)],
      );
    },
  );
}

/// Pares clave → valor separados por líneas finas.
class DeskKeyValues extends StatelessWidget {
  const DeskKeyValues(this.rows, {super.key});
  final List<(String, String)> rows;
  @override
  Widget build(BuildContext context) => DeskCard(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    child: Column(
      children: [
        for (final (i, (k, v)) in rows.indexed)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: i == 0
                ? null
                : const BoxDecoration(
                    border: Border(top: BorderSide(color: _line)),
                  ),
            child: Row(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(k, style: sans(13, color: RamasColors.onViolet)),
                Expanded(
                  child: Text(
                    v,
                    textAlign: TextAlign.right,
                    style: sans(
                      13,
                      w: FontWeight.w700,
                      color: RamasColors.cream,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Un paso o evento de una línea de tiempo vertical.
class DeskStep {
  const DeskStep(
    this.title, {
    this.sub,
    this.onTap,
    this.current = false,
    this.done = false,
  });
  final String title;
  final String? sub;
  final VoidCallback? onTap;

  /// Es el actual: punto lima y título resaltado.
  final bool current;

  /// Ya pasó: punto lleno.
  final bool done;
}

/// Línea de tiempo vertical: pasos de un flujo o historia de planes.
class DeskTimeline extends StatelessWidget {
  const DeskTimeline(this.steps, {super.key});
  final List<DeskStep> steps;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, s) in steps.indexed)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 22,
                child: Column(
                  children: [
                    Container(
                      width: 2,
                      height: 12,
                      color: i == 0 ? Colors.transparent : _line,
                    ),
                    Container(
                      width: s.current ? 14 : 10,
                      height: s.current ? 14 : 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: s.current
                            ? RamasColors.lime
                            : s.done
                            ? RamasColors.cream
                            : Colors.transparent,
                        border: Border.all(
                          color: s.current
                              ? RamasColors.lime
                              : RamasColors.onViolet,
                          width: 2,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Container(
                        width: 2,
                        color: i == steps.length - 1
                            ? Colors.transparent
                            : _line,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: s.onTap,
                      hoverColor: _surface,
                      mouseCursor: s.onTap == null
                          ? null
                          : SystemMouseCursors.click,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.title,
                              style: sans(
                                14,
                                w: s.current
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                ls: -.02,
                                color: s.current || s.done
                                    ? RamasColors.cream
                                    : RamasColors.onViolet,
                              ),
                            ),
                            if (s.sub != null)
                              Text(
                                s.sub!,
                                style: sans(
                                  12.5,
                                  color: RamasColors.onViolet,
                                  height: 1.35,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

/// Pasos para armar un plan (flujo de /plan/*), los mismos 3 que dice la
/// pastilla "Paso N de 3". [step]: 0 elegir, 1 ajustar, 2 probar y activar.
class PlanStepsAside extends StatelessWidget {
  const PlanStepsAside(this.step, {super.key, this.statusNote});
  final int step;

  /// Nota opcional (p. ej. "Falta ajustar tu idea" cuando no se entendió).
  final String? statusNote;

  static const _steps = [
    (
      'Elegí o escribí tu plan',
      'Una idea sugerida, tus números o con tus palabras.',
    ),
    (
      'Ajustá los números',
      'Cuánto, el límite por movimiento y lo que nunca se toca.',
    ),
    (
      'Probalo y activalo',
      'Mirá qué habría pasado en 6 meses. Después tu agente propone y vos aprobás cada movimiento.',
    ),
  ];

  @override
  Widget build(BuildContext context) => DeskSection(
    'CÓMO SE ARMA UN PLAN',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeskTimeline([
          for (final (i, (t, s)) in _steps.indexed)
            DeskStep(t, sub: s, current: i == step, done: i < step),
        ]),
        if (statusNote != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: RamasColors.amberSoft.withValues(alpha: .16),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: RamasColors.amber.withValues(alpha: .55),
              ),
            ),
            child: Row(
              spacing: 8,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: RamasColors.amber,
                ),
                Expanded(
                  child: Text(
                    statusNote!,
                    style: sans(
                      12.5,
                      w: FontWeight.w600,
                      color: RamasColors.cream,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}
