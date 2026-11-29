import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import 'motion.dart';
import 'motion_extra.dart';

const _noTitles = AxisTitles(sideTitles: SideTitles(showTitles: false));
final _tipStyle = sans(13, color: RamasColors.cream, height: 1.45);

Widget _month(List<String> m, double v) {
  final i = v.round();
  if ((v - i).abs() > .01 || i < 0 || i >= m.length) {
    return const SizedBox.shrink();
  }
  return Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(m[i], style: monoLabel()),
  );
}

/// Colores de las ramas comparadas (la principal es violeta).
const branchColors = [RamasColors.green, RamasColors.inkSoft];

/// Línea "lo que hiciste" vs "con tu plan", con tooltip al tocar. [others] son
/// otras ramas para comparar (punteadas, hasta 2).
class PlanLineChart extends StatelessWidget {
  const PlanLineChart(this.r, {super.key, this.others = const []});
  final PlanResult r;
  final List<(String, List<num>, Color)> others;

  // Rango del eje redondeado a 200 para que quepan ambas líneas.
  double get _lo => (_all.reduce(math.min) / 200).floor() * 200;
  double get _hi {
    final hi = (_all.reduce(math.max) / 200).ceil() * 200;
    return hi <= _lo ? _lo + 200 : hi.toDouble();
  }

  List<double> get _all => [
    for (final v in [...r.hecho, ...r.conPlan, for (final o in others) ...o.$2])
      v.toDouble(),
  ];

