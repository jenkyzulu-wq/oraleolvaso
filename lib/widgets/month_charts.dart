import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../control_style.dart';
import '../format.dart';
import '../models.dart';
import '../services/stats.dart';
import 'chart_tooltip.dart';

const List<String> _monthNames = [
  'január', 'február', 'március', 'április', 'május', 'június',
  'július', 'augusztus', 'szeptember', 'október', 'november', 'december',
];

int _axisDec(double range) => range < 5 ? 2 : (range < 50 ? 1 : 0);

/// Fix havi oszlopdiagram: hónaponként mennyit fogyasztottál (az utolsó 12 hónap).
class MonthlyBarsCard extends StatelessWidget {
  final Meter meter;
  final MeterStats stats;
  const MonthlyBarsCard({super.key, required this.meter, required this.stats});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = stats.months();
    final months = all.length > 12 ? all.sublist(all.length - 12) : all;
    return StyledCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Havi fogyasztás (${meter.unit})', style: theme.textTheme.titleMedium),
            const SizedBox(height: 2),
            Text('Hónaponként, az utolsó ${months.length} hónap. A halványabb oszlop részleges hónap.',
                style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            SizedBox(
              height: 220,
              child: months.isEmpty
                  ? const Center(child: Text('Még nincs elég adat'))
                  : _bars(context, months),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bars(BuildContext context, List<MonthStat> months) {
    final color = Theme.of(context).colorScheme.primary;
    final maxV = months.map((m) => m.consumption).reduce(max);
    final dec = _axisDec(maxV);
    final n = months.length;
    final barW = max(8.0, min(22.0, 280.0 / n));
    return BarChart(
      BarChartData(
        maxY: maxV <= 0 ? 1 : maxV * 1.15,
        barTouchData: ChartTooltip.bar(context, (i, y) {
          final m = months[i];
          final price = meter.unitPrice;
          return '${m.month.year}. ${_monthNames[m.month.month - 1]}'
              '${m.partial ? ' (részleges)' : ''}\n'
              '${fmtNum(y, 2)} ${meter.unit}'
              '${price != null ? '\n${fmtMoney(y * price)}' : ''}';
        }),
        barGroups: [
          for (var i = 0; i < n; i++)
            BarChartGroupData(x: i, barRods: [
              BarChartRodData(
                toY: max(0.0, months[i].consumption),
                width: barW,
                color: months[i].partial ? color.withValues(alpha: 0.5) : color,
                borderRadius: BorderRadius.circular(3),
              ),
            ]),
        ],
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              getTitlesWidget: (v, m) => Text(fmtNum(v, dec), style: const TextStyle(fontSize: 10)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 34,
              getTitlesWidget: (v, meta) {
                final i = v.toInt();
                if (i < 0 || i >= n) return const SizedBox.shrink();
                final d = months[i].month;
                final label = _monthNames[d.month - 1].substring(0, 3);
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    d.month == 1 || i == 0 ? '$label\n${d.year}' : label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 10),
                  ),
                );
              },
            ),
          ),
        ),
        gridData: const FlGridData(show: true),
        borderData: FlBorderData(show: false),
      ),
    );
  }
}

/// Egy kiválasztható hónap (mindig a teljes hónap) lágy, elmosott görbével:
/// napi fogyasztás (3 napos mozgóátlaggal simítva) vagy a hónap eleje óta halmozott érték.
class SmoothMonthCard extends StatefulWidget {
  final Meter meter;
  final MeterStats stats;
  const SmoothMonthCard({super.key, required this.meter, required this.stats});

  @override
  State<SmoothMonthCard> createState() => _SmoothMonthCardState();
}

class _SmoothMonthCardState extends State<SmoothMonthCard> {
  DateTime? _month;
  bool _cumulative = false;

  DateTime get _firstMonth =>
      DateTime(widget.stats.first!.takenAt.year, widget.stats.first!.takenAt.month);
  DateTime get _lastMonth =>
      DateTime(widget.stats.last!.takenAt.year, widget.stats.last!.takenAt.month);

  void _shift(int d) {
    final cur = _month ?? _lastMonth;
    final next = DateTime(cur.year, cur.month + d);
    if (next.isBefore(_firstMonth) || next.isAfter(_lastMonth)) return;
    setState(() => _month = next);
  }

