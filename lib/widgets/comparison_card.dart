// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../db.dart';
import '../format.dart';
import '../models.dart';
import '../services/comparison.dart';
import '../services/stats.dart';
import '../services/weather_service.dart';
import '../control_style.dart';

final DateFormat _d = DateFormat('yyyy.MM.dd');

/// Havi és éves összehasonlítás a tavalyi azonos időszakkal. Gázóránál a fűtési napfokkal
/// (20/12) igazítja az időjáráshoz, így látszik, hogy a változás a hidegebb teleknek vagy a
/// fogyasztásnak köszönhető.
class ComparisonCard extends StatefulWidget {
  final Meter meter;
  final MeterStats stats;
  const ComparisonCard({super.key, required this.meter, required this.stats});

  @override
  State<ComparisonCard> createState() => _ComparisonCardState();
}

class _ComparisonCardState extends State<ComparisonCard> {
  List<PeriodCmp> _cmps = const [];
  bool _loading = false;
  String? _error;
  int _stamp = 0; // az utolsó mérés alapján, hogy új mérésnél újraszámoljunk

  bool get _isGas => widget.meter.type == 'gas';

  @override
  void initState() {
    super.initState();
    _rebuild();
  }

  @override
  void didUpdateWidget(ComparisonCard old) {
    super.didUpdateWidget(old);
    final s = widget.stats.last?.takenAt.millisecondsSinceEpoch ?? 0;
    if (s != _stamp || old.meter.id != widget.meter.id) _rebuild();
  }

  void _rebuild() {
    _stamp = widget.stats.last?.takenAt.millisecondsSinceEpoch ?? 0;
    _cmps = buildComparisons(widget.stats);
    _error = null;
    if (_isGas && _cmps.isNotEmpty) _loadWeather();
  }

  Future<void> _loadWeather() async {
    final s = context.read<AppState>().settings;
    final lat = s.weatherLat, lon = s.weatherLon;
    if (lat == null || lon == null) return;
    final cmps = _cmps;
    var from = cmps.first.prevStart, to = cmps.first.curEnd;
    for (final c in cmps) {
      if (c.prevStart.isBefore(from)) from = c.prevStart;
      if (c.curEnd.isAfter(to)) to = c.curEnd;
    }
    void apply(Map<String, double> temps) {
      for (final c in cmps) {
        c.curHdd = WeatherService.hdd(temps, c.curStart, c.curEnd);
        c.prevHdd = WeatherService.hdd(temps, c.prevStart, c.prevEnd);
      }
    }

    apply(await Db.instance.tempsBetween(from, to)); // először ami offline megvan
    if (mounted) setState(() => _loading = true);
    try {
      await WeatherService.ensure(lat, lon, from, to);
      apply(await Db.instance.tempsBetween(from, to));
      if (mounted) setState(() => _error = null);
    } on WeatherException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Az időjárási adatok nem érhetők el: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickPlace() async {
    final app = context.read<AppState>();
    final place = await showDialog<Place>(context: context, builder: (_) => const _PlaceDialog());
    if (place == null) return;
    final s = app.settings;
    s.weatherLat = place.lat;
    s.weatherLon = place.lon;
    s.weatherPlace = place.name;
    await Db.instance.clearTemps();
    await s.save();
    if (!mounted) return;
    setState(() {});
    for (final c in _cmps) {
      c.curHdd = null;
      c.prevHdd = null;
    }
    await _loadWeather();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = widget.meter;
    final s = context.watch<AppState>().settings;

    if (_cmps.isEmpty) {
      return StyledCard(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            'Összehasonlítás a tavalyi időszakkal: ehhez legalább egy évnyi mérés kell, '
            'amelyik tavalyi hónapokat is lefed.',
            style: theme.textTheme.bodySmall,
          ),
        ),
      );
    }