  LineChartBarData _bar(
    List<num> v,
    Color c,
    double t, {
    bool dashed = false,
  }) => LineChartBarData(
    dashArray: dashed ? const [6, 4] : null,
    spots: [
      for (var i = 0; i < v.length; i++)
        FlSpot(i.toDouble(), _lo + (v[i] - _lo) * t),
    ],
    color: c,
    barWidth: 2,
    dotData: FlDotData(
      checkToShowDot: (s, _) => s.x == v.length - 1,
      getDotPainter: (_, _, _, _) => FlDotCirclePainter(
        radius: 5,
        color: c,
        strokeColor: RamasColors.cream,
        strokeWidth: 2,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Grow(
    builder: (t) => AspectRatio(
      aspectRatio: 1.35,
      child: Padding(
        padding: const EdgeInsets.only(right: 16),
        child: LineChart(
          duration: Duration.zero,
          LineChartData(
            minX: 0,
            maxX: 5,
            minY: _lo,
            maxY: _hi,
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: 200,
              getDrawingHorizontalLine: (_) =>
                  const FlLine(color: RamasColors.border, strokeWidth: 1),
            ),
            titlesData: FlTitlesData(
              topTitles: _noTitles,
              rightTitles: _noTitles,
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 52,
                  interval: 200,
                  getTitlesWidget: (v, _) => Text(dots(v), style: monoLabel()),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  interval: 1,
                  reservedSize: 28,
                  getTitlesWidget: (v, _) => _month(r.months, v),
                ),
              ),
            ),
            betweenBarsData: [
              BetweenBarsData(
                fromIndex: 0,
                toIndex: 1,
                color: RamasColors.violet.withValues(alpha: .08),
              ),
            ],
            lineBarsData: [
              _bar(r.hecho, RamasColors.ochre, t),
              _bar(r.conPlan, RamasColors.violet, t),
              for (final o in others) _bar(o.$2, o.$3, t, dashed: true),
            ],
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                getTooltipColor: (_) => RamasColors.ink,
                tooltipBorderRadius: BorderRadius.circular(14),
                tooltipPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipItems: (spots) => [
                  for (final s in spots)
                    s.barIndex == 0
                        ? LineTooltipItem(
                            '${r.months[s.spotIndex]}\n',
                            _tipStyle.copyWith(fontWeight: FontWeight.w700),
                            textAlign: TextAlign.left,
                            children: [
                              TextSpan(
                                text: '— ',
                                style: _tipStyle.copyWith(
                                  color: RamasColors.violetSoft,
                                ),
                              ),
                              TextSpan(
                                text:
                                    'Con tu plan  ${money(r.conPlan[s.spotIndex])}\n',
                                style: _tipStyle,
                              ),
                              TextSpan(
                                text: '— ',
                                style: _tipStyle.copyWith(
                                  color: RamasColors.ochre,
                                ),
                              ),
                              TextSpan(
                                text:
                                    '${r.baselineLabel}  ${money(r.hecho[s.spotIndex])}\n',
                                style: _tipStyle,
                              ),
                              for (final o in others) ...[
                                TextSpan(
                                  text: '— ',
                                  style: _tipStyle.copyWith(
                                    color: o.$3 == RamasColors.inkSoft
                                        ? RamasColors.border
                                        : RamasColors.greenSoft,
                                  ),
                                ),
                                TextSpan(
                                  text:
                                      '${o.$1}  ${money(o.$2[s.spotIndex])}\n',
                                  style: _tipStyle,
                                ),
                              ],
                              TextSpan(
                                text:
                                    'Diferencia  ${money(r.diff[s.spotIndex], signed: true)}',
                                style: _tipStyle.copyWith(
                                  color: r.diff[s.spotIndex] < 0
                                      ? RamasColors.coral
                                      : RamasColors.lime,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          )
                        : null,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Mini línea lima sobre violeta (ganancia acumulada).
class Sparkline extends StatelessWidget {
  const Sparkline(this.values, {super.key});
  final List<num> values;
  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return const SizedBox(width: 120, height: 50);
    return SizedBox(
      width: 120,
      height: 50,
      child: LineChart(
        LineChartData(
          minY: math.min(0, values.reduce(math.min).toDouble()),
          maxY: math.max(1, values.reduce(math.max).toDouble() * 1.1),
          titlesData: const FlTitlesData(show: false),
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          lineTouchData: const LineTouchData(enabled: false),
          lineBarsData: [
            LineChartBarData(
              spots: [
                for (var i = 0; i < values.length; i++)
                  FlSpot(i.toDouble(), values[i].toDouble()),
              ],
              color: RamasColors.lime,
              barWidth: 2.5,
              dotData: FlDotData(
                checkToShowDot: (s, _) => s.x == values.length - 1,
                getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                  radius: 5,
                  color: RamasColors.lime,
                  strokeColor: RamasColors.violet,
                  strokeWidth: 2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Columnas mes a mes: arriba ganó, abajo perdió.
class MonthlyDiffChart extends StatelessWidget {
  const MonthlyDiffChart(this.r, {super.key});
  final PlanResult r;

  @override
  Widget build(BuildContext context) {
    final d = r.monthly;
    return Grow(
      builder: (t) => AspectRatio(
        aspectRatio: 1.4,
        child: BarChart(
          duration: Duration.zero,
          BarChartData(
            minY: math.min(0, d.reduce(math.min).toDouble()) * 1.3 - 5,
            maxY: math.max(0, d.reduce(math.max).toDouble()) * 1.25 + 5,
            alignment: BarChartAlignment.spaceAround,
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: _noTitles,
              leftTitles: _noTitles,
              rightTitles: _noTitles,
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 28,
                  getTitlesWidget: (v, _) => _month(r.months, v),
                ),
              ),
            ),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => RamasColors.ink,
                tooltipBorderRadius: BorderRadius.circular(14),
                tooltipPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipItem: (g, _, rod, _) => BarTooltipItem(
                  '${r.months[g.x]}\n${rod.toY >= 0 ? 'ganó' : 'perdió'} ${money(rod.toY.abs())}',
                  _tipStyle,
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < d.length; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: d[i] * t,
                      width: 24,
                      color: d[i] >= 0 ? RamasColors.violet : RamasColors.coral,
                      borderRadius: d[i] >= 0
                          ? const BorderRadius.vertical(top: Radius.circular(4))
                          : const BorderRadius.vertical(
                              bottom: Radius.circular(4),
                            ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Barras horizontales divergentes: qué pasa si el dólar cambia.
class ScenarioBars extends StatelessWidget {
  const ScenarioBars(this.items, {super.key});
  final List<(String, num)> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Grow(
      builder: (t) => LayoutBuilder(
        builder: (context, box) {
          // Reserva espacio real para las etiquetas de monto a ambos lados.
          final vs = [for (final (_, v) in items) v.toDouble()];
          final posMax = math.max(0.0, vs.reduce(math.max));
          final negMin = math.min(0.0, vs.reduce(math.min));
          const labelPad = 76.0;
          final leftPad = negMin < 0 ? labelPad : 0.0;
          final rightPad = posMax > 0 ? labelPad : 0.0;
          final span = math.max(1.0, posMax - negMin);
          final avail = math.max(40.0, box.maxWidth - leftPad - rightPad);
          final scale = avail / span;
          final w = box.maxWidth;
          final x0 = leftPad + (-negMin) * scale;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (name, v) in items) ...[
                Text(name, style: sans(13, w: FontWeight.w600)),
                const SizedBox(height: 6),
                SizedBox(
                  height: 22,
                  child: Stack(
                    children: [
                      Positioned(
                        left: v >= 0 ? x0 : x0 - v.abs() * t * scale,
                        width: v.abs() * t * scale,
                        top: 0,
                        bottom: 0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: v >= 0
                                ? RamasColors.violet
                                : RamasColors.coral,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      Positioned(
                        left: v >= 0 ? x0 + v.abs() * t * scale + 8 : null,
                        right: v < 0
                            ? w - (x0 - v.abs() * t * scale) + 8
                            : null,
                        top: 3,
                        child: Text(
                          money(v, signed: true),
                          style: sans(12, w: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
            ],
          );
        },
      ),
    );
  }
}

class LegendDot extends StatelessWidget {
  const LegendDot(this.color, this.text, {super.key});
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
        ),
      ),
      Text(text, style: sans(13.5)),
    ],
  );
}

/// Dona "Dónde está tu plata": crece al aparecer; tocar un tramo o la leyenda lo resalta.
class MoneyDonut extends StatefulWidget {
  const MoneyDonut(this.parts, {super.key, this.hidden = false});

  /// Montos ocultos (el ojo de Inicio): se desenfocan, el % sigue visible.
  final bool hidden;

  /// (etiqueta, valor en dólares para el %, color, monto a mostrar en su moneda).
  final List<(String, num, Color, String)> parts;
  @override
  State<MoneyDonut> createState() => _MoneyDonutState();
}

class _MoneyDonutState extends State<MoneyDonut> {
  int? _sel;

  @override
  Widget build(BuildContext context) {
    final parts = widget.parts;
    final total = parts.fold<num>(0, (a, p) => a + p.$2);
    // Sin selección, el centro muestra el tramo más grande.
    var big = 0;
    for (var i = 1; i < parts.length; i++) {
      if (parts[i].$2 > parts[big].$2) big = i;
    }
    final shown = _sel ?? big;
    final pct = total == 0 ? 0 : (parts[shown].$2 / total * 100).round();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: RamasColors.border),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('DÓNDE ESTÁ TU PLATA', style: monoLabel()),
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox.square(
                dimension: 128,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Semantics(
                      label: [
                        for (final p in parts)
                          '${p.$1} ${total == 0 ? 0 : (p.$2 / total * 100).round()} %',
                      ].join(', '),
                      child: Grow(
                        ms: 900,
                        builder: (t) => PieChart(
                          duration: const Duration(milliseconds: 200),
                          PieChartData(
                            startDegreeOffset: -90,
                            sectionsSpace: 3,
                            centerSpaceRadius: 40,
                            pieTouchData: PieTouchData(
                              touchCallback: (e, r) {
                                if (total == 0) return;
                                final i =
                                    r?.touchedSection?.touchedSectionIndex;
                                if (e is FlTapUpEvent &&
                                    i != null &&
                                    i >= 0 &&
                                    i < parts.length) {
                                  setState(() => _sel = _sel == i ? null : i);
                                }
                              },
                            ),
                            sections: [
                              if (total == 0)
                                PieChartSectionData(
                                  value: 1,
                                  color: RamasColors.border,
                                  radius: 18,
                                  showTitle: false,
                                )
                              else ...[
                                for (var i = 0; i < parts.length; i++)
                                  PieChartSectionData(
                                    value: parts[i].$2 * t,
                                    color: parts[i].$3.withValues(
                                      alpha: _sel == null || _sel == i
                                          ? 1
                                          : .35,
                                    ),
                                    radius: i == shown ? 22 : 18,
                                    showTitle: false,
                                  ),
                                // Relleno transparente mientras la dona "se dibuja".
                                if (t < 1)
                                  PieChartSectionData(
                                    value: total * (1 - t),
                                    color: Colors.transparent,
                                    radius: 18,
                                    showTitle: false,
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: motion(context, 200),
                      child: total == 0
                          ? Column(
                              key: const ValueKey('empty'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.hidden ? '•••' : 'US\$0',
                                  style: sans(18, w: FontWeight.w800, ls: -.04),
                                ),
                                Text(
                                  'sin saldo',
                                  style: sans(11.5, color: RamasColors.inkSoft),
                                ),
                              ],
                            )
                          : Column(
                              key: ValueKey(shown),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '$pct %',
                                  style: sans(20, w: FontWeight.w800, ls: -.04),
                                ),
                                Text(
                                  parts[shown].$1.toLowerCase(),
                                  style: sans(11.5, color: RamasColors.inkSoft),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  children: [
                    for (var i = 0; i < parts.length; i++)
                      Material(
                        color: _sel == i
                            ? RamasColors.card
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () =>
                              setState(() => _sel = _sel == i ? null : i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            child: Row(
                              spacing: 8,
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: parts[i].$3,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                                // Etiqueta arriba y monto abajo: los pesos tienen muchas cifras.
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${parts[i].$1} · ${total == 0 ? 0 : (parts[i].$2 / total * 100).round()} %',
                                        style: sans(
                                          12.5,
                                          color: RamasColors.inkSoft,
                                        ),
                                      ),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Masked(
                                          hidden: widget.hidden,
                                          text: parts[i].$4,
                                          style: sans(
                                            15,
                                            w: FontWeight.w700,
                                            ls: -.02,
                                          ),
                                          child: Text(
                                            parts[i].$4,
                                            style: sans(
                                              15,
                                              w: FontWeight.w700,
                                              ls: -.02,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Paso "lindo" para el eje: 10, 20, 25, 50, 100, 200…
double _niceStep(double range) {
  if (range <= 0) return 10;
  final raw = range / 4;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  for (final m in const [1.0, 2.0, 2.5, 5.0, 10.0]) {
    if (raw <= m * mag) return m * mag;
  }
  return 10 * mag;
}

/// Ancho reservado a la izquierda: [PlanImpactChart] y [RateStrip] lo comparten
/// para que los meses queden alineados en columna.
const _leftReserved = 56.0;

/// "Qué habría pasado": la diferencia acumulada frente a lo que hiciste.
/// El cero es "lo que hiciste"; violeta = el plan suma, coral = resta. Los puntos
/// marcan los meses en que el plan movió plata. [others]: otras ramas
/// comparadas (nombre, diferencia acumulada, color).
class PlanImpactChart extends StatelessWidget {
  const PlanImpactChart(this.r, {super.key, this.others = const []});
  final PlanResult r;
  final List<(String, List<num>, Color)> others;

  List<double> get _all => [
    0,
    for (final v in r.diff) v.toDouble(),
    for (final o in others)
      for (final v in o.$2) v.toDouble(),
  ];

  @override
  Widget build(BuildContext context) {
    final lo = _all.reduce(math.min), hi = _all.reduce(math.max);
    final step = _niceStep(math.max(hi - lo, 20));
    final minY = (lo / step).floor() * step;
    final maxY = math.max((hi / step).ceil() * step, minY + step);
    final ended = r.diff.isEmpty ? 0 : r.diff.last;
    final lineColor = ended < 0 ? RamasColors.coral : RamasColors.violet;
    final acted = {
      for (var i = 0; i < r.steps.length; i++)
        if (r.steps[i].action != null) i,
    };

    LineChartBarData bar(List<num> v, Color c, double t, {bool main = false}) =>
        LineChartBarData(
          spots: [
            for (var i = 0; i < v.length; i++)
              FlSpot(i.toDouble(), v[i].toDouble() * t),
          ],
          color: c,
          barWidth: main ? 3 : 2,
          isCurved: false,
          dashArray: main ? null : const [6, 4],
          belowBarData: main
              ? BarAreaData(
                  show: true,
                  applyCutOffY: true,
                  cutOffY: 0,
                  color: RamasColors.violet.withValues(alpha: .12),
                )
              : BarAreaData(show: false),
          aboveBarData: main
              ? BarAreaData(
                  show: true,
                  applyCutOffY: true,
                  cutOffY: 0,
                  color: RamasColors.coral.withValues(alpha: .12),
                )
              : BarAreaData(show: false),
          dotData: FlDotData(
            show: main,
            checkToShowDot: (s, _) =>
                acted.contains(s.x.toInt()) || s.x == v.length - 1,
            getDotPainter: (s, _, _, _) => FlDotCirclePainter(
              radius: s.x == v.length - 1 ? 5.5 : 4,
              color: acted.contains(s.x.toInt()) ? c : RamasColors.cream,
              strokeColor: s.x == v.length - 1 ? RamasColors.cream : c,
              strokeWidth: 2,
            ),
          ),
        );

    return Grow(
      builder: (t) => AspectRatio(
        aspectRatio: 1.6,
        child: Padding(
          padding: const EdgeInsets.only(right: 16, top: 8),
          child: LineChart(
            duration: Duration.zero,
            LineChartData(
              minX: -0.5,
              maxX: r.months.length - 0.5,
              minY: minY,
              maxY: maxY,
              borderData: FlBorderData(show: false),
              gridData: FlGridData(
                drawVerticalLine: false,
                horizontalInterval: step,
                getDrawingHorizontalLine: (v) => FlLine(
                  color: v == 0 ? RamasColors.ochre : RamasColors.border,
                  strokeWidth: v == 0 ? 1.5 : 1,
                  dashArray: v == 0 ? const [5, 4] : null,
                ),
              ),
              extraLinesData: ExtraLinesData(
                horizontalLines: [
                  HorizontalLine(
                    y: 0,
                    color: Colors.transparent,
                    label: HorizontalLineLabel(
                      show: true,
                      alignment: ended >= 0
                          ? Alignment.bottomRight
                          : Alignment.topRight,
                      padding: const EdgeInsets.only(
                        right: 4,
                        top: 4,
                        bottom: 4,
                      ),
                      style: monoLabel(color: RamasColors.ochre, size: 11),
                      labelResolver: (_) => r.baselineLabel.toUpperCase(),
                    ),
                  ),
                ],
              ),
              titlesData: FlTitlesData(
                topTitles: _noTitles,
                rightTitles: _noTitles,
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: _leftReserved,
                    interval: step,
                    getTitlesWidget: (v, _) => Text(
                      v == 0 ? '0' : money(v, signed: true),
                      style: monoLabel(size: 11),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: 1,
                    reservedSize: 26,
                    getTitlesWidget: (v, _) => _month(r.months, v),
                  ),
                ),
              ),
              lineBarsData: [
                bar(r.diff, lineColor, t, main: true),
                for (final o in others) bar(o.$2, o.$3, t),
              ],
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => RamasColors.ink,
                  tooltipBorderRadius: BorderRadius.circular(14),
                  tooltipPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  maxContentWidth: 240,
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipItems: (spots) => [
                    for (final s in spots)
                      s.barIndex == 0 ? _tip(s.spotIndex) : null,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  LineTooltipItem _tip(int i) {
    final step = i < r.steps.length ? r.steps[i] : null;
    final acc = r.diff[i];
    String pct(num p) => p == 0
        ? ''
        : ' (${p > 0 ? '+' : '−'}${p.abs().toStringAsFixed(p.abs() < 10 ? 1 : 0).replaceAll('.', ',')} %)';
    return LineTooltipItem(
      '${r.months[i].toUpperCase()}\n',
      _tipStyle.copyWith(fontWeight: FontWeight.w700),
      textAlign: TextAlign.left,
      children: [
        if (step != null) ...[
          TextSpan(
            text: 'Dólar ${ars(step.rateClose)}${pct(step.rateChangePct)}\n',
            style: _tipStyle,
          ),
          TextSpan(
            text: '${step.action ?? 'Tu plan no movió plata'}\n',
            style: _tipStyle.copyWith(color: RamasColors.violetSoft),
          ),
          TextSpan(
            text: 'Ese mes ${money(step.delta, signed: true)}\n',
            style: _tipStyle,
          ),
        ],
        TextSpan(
          text: 'Acumulado ${money(acc, signed: true)}',
          style: _tipStyle.copyWith(
            color: acc < 0 ? RamasColors.coral : RamasColors.lime,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

/// Cotización del dólar mes a mes, alineada con [PlanImpactChart]: valor al
/// cierre y si subió o bajó. Así se ve que el plan gana cuando el dólar sube.
class RateStrip extends StatelessWidget {
  const RateStrip(this.r, {super.key});
  final PlanResult r;

  @override
  Widget build(BuildContext context) {
    final rates = r.rates.isNotEmpty
        ? r.rates
        : [for (final s in r.steps) s.rateClose];
    if (rates.length != r.months.length) return const SizedBox.shrink();
    return Semantics(
      label:
          'Cotización del dólar: ${[for (var i = 0; i < rates.length; i++) '${r.months[i]} ${ars(rates[i])}'].join(', ')}.',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: Row(
            children: [
              SizedBox(
                width: _leftReserved,
                child: Text('DÓLAR', style: monoLabel(size: 11)),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    // Cada valor va centrado en su columna, exactamente bajo su mes.
                    final cellWidth = box.maxWidth / rates.length;
                    final size = cellWidth >= 56 ? 12.5 : 11.0;
                    return Row(
                      children: [
                        for (var i = 0; i < rates.length; i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: _RateCell(
                                  rate: rates[i],
                                  size: size,
                                  change: i == 0
                                      ? 0
                                      : (rates[i] / rates[i - 1] - 1) * 100,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RateCell extends StatelessWidget {
  const _RateCell({required this.rate, required this.change, this.size = 12.5});
  final num rate;
  final num change;
  final double size;

  @override
  Widget build(BuildContext context) {
    final up = change > .5, down = change < -.5;
    final color = up
        ? RamasColors.green
        : down
        ? RamasColors.coralDeep
        : RamasColors.inkSoft;
    return Column(
      children: [
        Text(
          dots(rate),
          maxLines: 1,
          style: sans(size, w: FontWeight.w700, ls: -.02),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (up || down)
              Icon(
                up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                size: 11,
                color: color,
              ),
            Text(
              up || down ? '${change.abs().round()} %' : '—',
              style: sans(size - 1.5, w: FontWeight.w600, color: color),
            ),
          ],
        ),
      ],
    );
  }
}
