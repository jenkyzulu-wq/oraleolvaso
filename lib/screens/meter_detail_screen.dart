import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../widgets/fx.dart';
import '../widgets/comparison_card.dart';
import '../widgets/month_charts.dart';
import '../widgets/readings_table.dart';
import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import '../services/stats.dart';
import '../widgets/billing_card.dart';
import '../widgets/chart_tooltip.dart';
import '../widgets/days_field.dart';
import '../widgets/lcd.dart';
import '../widgets/p1_live_card.dart';
import '../widgets/reading_summary.dart';
import '../services/p1_service.dart';
import 'home_screen.dart' show dateTimeFmt, dateFmt;
import 'meter_edit_screen.dart';
import 'p1_read_screen.dart';
import 'review_screen.dart';
import '../control_style.dart';

class MeterDetailScreen extends StatefulWidget {
  final int meterId;
  const MeterDetailScreen({super.key, required this.meterId});

  @override
  State<MeterDetailScreen> createState() => _MeterDetailScreenState();
}

class _MeterDetailScreenState extends State<MeterDetailScreen> {
  bool _p1Saving = false;

  /// Egy gombnyomásra lekéri és elmenti a P1 mérő aktuális állását részeredményként.
  Future<void> _saveP1Now(AppState app, Meter meter) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _p1Saving = true);
    try {
      final (_, v) = await P1Service.readValue(meter);
      final r = await app.saveP1Reading(meter, v, note: 'P1 (kézi): ${meter.p1Field}');
      if (!mounted) return;
      if (app.settings.showSummary) {
        await showReadingSummary(context, app, r);
      } else {
        messenger.showSnackBar(SnackBar(
            content: Text('Elmentve: ${meter.format(v)} ${meter.unit}')));
      }
    } on P1Exception catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('A P1 leolvasás nem sikerült: ${e.message}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('A P1 leolvasás nem sikerült: $e')));
    } finally {
      if (mounted) setState(() => _p1Saving = false);
    }
  }

  late int _statDays;
  late int _readDays;
  late int _barDays;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>().settings;
    _statDays = s.statDays;
    _readDays = s.chartReadDays;
    _barDays = s.chartBarDays;
  }

  String _n(double? v, {int dec = 2}) => v == null ? '–' : fmtNum(v, dec);

  String _signed(double v, int dec) => '${v >= 0 ? '+' : ''}${fmtNum(v, dec)}';

  void _save() {
    final app = context.read<AppState>();
    app.settings.statDays = _statDays;
    app.settings.chartReadDays = _readDays;
    app.settings.chartBarDays = _barDays;
    app.saveSettings();
  }

  /// A statisztikai csempék egymás után úsznak be.
  List<Widget> _staggered(List<Widget> tiles) =>
      [for (var i = 0; i < tiles.length; i++) Appear(order: i, child: tiles[i])];

  List<Widget> _windowTiles(Meter meter, WindowStats w, int d) {
    final u = meter.unit;
    final price = meter.unitPrice;
    final flat = meter.monthlyFlat;
    final tiles = <Widget>[
      _StatTile('Fogyasztás ($d nap)', '${_n(w.consumption)} $u'),
      _StatTile('Napi átlag ($d nap)', '${_n(w.perDay, dec: 3)} $u'),
      if (price != null) _StatTile('Költség ($d nap)', fmtMoney(w.consumption * price)),
    ];
    final dq = w.deltaQty;
    if (dq != null) {
      final pct = w.deltaPercent;
      tiles.add(_StatTile(
        'Az előző $d naphoz képest',
        '${_signed(dq, 2)} $u',
        sub: [
          if (pct != null) '${_signed(pct, 1)} %',
          if (price != null) fmtSignedMoney(dq * price),
        ].join('  ·  '),
      ));
    } else {
      tiles.add(_StatTile('Az előző $d naphoz képest', '–',
          sub: 'nincs elég adat az előző időszakról'));
    }
    if (price != null && flat != null) {
      // az átalány az ablak hosszára arányosítva (éves összeg / 365 * napok)
      final flatN = flat * 12 * d / 365;
      final diff = flatN - w.consumption * price;
      tiles.add(_StatTile(
        'Átalányhoz képest ($d nap)',
        fmtSignedMoney(diff),
        sub: diff >= 0
            ? 'az átalány ${fmtMoney(flatN)}, ennyivel kevesebbet fogyasztottál'
            : 'az átalány ${fmtMoney(flatN)}, ennyivel többet fogyasztottál',
      ));
    }
    tiles.add(_StatTile('Éves becslés ($d napos ütemből)', '${_n(w.perDay * 365, dec: 1)} $u',
        sub: price != null ? fmtMoney(w.perDay * 365 * price) : null));
    return tiles;
  }

  /// A P1 mérőről érkezett mérésnek nincs fotója: LCD-ként mutatjuk az értéket.
  Future<void> _showP1Reading(BuildContext context, AppState app, Meter meter, Reading r) async {
    final del = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('P1 mérő leolvasás'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LcdPanel(
              value: r.value,
              intDigits: max(5, (r.value ?? 0).abs().floor().toString().length),
              decDigits: 3,
              code: meter.p1Field == 'total_power_import_kwh' ? '1.8.0' : '',
              unit: meter.unit,
              digitSize: 26,
            ),
            const SizedBox(height: 12),
            Text(dateTimeFmt.format(r.takenAt)),
            if (r.note != null) Text(r.note!, style: Theme.of(c).textTheme.bodySmall),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Törlés')),
          FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('Bezár')),
        ],
      ),
    );
    if (del == true) await app.deleteReading(r);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final meter = app.meterById(widget.meterId);
    if (meter == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('Nincs ilyen óra')));
    }
    final stats = MeterStats(app.confirmedFor(widget.meterId));
    final months = stats.months();
    final all = app.readingsFor(widget.meterId);

    // legfeljebb az első mérés napjáig lehet visszamenni
    final maxDays = max(1, (stats.spanDays ?? 1).ceil());
    int eff(int v) => v.clamp(1, maxDays).toInt();
    final statD = eff(_statDays);
    final readD = eff(_readDays);
    final barD = eff(_barDays);

    final w = stats.window(statD);
    final wRead = stats.window(readD);
    final bk = stats.buckets(barD);
    final bucketKind = switch (bk.stepDays) {
      1 => 'napi',
      7 => 'heti',
      _ => '30 napos szakaszok',
    };
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(meter.name),
        actions: [
          if (meter.hasP1)
            IconButton(
              icon: const Icon(Icons.sensors),
              tooltip: 'Leolvasás a P1 mérőről',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => P1ReadScreen(meterId: meter.id!)),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Óra szerkesztése',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => MeterEditScreen(meter: meter)),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          // --- Elszámolási időszak ---
          BillingCard(
            meter: meter,
            confirmed: app.confirmedFor(widget.meterId),
            onEdit: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => MeterEditScreen(meter: meter)),
            ),
          ),
          if (meter.hasP1) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: _p1Saving ? null : () => _saveP1Now(app, meter),
                icon: _p1Saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.sensors),
                label: const Text('P1 állás mentése most (részeredmény)'),
              ),
            ),
          ],
          if (meter.hasP1 && meter.type == 'electric') ...[
            const SizedBox(height: 8),
            P1LiveCard(meter: meter),
          ],
          const SizedBox(height: 8),

          // --- Statisztika időszaka (egy sor) ---
          if (stats.hasData) ...[
            Row(
              children: [
                const Icon(Icons.date_range, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text('Statisztika időszaka', style: theme.textTheme.titleSmall)),
                DaysField(
                  value: statD,
                  max: maxDays,
                  onChanged: (v) {
                    setState(() => _statDays = v);
                    _save();
                  },
                ),
              ],
            ),
            if (w != null)
              Padding(
                padding: const EdgeInsets.only(left: 28, bottom: 4),
                child: Text(
                  '${dateFmt.format(w.start)} – ${dateFmt.format(w.end)}'
                  '${w.partial ? '  (csak ${fmtNum(w.effectiveDays, 0)} napnyi adat van)' : ''}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _staggered([
              if (w != null) ..._windowTiles(meter, w, statD),
              _StatTile('Összes fogyasztás', '${_n(stats.total)} ${meter.unit}'),
              _StatTile('Napi átlag (összes adat)', '${_n(stats.avgPerDay, dec: 3)} ${meter.unit}'),
              if (months.isNotEmpty)
                _StatTile(
                  'Aktuális hónap${months.last.partial ? ' (eddig)' : ''}',
                  '${_n(months.last.consumption)} ${meter.unit}',
                ),
              if (months.length >= 2)
                _StatTile(
                  'Előző hónap${months[months.length - 2].partial ? ' (részleges)' : ''}',
                  '${_n(months[months.length - 2].consumption)} ${meter.unit}',
                ),
            ]),
          ),
          if (w == null)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Az időszak statisztikához legalább 2 jóváhagyott mérés kell.'),
            ),
          const SizedBox(height: 16),

          // --- Mérőállás grafikon (saját időszakkal) ---
          Row(
            children: [
              Expanded(child: Text('Mérőállás', style: theme.textTheme.titleMedium)),
              if (stats.hasData)
                DaysField(
                  value: readD,
                  max: maxDays,
                  onChanged: (v) {
                    setState(() => _readDays = v);
                    _save();
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 220,
            child: wRead != null
                ? Reveal(
                    key: ValueKey('r$readD'),
                    child: _ReadingsChart(stats: stats, window: wRead, meter: meter))
                : const Center(child: Text('Legalább 2 jóváhagyott mérés kell a grafikonhoz')),
          ),
          const SizedBox(height: 16),

          // --- Fogyasztás szakaszonként (saját időszakkal) ---
          Row(
            children: [
              Expanded(
                child: Text('Fogyasztás (${meter.unit})', style: theme.textTheme.titleMedium),
              ),
              if (stats.hasData)
                DaysField(
                  value: barD,
                  max: maxDays,
                  onChanged: (v) {
                    setState(() => _barDays = v);
                    _save();
                  },
                ),
            ],
          ),
          if (bk.items.isNotEmpty) Text('$bucketKind bontásban', style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          SizedBox(
            height: 220,
            child: bk.items.isNotEmpty
                ? Reveal(
                    key: ValueKey('b$barD'),
                    child: _BucketChart(buckets: bk.items, stepDays: bk.stepDays, meter: meter))
                : const Center(child: Text('Még nincs elég adat')),
          ),
          const SizedBox(height: 16),

          // --- Fix havi diagram és egy kiválasztható hónap lefutása ---
          if (stats.hasData) ...[
            Reveal(child: MonthlyBarsCard(meter: meter, stats: stats)),
            const SizedBox(height: 8),
            SmoothMonthCard(meter: meter, stats: stats),
            const SizedBox(height: 16),
          ],

          // --- Összehasonlítás a tavalyi időszakkal ---
          ComparisonCard(meter: meter, stats: stats),
          const SizedBox(height: 16),

          // --- Mérések listája ---
          Text('Mérések', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          ReadingsTable(
            meter: meter,
            readings: all,
            onOpen: (r) => r.matchMethod == 'p1'
                ? _showP1Reading(context, app, meter, r)
                : Navigator.push(
                    context, MaterialPageRoute(builder: (_) => ReviewScreen(readingId: r.id!))),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  const _StatTile(this.label, this.value, {this.sub});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: (MediaQuery.of(context).size.width - 32) / 2,
      child: StyledCard(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(value, style: theme.textTheme.titleMedium),
              if (sub != null && sub!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(sub!, style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A tengelycímkék tizedesszáma a tartomány nagyságához igazodik.
int _axisDecimals(double range) => range < 5 ? 2 : (range < 50 ? 1 : 0);

class _ReadingsChart extends StatelessWidget {
  final MeterStats stats;
  final WindowStats window;
  final Meter meter;
  const _ReadingsChart({required this.stats, required this.window, required this.meter});

  @override
  Widget build(BuildContext context) {
    final start = window.start;
    double x(DateTime t) => t.difference(start).inMinutes / 1440.0;

    // az ablak két széle (interpolált) és a közbeeső valódi mérések
    final real = <double>{};
    final spots = <FlSpot>[FlSpot(0, stats.valueAt(start))];
    for (final r in stats.pts) {
      if (r.takenAt.isAfter(start) && r.takenAt.isBefore(window.end)) {
        final sx = x(r.takenAt);
        spots.add(FlSpot(sx, r.value!));
        real.add(sx);
      }
    }
    final endX = max(0.01, x(window.end));
    spots.add(FlSpot(endX, stats.valueAt(window.end)));
    real.add(endX);
    if (stats.pts.any((r) => !r.takenAt.isAfter(start))) real.add(0);

    final minY = spots.map((s) => s.y).reduce(min);
    final maxY = spots.map((s) => s.y).reduce(max);
    final pad = max((maxY - minY) * 0.1, 0.5);
    final dec = _axisDecimals(maxY - minY + 2 * pad);
    final color = Theme.of(context).colorScheme.primary;

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: endX,
        minY: minY - pad,
        maxY: maxY + pad,
        lineTouchData: ChartTooltip.line(context, (s) {
          final date = start.add(Duration(minutes: (s.x * 1440).round()));
          return '${dateTimeFmt.format(date)}\n${meter.format(s.y)} ${meter.unit}';
        }),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: false,
            color: color,
            barWidth: 3,
            dotData: FlDotData(
              show: true,
              checkToShowDot: (spot, _) => real.contains(spot.x),
            ),
          ),
        ],
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 56,
              getTitlesWidget: (v, m) => Text(
                fmtNum(v, dec),
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: max(1.0, (endX / 4).roundToDouble()),
              getTitlesWidget: (v, m) => Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  DateFormat('MM.dd').format(start.add(Duration(days: v.round()))),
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

class _BucketChart extends StatelessWidget {
  final List<BucketStat> buckets;
  final int stepDays;
  final Meter meter;
  const _BucketChart({required this.buckets, required this.stepDays, required this.meter});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final maxY = buckets.map((m) => m.consumption).reduce(max);
    final n = buckets.length;
    final barW = max(4.0, min(18.0, 260.0 / n));
    final labelEvery = max(1, (n / 6).ceil());
    final dec = _axisDecimals(maxY);
    final fmtDay = DateFormat('MM.dd');

    String range(BucketStat b) => stepDays == 1
        ? fmtDay.format(b.start)
        : '${fmtDay.format(b.start)} – ${fmtDay.format(b.end)}';

    return BarChart(
      BarChartData(
        maxY: maxY <= 0 ? 1 : maxY * 1.15,
        barTouchData: ChartTooltip.bar(context, (i, y) {
          final b = buckets[i];
          final price = meter.unitPrice;
          return '${range(b)}${b.partial ? ' (részleges)' : ''}\n'
              '${fmtNum(y, 2)} ${meter.unit}'
              '${price != null ? '\n${fmtMoney(y * price)}' : ''}';
        }),
        barGroups: [
          for (var i = 0; i < n; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: max(0.0, buckets[i].consumption),
                  width: barW,
                  color: buckets[i].partial ? color.withValues(alpha: 0.5) : color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ],
            ),
        ],
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              getTitlesWidget: (v, m) =>
                  Text(fmtNum(v, dec), style: const TextStyle(fontSize: 10)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              getTitlesWidget: (v, m) {
                final i = v.toInt();
                if (i < 0 || i >= n || i % labelEvery != 0) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(fmtDay.format(buckets[i].start),
                      style: const TextStyle(fontSize: 10)),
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