  Future<void> _pick() async {
    final cur = _month ?? _lastMonth;
    final months = <DateTime>[];
    for (var m = _firstMonth; !m.isAfter(_lastMonth); m = DateTime(m.year, m.month + 1)) {
      months.add(m);
    }
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final m in months.reversed)
              ListTile(
                title: Text('${m.year}. ${_monthNames[m.month - 1]}'),
                selected: m == cur,
                onTap: () => Navigator.pop(ctx, m),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _month = picked);
  }

  /// Napi pontok a hónapra: (nap száma 1.., érték). Csak a mérésekkel lefedett napok.
  List<FlSpot> _spots(DateTime month, int days) {
    final st = widget.stats;
    final firstT = st.first!.takenAt, lastT = st.last!.takenAt;
    final daily = List<double?>.filled(days, null);
    for (var d = 1; d <= days; d++) {
      final s = DateTime(month.year, month.month, d);
      final e = DateTime(month.year, month.month, d + 1);
      if (s.isBefore(firstT) || e.isAfter(lastT)) continue;
      daily[d - 1] = st.valueAt(e) - st.valueAt(s);
    }
    final out = <FlSpot>[];
    if (_cumulative) {
      var total = 0.0;
      for (var d = 1; d <= days; d++) {
        final v = daily[d - 1];
        if (v == null) continue;
        total += v;
        out.add(FlSpot(d.toDouble(), total));
      }
      return out;
    }
    // 3 napos, középre igazított mozgóátlag: ez mossa el az ugrásokat
    for (var d = 1; d <= days; d++) {
      if (daily[d - 1] == null) continue;
      var sum = 0.0, n = 0;
      for (var k = d - 2; k <= d; k++) {
        if (k < 0 || k >= days) continue;
        final v = daily[k];
        if (v != null) {
          sum += v;
          n++;
        }
      }
      out.add(FlSpot(d.toDouble(), sum / n));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meter = widget.meter;
    if (!widget.stats.hasData) {
      return const SizedBox.shrink();
    }
    final month = _month ?? _lastMonth;
    final days = DateTime(month.year, month.month + 1, 0).day;
    final spots = _spots(month, days);
    final color = theme.colorScheme.primary;

    Widget chart;
    if (spots.length < 2) {
      chart = const Center(child: Text('Ebből a hónapból nincs elég adat'));
    } else {
      final maxY = spots.map((s) => s.y).reduce(max);
      final minY = _cumulative ? 0.0 : min(0.0, spots.map((s) => s.y).reduce(min));
      final top = maxY <= minY ? minY + 1 : maxY + (maxY - minY) * 0.15;
      final dec = _axisDec(top - minY);
      chart = LineChart(
        LineChartData(
          minX: 1,
          maxX: days.toDouble(),
          minY: minY,
          maxY: top,
          lineTouchData: ChartTooltip.line(context, (s) {
            final d = s.x.round();
            return '$d. ${_monthNames[month.month - 1]}\n'
                '${fmtNum(s.y, 2)} ${meter.unit}${_cumulative ? ' (halmozott)' : ' / nap'}';
          }),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              curveSmoothness: 0.35,
              preventCurveOverShooting: true,
              color: color,
              barWidth: 3,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(show: true, color: color.withValues(alpha: 0.15)),
            ),
          ],
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 44,
                getTitlesWidget: (v, m) => Text(fmtNum(v, dec), style: const TextStyle(fontSize: 10)),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 26,
                interval: 1,
                getTitlesWidget: (v, m) {
                  final d = v.round();
                  final show = d == 1 || d == days || d % 5 == 0;
                  if (!show || (v - d).abs() > 0.01 || (days - d < 3 && d != days)) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('$d.', style: const TextStyle(fontSize: 10)),
                  );
                },
              ),
            ),
          ),
          gridData: const FlGridData(show: true),
          borderData: FlBorderData(show: false),
        ),
      );
    }

    final cur = month;
    final canPrev = !DateTime(cur.year, cur.month - 1).isBefore(_firstMonth);
    final canNext = !DateTime(cur.year, cur.month + 1).isAfter(_lastMonth);

    return StyledCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Egy hónap lefutása', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Row(
              children: [
                IconButton(
                  tooltip: 'Előző hónap',
                  onPressed: canPrev ? () => _shift(-1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: TextButton(
                    onPressed: _pick,
                    child: Text('${month.year}. ${_monthNames[month.month - 1]}',
                        style: theme.textTheme.titleSmall),
                  ),
                ),
                IconButton(
                  tooltip: 'Következő hónap',
                  onPressed: canNext ? () => _shift(1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Napi')),
                ButtonSegment(value: true, label: Text('Halmozott')),
              ],
              selected: {_cumulative},
              onSelectionChanged: (v) => setState(() => _cumulative = v.first),
            ),
            const SizedBox(height: 4),
            Text(
              _cumulative
                  ? 'A hónap elejétől összeadva, a teljes hónap nap szerint.'
                  : 'Napi fogyasztás, 3 napos átlaggal elsimítva: a mérések közötti ugrások elmosódnak.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            SizedBox(height: 220, child: chart),
          ],
        ),
      ),
    );
  }
}