    final hasPlace = s.weatherLat != null && s.weatherLon != null;
    String? group;
    final children = <Widget>[];
    for (final c in _cmps) {
      if (c.group != group) {
        group = c.group;
        children.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 2),
          child: Text(c.group, style: theme.textTheme.labelLarge),
        ));
      }
      children.add(_row(context, m, c));
    }

    return StyledCard(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Összehasonlítás a tavalyi időszakkal', style: theme.textTheme.titleMedium),
            if (_isGas) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(Icons.thermostat, size: 18, color: theme.colorScheme.outline),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      hasPlace
                          ? 'Időjárás: ${s.weatherPlace}'
                          : 'Állítsd be a helyet, hogy a fogyasztást az időjáráshoz (fűtési napfok) igazítsuk.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: _pickPlace,
                    child: Text(hasPlace ? 'Hely módosítása' : 'Hely beállítása'),
                  ),
                ],
              ),
              if (_loading) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_error!, style: TextStyle(color: theme.colorScheme.error, fontSize: 12)),
                ),
            ],
            ...children,
            if (_isGas && hasPlace) ...[
              const SizedBox(height: 10),
              Text(
                'Fűtési napfok (20/12): minden olyan napra, amikor a napi középhőmérséklet legfeljebb 12 °C, '
                '20 °C és a középhőmérséklet különbsége. A napfokra vetített érték a fogyasztás és a napfok '
                'hányadosa; a gáz nem fűtési része (főzés, melegvíz) miatt ez közelítés. Nyáron, kevés napfoknál '
                'nem értelmezhető. Időjárási adatok: Open-Meteo.com.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, Meter m, PeriodCmp c) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pct = c.deltaPercent;
    final less = c.delta < 0;
    final deltaColor = c.delta.abs() < 1e-9 ? scheme.outline : (less ? Colors.green.shade700 : Colors.deepOrange.shade700);
    final arrow = c.delta.abs() < 1e-9 ? Icons.drag_handle : (less ? Icons.arrow_downward : Icons.arrow_upward);
    final sign = c.delta > 0 ? '+' : '';

    final lines = <Widget>[
      Text(c.title, style: theme.textTheme.titleSmall),
      const SizedBox(height: 2),
      Text('${m.format(c.cur)} ${m.unit}  vs  ${m.format(c.prev)} ${m.unit}'),
      Row(
        children: [
          Icon(arrow, size: 16, color: deltaColor, semanticLabel: less ? 'kevesebb' : 'több'),
          const SizedBox(width: 4),
          Text(
            '$sign${m.format(c.delta)} ${m.unit}'
            '${pct == null ? '' : '  ($sign${fmtNum(pct, 1)}%)'}',
            style: TextStyle(color: deltaColor, fontWeight: FontWeight.w600),
          ),
        ],
      ),
      Text(
        '${_d.format(c.curStart)}–${_d.format(c.curEnd)}  vs  ${_d.format(c.prevStart)}–${_d.format(c.prevEnd)}',
        style: theme.textTheme.bodySmall,
      ),
    ];

    if (_isGas && c.curHdd != null && c.prevHdd != null) {
      final hp = c.prevHdd! > 0 ? (c.curHdd! / c.prevHdd! - 1) * 100 : null;
      final adj = c.adjustedPercent;
      lines.add(const SizedBox(height: 2));
      lines.add(Text(
        'Fűtési napfok: ${fmtNum(c.curHdd!, 0)} vs ${fmtNum(c.prevHdd!, 0)}'
        '${hp == null ? '' : '  (${hp > 0 ? '+' : ''}${fmtNum(hp, 1)}%)'}',
        style: theme.textTheme.bodySmall,
      ));
      lines.add(Text(
        adj == null
            ? 'Napfokra vetítve: ebben az időszakban kevés a fűtési napfok, nem értelmezhető.'
            : 'Napfokra vetítve: ${adj > 0 ? '+' : ''}${fmtNum(adj, 1)}% '
                '(${fmtNum(c.cur / c.curHdd!, 3)} vs ${fmtNum(c.prev / c.prevHdd!, 3)} ${m.unit}/napfok)',
        style: theme.textTheme.bodySmall?.copyWith(fontWeight: adj == null ? null : FontWeight.w600),
      ));
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: lines),
    );
  }
}

class _PlaceDialog extends StatefulWidget {
  const _PlaceDialog();

  @override
  State<_PlaceDialog> createState() => _PlaceDialogState();
}

class _PlaceDialogState extends State<_PlaceDialog> {
  final _q = TextEditingController();
  List<Place> _results = const [];
  bool _busy = false;
  String? _msg;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final r = await WeatherService.search(_q.text);
      if (mounted) setState(() => _results = r);
      if (r.isEmpty && mounted) setState(() => _msg = 'Nincs találat.');
    } on WeatherException catch (e) {
      if (mounted) setState(() => _msg = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Hely az időjáráshoz'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _q,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                labelText: 'Település neve',
                suffixIcon: IconButton(
                  tooltip: 'Keresés',
                  icon: const Icon(Icons.search),
                  onPressed: _busy ? null : _search,
                ),
              ),
            ),
            if (_busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
            if (_msg != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_msg!)),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in _results)
                    ListTile(
                      dense: true,
                      title: Text(p.name),
                      onTap: () => Navigator.pop(context, p),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Mégse'))],
    );
  }
}
