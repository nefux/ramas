import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';

/// Logo: tallo + rama (viewBox 48 de la identidad).
class RamasLogo extends StatelessWidget {
  const RamasLogo({super.key, this.size = 40, this.onViolet = true});
  final double size;
  final bool onViolet;

  @override
  Widget build(BuildContext context) {
    final stem = onViolet ? RamasColors.cream : RamasColors.ink;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: Size.square(size),
          painter: LogoPainter(
            stem,
            onViolet ? RamasColors.lime : RamasColors.violet,
          ),
        ),
        SizedBox(width: size * .22),
        Text(
          'ramas',
          style: sans(size * .6, w: FontWeight.w800, ls: -.045, color: stem),
        ),
      ],
    );
  }
}

class LogoPainter extends CustomPainter {
  const LogoPainter(this.stem, this.branch, {this.progress = 1});
  final Color stem, branch;

  /// 0→1: primero se dibuja el tallo, después la rama.
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 48;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7 * s
      ..strokeCap = StrokeCap.round;
    void draw(Path path, double t, Color c) {
      if (t <= 0) return;
      for (final m in path.computeMetrics()) {
        canvas.drawPath(
          m.extractPath(0, m.length * t.clamp(0, 1)),
          p..color = c,
        );
      }
    }

    draw(
      Path()
        ..moveTo(16 * s, 39 * s)
        ..lineTo(16 * s, 9 * s),
      progress * 2,
      stem,
    );
    draw(
      Path()
        ..moveTo(16 * s, 26 * s)
        ..cubicTo(16 * s, 17 * s, 21 * s, 12 * s, 33 * s, 12 * s),
      progress * 2 - 1,
      branch,
    );
  }

  @override
  bool shouldRepaint(LogoPainter o) =>
      o.stem != stem || o.branch != branch || o.progress != progress;
}

/// Etiqueta redonda en mono mayúsculas ("Esperando tu OK", "1 de 2").
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.bg, this.fg = RamasColors.cream});
  final String text;
  final Color? bg;
  final Color fg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: bg ?? RamasColors.cream.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: monoLabel(color: fg),
    ),
  );
}

/// Texto con **negritas** (en violeta por defecto) e *itálicas* limpias.
class RichNote extends StatelessWidget {
  const RichNote(
    this.text, {
    super.key,
    this.style,
    this.bold = RamasColors.violet,
  });
  final String text;
  final TextStyle? style;
  final Color bold;

  static final _inlinePattern = RegExp(r'\*\*(.+?)\*\*|\*([^\s*][^*]*?)\*');

  @override
  Widget build(BuildContext context) {
    final base = style ?? sans(14, height: 1.45);
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in _inlinePattern.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      final boldText = m.group(1);
      final italicText = m.group(2);
      if (boldText != null) {
        spans.add(
          TextSpan(
            text: boldText,
            style: TextStyle(fontWeight: FontWeight.w700, color: bold),
          ),
        );
      } else if (italicText != null) {
        spans.add(
          TextSpan(
            text: italicText,
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
        );
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return Text.rich(TextSpan(style: base, children: spans));
  }
}

/// Cuerpo de hoja inferior: respeta el área segura y se desplaza si no cabe.
class SheetBody extends StatelessWidget {
  const SheetBody({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      child: SingleChildScrollView(child: child),
    ),
  );
}
