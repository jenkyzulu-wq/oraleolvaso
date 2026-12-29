import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import '../services/p1_levels.dart';
import '../services/p1_service.dart';
import 'equalizer.dart';
import 'gauge.dart';
import 'traffic_light.dart';

String powerText(double w) {
  final a = w.abs();
  return a >= 1000 ? '${fmtNum(w / 1000, 2)} kW' : '${fmtNum(w, 0)} W';
}

/// Részletező ablak a P1 mérő pillanatnyi értékeihez: fázisonként teljesítmény (W), áram (A)
/// és feszültség (V), mindegyik saját szemaforral (3 fázis x 3 érték).
Future<void> showP1Details(BuildContext context, Meter meter, P1Data? initial) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _P1DetailSheet(meter: meter, initial: initial),
  );
}

class _P1DetailSheet extends StatefulWidget {
  final Meter meter;
  final P1Data? initial;
  const _P1DetailSheet({required this.meter, this.initial});

  @override
  State<_P1DetailSheet> createState() => _P1DetailSheetState();
}

class _P1DetailSheetState extends State<_P1DetailSheet> {
  P1Data? _data;
  String? _error;
  bool _busy = false;
  Timer? _timer;
  final Map<int, double> _peakA = {}; // fázisonkénti csúcsáram a megnyitás óta

  @override
  void initState() {
    super.initState();
    _data = widget.initial;
    _refresh();
    _timer = Timer.periodic(
        Duration(seconds: context.read<AppState>().settings.p1IntervalSec), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy || !mounted) return;
    _busy = true;
    try {
      final d = await P1Service.fetchJson(widget.meter.p1Host ?? '', widget.meter.p1Path,
          timeout: const Duration(seconds: 3));
      for (final p in d.phaseReadings(widget.meter.phases)) {
        final a = p.amps?.abs();
        if (a != null && a > (_peakA[p.n] ?? 0)) _peakA[p.n] = a;
      }
      if (mounted) {
        setState(() {
          _data = d;
          _error = null;
        });
      }
    } on P1Exception catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = widget.meter;
    final d = _data;
    final phases = d?.phaseReadings(m.phases) ?? const <PhaseReading>[];
    final total = d?.number('active_power_w') ??
        (phases.isNotEmpty && phases.every((p) => p.calcWatts != null)
            ? phases.fold<double>(0, (s, p) => s + p.calcWatts!)
            : null);
    final maxKw = m.maxCurrentA * kNominalVoltage * m.phases / 1000;

    return SafeArea(
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _refresh,
        child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${m.name}: pillanatnyi értékek', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              '${m.phases} fázis, fázisonként ${fmtNum(m.maxCurrentA, m.maxCurrentA % 1 == 0 ? 0 : 1)} A '
              '(összesen kb. ${fmtNum(maxKw, 1)} kW)',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Icon(Icons.wifi_off, size: 18, color: theme.colorScheme.error),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                    ),
                  ],
                ),
              ),
            if (d == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (d != null) ...[
              PowerEqualizer(
                watts: total,
                ratedW: m.maxCurrentA * kNominalVoltage * m.phases,
                valueText: total == null ? '–' : powerText(total),
              ),
              const SizedBox(height: 12),
              ..._gauges(context, m, phases),
              const SizedBox(height: 4),
              Text(
                'Frissítve: ${DateFormat('HH:mm:ss').format(d.at)}  ·  ${context.read<AppState>().settings.p1IntervalSec} mp  ·  koppints a frissítéshez',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            _legend(context),
          ],
        ),
        ),
      ),
    );
  }

  Widget _gaugeRow(BuildContext context, String title, List<PhaseReading> ps,
      Widget Function(PhaseReading) cell) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final p in ps) Expanded(child: cell(p))],
          ),
        ],
      ),
    );
  }

  Widget _cell(BuildContext context, PhaseReading p, Gauge gauge, String value, Level level,
      {String? sub}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: GlowBox(
        active: level == Level.over,
        padding: const EdgeInsets.fromLTRB(2, 4, 2, 4),
        borderRadius: BorderRadius.circular(12),
        child: Column(
          children: [
            gauge,
            Text('L${p.n}', style: theme.textTheme.labelSmall),
            Text(value,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            Text(sub ?? levelText(level),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 10)),
          ],
        ),
      ),
    );
  }

  List<Widget> _gauges(BuildContext context, Meter m, List<PhaseReading> ps) {
    final ratedW = m.maxCurrentA * kNominalVoltage;
    return [
      _gaugeRow(context, 'Teljesítmény (W)', ps, (p) {
        final lv = powerLevel(p.calcWatts, m.maxCurrentA);
        return _cell(
          context,
          p,
          Gauge(
            value: p.calcWatts?.abs(),
            min: 0,
            max: ratedW * 1.2,
            zones: ratedZones(ratedW),
            semanticsLabel: 'L${p.n} teljesítmény: ${levelText(lv)}',
          ),
          p.calcWatts == null ? '–' : powerText(p.calcWatts!),
          lv,
        );
      }),
      _gaugeRow(context, 'Áramerősség (A)', ps, (p) {
        final lv = currentLevel(p.amps, m.maxCurrentA);
        final peak = _peakA[p.n];
        return _cell(
          context,
          p,
          Gauge(
            value: p.amps?.abs(),
            min: 0,
            max: m.maxCurrentA * 1.2,
            zones: ratedZones(m.maxCurrentA),
            semanticsLabel: 'L${p.n} áramerősség: ${levelText(lv)}',
          ),
          p.amps == null ? '–' : '${p.currentDerived ? '≈ ' : ''}${fmtNum(p.amps!, 1)} A',
          lv,
          sub: peak == null ? null : '${levelText(lv)} · csúcs ${fmtNum(peak, 1)} A',
        );
      }),
      _gaugeRow(context, 'Feszültség (V)', ps, (p) {
        final lv = voltageLevel(p.volts);
        return _cell(
          context,
          p,
          Gauge(
            value: p.volts,
            min: kVoltMin,
            max: kVoltMax,
            zones: voltageZones,
            semanticsLabel: 'L${p.n} feszültség: ${levelText(lv)}',
          ),
          p.volts == null ? '–' : '${fmtNum(p.volts!, 0)} V',
          lv,
        );
      }),
    ];
  }

  Widget _legend(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    Widget dot(Color c) => Container(
          width: 10,
          height: 10,
          margin: const EdgeInsets.only(right: 6, top: 3),
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        );
    Widget line(Color c, String t) => Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [dot(c), Expanded(child: Text(t, style: style))],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Jelmagyarázat', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 4),
        line(kLevelGreen, 'Zöld zóna – teljesítmény és áram: a névleges érték 90%-a alatt.'),
        line(kLevelYellow, 'A névleges érték 90-100%-a között.'),
        line(kLevelRed,
            'A névleges érték fölött. Rövid ideig a biztosíték ezt tűrheti, de a jelző ilyenkor már pirosan fénylik.'),
        line(kLevelGreen, 'Feszültség: 230 V ±5% (218-242 V) között zöld, ±10%-ig (207-253 V) sárga, azon kívül piros.'),
        if (_data != null && _data!.phaseReadings(1).first.currentDerived)
          Text('A ≈ jel azt jelzi, hogy a mérő nem ad áramot, ezért a teljesítményből és a feszültségből számoltuk.',
              style: style),
      ],
    );
  }
}
