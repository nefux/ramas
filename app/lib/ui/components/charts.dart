import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import 'motion.dart';

const _noTitles = AxisTitles(sideTitles: SideTitles(showTitles: false));
final _tipStyle = sans(13, color: RamasColors.cream, height: 1.45);

Widget _month(List<String> m, double v) => Padding(
  padding: const EdgeInsets.only(top: 6),
  child: Text(m[v.toInt()], style: monoLabel(size: 11)),
);

String _dots(num v) => money(v).replaceAll(r'$', '');

/// Línea "lo que hiciste" vs "con tu plan", con tooltip al tocar.
class PlanLineChart extends StatelessWidget {
  const PlanLineChart(this.r, {super.key});
  final PlanResult r;

  LineChartBarData _bar(List<num> v, Color c, double t) => LineChartBarData(
    spots: [
      for (var i = 0; i < v.length; i++)
        FlSpot(i.toDouble(), 1200 + (v[i] - 1200) * t),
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
            minY: 1200,
            maxY: 2200,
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
                  reservedSize: 40,
                  interval: 200,
                  getTitlesWidget: (v, _) =>
                      Text(_dots(v), style: monoLabel(size: 11)),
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
            ],
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                getTooltipColor: (_) => RamasColors.ink,
                getTooltipItems: (spots) => [
                  for (final s in spots)
                    s.barIndex == 0
                        ? LineTooltipItem(
                            '${r.months[s.spotIndex]}\n'
                            'Con tu plan ${money(r.conPlan[s.spotIndex])}\n'
                            'Lo que hiciste ${money(r.hecho[s.spotIndex])}\n'
                            'Diferencia ${money(r.diff[s.spotIndex], signed: true)}',
                            _tipStyle,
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
  Widget build(BuildContext context) => SizedBox(
    width: 120,
    height: 50,
    child: LineChart(
      LineChartData(
        minY: 0,
        maxY: 200,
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
            minY: -30,
            maxY: 80,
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
  static const _lo = -80.0, _hi = 120.0;

  @override
  Widget build(BuildContext context) => Grow(
    builder: (t) => LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, x0 = w * (0 - _lo) / (_hi - _lo);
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
                      left: v >= 0 ? x0 : x0 - v.abs() * t / (_hi - _lo) * w,
                      width: v.abs() * t / (_hi - _lo) * w,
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
                      left: v >= 0
                          ? x0 + v.abs() * t / (_hi - _lo) * w + 8
                          : null,
                      right: v < 0
                          ? w - (x0 - v.abs() * t / (_hi - _lo) * w) + 8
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
  const MoneyDonut(this.parts, {super.key});
  final List<(String, num, Color)> parts;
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
                    Grow(
                      ms: 900,
                      builder: (t) => PieChart(
                        duration: const Duration(milliseconds: 200),
                        PieChartData(
                          startDegreeOffset: -90,
                          sectionsSpace: 3,
                          centerSpaceRadius: 40,
                          pieTouchData: PieTouchData(
                            touchCallback: (e, r) {
                              final i = r?.touchedSection?.touchedSectionIndex;
                              if (e is FlTapUpEvent &&
                                  i != null &&
                                  i >= 0 &&
                                  i < parts.length) {
                                setState(() => _sel = _sel == i ? null : i);
                              }
                            },
                          ),
                          sections: [
                            for (var i = 0; i < parts.length; i++)
                              PieChartSectionData(
                                value: parts[i].$2 * t,
                                color: parts[i].$3.withValues(
                                  alpha: _sel == null || _sel == i ? 1 : .35,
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
                        ),
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: motion(context, 200),
                      child: Column(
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
                                Expanded(
                                  child: Text(parts[i].$1, style: sans(14.5)),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      money(parts[i].$2),
                                      style: sans(
                                        14.5,
                                        w: FontWeight.w700,
                                        ls: -.02,
                                      ),
                                    ),
                                    Text(
                                      '${total == 0 ? 0 : (parts[i].$2 / total * 100).round()} %',
                                      style: sans(
                                        11.5,
                                        color: RamasColors.inkSoft,
                                      ),
                                    ),
                                  ],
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
