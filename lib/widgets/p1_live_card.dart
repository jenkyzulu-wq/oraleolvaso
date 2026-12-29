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
import 'p1_detail_sheet.dart';
import 'traffic_light.dart';
import '../control_style.dart';

/// Pillanatnyi teljesítmény a P1 mérőről: az összes és a három fázis külön (feszültséggel és
/// árammal, ha a mérő adja). Amíg a képernyő látszik, ötmásodpercenként frissül.
class P1LiveCard extends StatefulWidget {
  final Meter meter;
  const P1LiveCard({super.key, required this.meter});

  @override
  State<P1LiveCard> createState() => _P1LiveCardState();
}

class _P1LiveCardState extends State<P1LiveCard> {
  P1Data? _data;
  String? _error;
  bool _busy = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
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
      final d = await P1Service.fetchJson(
        widget.meter.p1Host ?? '',
        widget.meter.p1Path,
        timeout: const Duration(seconds: 4),
      );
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

  Level _lvl((String, double, double?, double?) p) {
    // az áram a mérvadó, ha a mérő adja, különben a teljesítmény
    final a = p.$4;
    return a != null
        ? currentLevel(a, widget.meter.maxCurrentA)
        : powerLevel(p.$2, widget.meter.maxCurrentA);
  }

  String _power(double w) {
    final a = w.abs();
    return a >= 1000 ? '${fmtNum(w / 1000, 2)} kW' : '${fmtNum(w, 0)} W';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final d = _data;

    final total = d?.number('active_power_w');
    final phases = <(String, double, double?, double?)>[
      for (final p in d?.phaseReadings(widget.meter.phases) ?? const <PhaseReading>[])
        if (p.calcWatts != null) ('L${p.n}', p.calcWatts!, p.volts, p.amps),
    ];
    final maxA = widget.meter.maxCurrentA;
    // a sáv teljes hossza a névleges fázisteljesítmény 120%-a, így a túllépés is látszik
    final scale = maxA * kNominalVoltage * 1.2;

    return StyledCard(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          _refresh();
          showP1Details(context, widget.meter, _data);
        },
        child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bolt, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Pillanatnyi fogyasztás (P1)', style: theme.textTheme.titleSmall),
                ),
                if (d != null && _error == null)
                  Icon(Icons.circle, size: 10, color: scheme.tertiary, semanticLabel: 'Élő adat'),
                IconButton(
                  tooltip: 'Frissítés',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.refresh, size: 20),
                  onPressed: _refresh,
                ),
              ],
            ),
            if (d == null && _error == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Icon(Icons.wifi_off, size: 18, color: scheme.error),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(_error!, style: TextStyle(color: scheme.error, fontSize: 12)),
                    ),
                  ],
                ),
              ),
            if (d != null) ...[
              if (total != null)
                PowerEqualizer(
                  watts: total,
                  ratedW: maxA * kNominalVoltage * widget.meter.phases,
                  valueText: _power(total),
                ),
              if (total != null && total < 0)
                Text('Betáplálás a hálózatba', style: theme.textTheme.bodySmall),
              if (phases.isNotEmpty) const SizedBox(height: 8),
              for (final p in phases)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(width: 28, child: Text(p.$1, style: theme.textTheme.labelLarge)),
                      Expanded(
                        child: GlowBox(
                          active: _lvl(p) == Level.over,
                          padding: const EdgeInsets.all(2),
                          borderRadius: BorderRadius.circular(8),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              minHeight: 12,
                              value: (p.$2.abs() / scale).clamp(0.0, 1.0).toDouble(),
                              color: levelColor(_lvl(p), context),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 78,
                        child: Text(
                          _power(p.$2),
                          textAlign: TextAlign.end,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                ),
              if (phases.any((p) => p.$3 != null || p.$4 != null)) ...[
                const SizedBox(height: 4),
                Text(
                  [
                    for (final p in phases)
                      '${p.$1}: ${[
                        if (p.$3 != null) '${fmtNum(p.$3!, 0)} V',
                        if (p.$4 != null) '${fmtNum(p.$4!, 1)} A',
                      ].join(' · ')}',
                  ].join('   '),
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if (total == null && phases.isEmpty)
                Text('A mérő nem ad pillanatnyi teljesítményt.', style: theme.textTheme.bodySmall),
              const SizedBox(height: 6),
              Text(
                'Frissítve: ${DateFormat('HH:mm:ss').format(d.at)}  ·  ${context.read<AppState>().settings.p1IntervalSec} mp  ·  koppints a részletekért',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
        ),
      ),
    );
  }
}
