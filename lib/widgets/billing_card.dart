import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../format.dart';
import '../models.dart';
import '../services/billing.dart';
import 'chart_tooltip.dart';
import '../control_style.dart';

/// Az óra aktuális elszámolási időszakának állása: fogyasztás a fordulónap óta,
/// egyenleg az átalányhoz képest, várható időszak végi állás és grafikon.
class BillingCard extends StatefulWidget {
  final Meter meter;
  final List<Reading> confirmed;
  final VoidCallback onEdit;

  const BillingCard({
    super.key,
    required this.meter,
    required this.confirmed,
    required this.onEdit,
  });

  @override
  State<BillingCard> createState() => _BillingCardState();
}

class _BillingCardState extends State<BillingCard> {
  bool _money = true; // grafikon: Ft (true) vagy mennyiség (false)

  static final DateFormat _d = DateFormat('yyyy.MM.dd');

  @override
  Widget build(BuildContext context) {
    final m = widget.meter;
    final theme = Theme.of(context);

    if (m.billingDate == null) {
      return StyledCard(
        child: ListTile(
          leading: const Icon(Icons.event_repeat),
          title: const Text('Elszámolási időszak'),
          subtitle: const Text(
              'Add meg a fordulónapot, az egységárat és a havi átalányt, hogy lásd, hol tartasz.'),
          trailing: TextButton(onPressed: widget.onEdit, child: const Text('Beállítás')),
        ),
      );
    }

    final b = BillingStats.compute(m, widget.confirmed, DateTime.now());
    if (b == null) {
      return StyledCard(
        child: ListTile(
          leading: const Icon(Icons.event_repeat),
          title: Text('Elszámolási időszak (${_d.format(m.billingDate!)}-tól)'),
          subtitle: const Text(
              'Még nincs jóváhagyott mérés. Az első jóváhagyott leolvasás után itt jelenik meg az állás.'),
        ),
      );
    }

    final unit = m.unit;
    final scheme = theme.colorScheme;
    final hasMoney = b.hasPrice;

    return StyledCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.event_repeat),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Elszámolási időszak',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ),
                IconButton(
                  tooltip: 'Díjak és időszak szerkesztése',
                  icon: const Icon(Icons.tune),
                  onPressed: widget.onEdit,
                ),
              ],
            ),
            Text(
              '${_d.format(b.periodStart)} – ${_d.format(b.periodEnd)} • még ${b.daysLeft} nap',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(value: b.elapsedFraction, minHeight: 8),
            ),
            const SizedBox(height: 16),

            // --- Fő számok ---
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _Tile(
                  label: 'Fogyasztás a fordulónap óta',
                  value: '${fmtNum(b.consumed)} $unit',
                  sub: 'az utolsó mérésig (${_d.format(b.asOf)})',
                ),
                if (b.cost != null)
                  _Tile(
                    label: 'Értéke az egységáron',
                    value: fmtMoney(b.cost!),
                    sub: '${fmtNum(m.unitPrice!)} Ft/$unit',
                  ),
                if (b.advancePaid != null)
                  _Tile(
                    label: 'Befizetett átalány eddig',
                    value: fmtMoney(b.advancePaid!),
                    sub: '${fmtMoney(m.monthlyFlat!)}/hó',
                  ),
                if (b.balance != null)
                  _BalanceTile(label: 'Egyenleg most', amount: b.balance!),
                if (b.projected != null)
                  _Tile(
                    label: 'Várható időszak végi fogyasztás',
                    value: '${fmtNum(b.projected!)} $unit',
                    sub: b.projectionMethod == 'szezonális'
                        ? 'az előző időszak alapján'
                        : 'az eddigi átlagból',
                  ),
                if (b.projectedBalance != null)
                  _BalanceTile(
                      label: 'Várható egyenleg az időszak végén', amount: b.projectedBalance!),
              ],
            ),
            if (b.advanceTotal != null && b.hasPrice) ...[
              const SizedBox(height: 8),
              Text(
                'Az éves átalány (${fmtMoney(b.advanceTotal!)}) '
                '${fmtNum(b.advanceTotal! / m.unitPrice!, 1)} $unit fogyasztást fedez.',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (!b.hasPrice || !b.hasFlat)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  !b.hasPrice && !b.hasFlat
                      ? 'Add meg az egységárat és a havi átalányt az egyenleg számításához.'
                      : (!b.hasPrice
                          ? 'Add meg az egységárat az érték és az egyenleg számításához.'
                          : 'Add meg a havi átalányt az egyenleg számításához.'),
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.primary),
                ),
              ),
            if (b.baselineEstimated)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'A fordulónap körül nincs mérés, ezért a fogyasztás pontatlan lehet. '
                  'Adj meg induló mérőállást az óra adatlapján, vagy rögzíts egy leolvasást.',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                ),
              ),

            // --- Grafikon ---
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text('Fogyasztás és átalány',
                      style: theme.textTheme.titleSmall),
                ),
                if (hasMoney && b.advance.isNotEmpty)
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: true, label: Text('Ft')),
                      ButtonSegment(value: false, label: Text('Mennyiség')),
                    ],
                    selected: {_money},
                    onSelectionChanged: (v) => setState(() => _money = v.first),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 230,
              child: _BillingChart(
                stats: b,
                money: _money && hasMoney,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                _Legend(color: scheme.primary, label: 'Tényleges fogyasztás'),
                if (b.projection.length > 1)
                  _Legend(color: scheme.primary, label: 'Várható', dashed: true),
                if (b.advance.isNotEmpty && hasMoney)
                  _Legend(color: scheme.tertiary, label: 'Befizetett átalány (halmozva)'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  const _Tile({required this.label, required this.value, this.sub});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: (MediaQuery.of(context).size.width - 32 - 32 - 8) / 2,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(value,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          if (sub != null)
            Text(sub!, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Egyenleg csempe: a színen kívül ikon és szöveg is jelzi, túlfizetés vagy hátralék.
class _BalanceTile extends StatelessWidget {
  final String label;
  final double amount;
  const _BalanceTile({required this.label, required this.amount});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ok = amount >= 0;
    final bg = ok ? scheme.tertiaryContainer : scheme.errorContainer;
    final fg = ok ? scheme.onTertiaryContainer : scheme.onErrorContainer;
    return Container(
      width: (MediaQuery.of(context).size.width - 32 - 32 - 8) / 2,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: fg)),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(ok ? Icons.trending_up : Icons.trending_down, size: 20, color: fg),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  fmtSignedMoney(amount),
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700, color: fg),
                ),
              ),
            ],
          ),
          Text(ok ? 'Túlfizetés' : 'Hátralék (pótfizetés)',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: fg)),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  final bool dashed;
  const _Legend({required this.color, required this.label, this.dashed = false});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 28,
          height: 3,
          child: dashed
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 0; i < 3; i++) Container(width: 7, height: 3, color: color),
                  ],
                )
              : ColoredBox(color: color),
        ),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _BillingChart extends StatelessWidget {
  final BillingStats stats;
  final bool money; // true: Ft, false: mennyiség

  const _BillingChart({required this.stats, required this.money});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final price = stats.meter.unitPrice ?? 0;
    final scale = money ? price : 1.0; // mennyiség -> megjelenített érték

    List<FlSpot> qty(List<BillingPoint> pts) =>
        [for (final p in pts) FlSpot(p.x, p.y * scale)];
    // az átalány Ft-ban van: mennyiség módban egységárral osztjuk
    List<FlSpot> adv() => [
          for (final p in stats.advance)
            FlSpot(p.x, money ? p.y : (price > 0 ? p.y / price : 0)),
        ];

    final actual = qty(stats.actual);
    final projection = qty(stats.projection);
    final advance = (stats.advance.isNotEmpty && stats.hasPrice) ? adv() : <FlSpot>[];

    var maxY = 1.0;
    for (final s in [...actual, ...projection, ...advance]) {
      maxY = max(maxY, s.y);
    }
    final first = stats.periodStart;
    final names = <String>[
      'Tényleges',
      if (projection.length > 1) 'Előrejelzés',
      if (advance.isNotEmpty) 'Átalány',
    ];
    final unit = stats.meter.unit;
    final interval = max(1.0, (stats.totalDays / 4).roundToDouble());

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: stats.totalDays,
        minY: 0,
        maxY: maxY * 1.1,
        lineTouchData: ChartTooltip.line(context, (s) {
          final date = first.add(Duration(hours: (s.x * 24).round()));
          final name = s.barIndex < names.length ? names[s.barIndex] : '';
          final val = money ? fmtMoney(s.y) : '${fmtNum(s.y, 1)} $unit';
          return '${DateFormat('yyyy.MM.dd').format(date)}\n$name: $val';
        }),
        extraLinesData: ExtraLinesData(
          verticalLines: [
            VerticalLine(
              x: stats.nowDays,
              color: scheme.outline,
              strokeWidth: 1,
              dashArray: [4, 4],
              label: VerticalLineLabel(
                show: true,
                alignment: Alignment.topLeft,
                labelResolver: (_) => 'ma',
                style: TextStyle(fontSize: 10, color: scheme.outline),
              ),
            ),
          ],
        ),
        lineBarsData: [
          LineChartBarData(
            spots: actual,
            color: scheme.primary,
            barWidth: 3,
            isCurved: false,
            dotData: const FlDotData(show: true),
            belowBarData: BarAreaData(
              show: true,
              color: scheme.primary.withValues(alpha: 0.12),
            ),
          ),
          if (projection.length > 1)
            LineChartBarData(
              spots: projection,
              color: scheme.primary,
              barWidth: 2.5,
              isCurved: false,
              dashArray: [7, 5],
              dotData: const FlDotData(show: false),
            ),
          if (advance.isNotEmpty)
            LineChartBarData(
              spots: advance,
              color: scheme.tertiary,
              barWidth: 3,
              isCurved: false,
              dotData: const FlDotData(show: false),
            ),
        ],
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 52,
              getTitlesWidget: (v, meta) => Text(
                money ? fmtMoney(v).replaceAll(' Ft', '') : v.toStringAsFixed(0),
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: interval,
              getTitlesWidget: (v, meta) => Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  DateFormat('MM.dd').format(first.add(Duration(days: v.round()))),
                  style: const TextStyle(fontSize: 10),
                ),
              ),
            ),
          ),
        ),
        gridData: const FlGridData(show: true),
        borderData: FlBorderData(show: false),
      ),
    );
  }
}
