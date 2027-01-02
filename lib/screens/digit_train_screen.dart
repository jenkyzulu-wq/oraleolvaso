import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../services/digit_learning.dart';
import '../services/digit_matcher.dart';
import '../services/digit_store.dart';
import '../widgets/reading_image.dart';

/// Egy ujjlenyomat megjeleníthető PNG-je.
Uint8List _printPng(Uint8List p) {
  final im = img.Image(width: DigitMatcher.cw, height: DigitMatcher.ch);
  for (var y = 0; y < DigitMatcher.ch; y++) {
    for (var x = 0; x < DigitMatcher.cw; x++) {
      final v = p[y * DigitMatcher.cw + x];
      im.setPixelRgb(x, y, v, v, v);
    }
  }
  return Uint8List.fromList(img.encodePng(im));
}

/// A tanult számjegy-sablonok kezelése: mintatár, tanítás a korábbi leolvasásokból, és egy
/// leolvasás celláinak megnézése / javítása (a javítás új minta lesz).
class DigitTrainScreen extends StatefulWidget {
  const DigitTrainScreen({super.key});

  @override
  State<DigitTrainScreen> createState() => _DigitTrainScreenState();
}

class _DigitTrainScreenState extends State<DigitTrainScreen> {
  int? _meterId;
  bool _busy = false;
  List<DigitSample> _samples = [];

  static final DateFormat _fmt = DateFormat('MM.dd HH:mm');

  Meter? _meter(AppState app) {
    final m = app.meterById(_meterId);
    if (m != null) return m;
    final list = app.meters.where((x) => x.id != null).toList();
    return list.isEmpty ? null : list.first;
  }

  Future<void> _load(Meter m) async {
    final s = await DigitStore.samples(m.id!);
    if (!mounted) return;
    setState(() => _samples = s);
  }

  Future<void> _train(AppState app, Meter m) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    int n;
    try {
      n = await app.trainFromHistory(m);
    } catch (e) {
      n = -1;
    }
    await _load(m);
    if (!mounted) return;
    setState(() => _busy = false);
    messenger.showSnackBar(SnackBar(
        content: Text(n < 0 ? 'A tanítás nem sikerült.' : 'Betanítva: $n új minta a korábbi leolvasásokból.')));
  }

  Future<void> _clear(AppState app, Meter m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Minden minta törlése?'),
        content: Text('A(z) ${m.name} összes tanult számjegy-mintája törlődik.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Mégse')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Törlés')),
        ],
      ),
    );
    if (ok != true) return;
    await app.clearTemplates(m);
    await _load(m);
  }

  Future<void> _deleteSample(Meter m, DigitSample s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Törlöd ezt a(z) ${s.digit} mintát?'),
        content: Image.memory(_printPng(s.data), width: 80, height: 120, filterQuality: FilterQuality.none),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Mégse')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Törlés')),
        ],
      ),
    );
    if (ok != true) return;
    await DigitStore.delete(m.id!, s.id);
    await _load(m);
  }

  Future<void> _openReading(Meter m, Reading r) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _CellsScreen(meter: m, reading: r)));
    await _load(m);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final theme = Theme.of(context);
    final m = _meter(app);
    if (m != null && _meterId != m.id) {
      _meterId = m.id;
      _load(m);
    }
    final candidates = app.meters.where((x) => x.id != null).toList();
    final counts = DigitStore.counts(_samples);
    final missing = [for (var d = 0; d < 10; d++) if (counts[d] == 0) d];
    final readings = m == null ? <Reading>[] : app.readingsFor(m.id!).where((r) => r.imageIsCrop).take(30).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Tanult számjegyek')),
      body: m == null
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Nincs olvasható óra.')))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (candidates.length > 1)
                  DropdownButtonFormField<int>(
                    initialValue: m.id,
                    decoration: const InputDecoration(labelText: 'Óra'),
                    items: [for (final x in candidates) DropdownMenuItem(value: x.id, child: Text(x.name))],
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        _meterId = v;
                        _samples = [];
                      });
                      final nm = app.meterById(v);
                      if (nm != null) _load(nm);
                    },
                  ),
                const SizedBox(height: 8),
                Text(
                  'Az app a számsort számjegyenként cellákra vágja, és a cellákat az itt tárolt mintákhoz '
                  'hasonlítja. A mintákat az elfogadott leolvasásaidból tanulja, magától. '
                  'Ahol nem biztos benne, az ML Kit olvas.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Text('${_samples.length} minta (legalább ${DigitMatcher.minSamples} kell a használathoz)',
                    style: theme.textTheme.titleSmall),
                if (missing.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Hiányzó számjegyek: ${missing.join(', ')}',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                  ),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _train(app, m),
                    icon: _busy
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.school_outlined),
                    label: const Text('Tanítás a korábbi leolvasásokból'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy || _samples.isEmpty ? null : () => _clear(app, m),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Minták törlése'),
                  ),
                ]),
                const SizedBox(height: 16),
                for (var d = 0; d < 10; d++) ...[
                  Row(children: [
                    SizedBox(width: 24, child: Text('$d', style: theme.textTheme.titleMedium)),
                    Expanded(
                      child: Wrap(spacing: 4, runSpacing: 4, children: [
                        for (final s in _samples.where((x) => x.digit == d))
                          GestureDetector(
                            onTap: () => _deleteSample(m, s),
                            child: Container(
                              decoration: BoxDecoration(border: Border.all(color: theme.dividerColor)),
                              child: Image.memory(_printPng(s.data),
                                  width: 30, height: 45, filterQuality: FilterQuality.none, gaplessPlayback: true),
                            ),
                          ),
                        if (counts[d] == 0) Text('nincs minta', style: theme.textTheme.bodySmall),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 6),
                ],
                const Divider(height: 28),
                Text('Leolvasás celláinak megnézése és javítása', style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text('Válassz egy leolvasást: látod, mit ismer fel a cellákban, és a hibásat kijavíthatod.',
                    style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
                if (readings.isEmpty)
                  Text('Még nincs kivágott számsoros leolvasás.', style: theme.textTheme.bodySmall),
                for (final r in readings)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: SizedBox(
                        width: 90, height: 40, child: ClipRRect(borderRadius: BorderRadius.circular(4), child: ReadingImage(reading: r))),
                    title: Text(r.value != null ? m.format(r.value!) : (r.localValue != null ? m.format(r.localValue!) : '—')),
                    subtitle: Text('${_fmt.format(r.takenAt)}${r.confirmed ? ' · jóváhagyott' : ''}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openReading(m, r),
                  ),
              ],
            ),
    );
  }
}

/// Egy leolvasás cellái: a felismerés, és a számjegyek javítása betanítással.
class _CellsScreen extends StatefulWidget {
  final Meter meter;
  final Reading reading;
  const _CellsScreen({required this.meter, required this.reading});

  @override
  State<_CellsScreen> createState() => _CellsScreenState();
}

class _CellsScreenState extends State<_CellsScreen> {
  CellExtract? _ex;
  List<CellMatch> _ms = [];
  List<String> _labels = [];
  bool _loading = true;
  String? _err;
  int _samples = 0;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    final app = context.read<AppState>();
    final m = widget.meter, r = widget.reading;
    try {
      final bytes = await app.imageBytes(r);
      if (bytes == null) throw 'nincs kép';
      final ex = await DigitStore.cells(bytes, m, preview: true);
      if (ex == null) throw 'a számsor nem vágható cellákra';
      final s = await DigitStore.samples(m.id!);
      final ms = s.isEmpty ? <CellMatch>[] : await DigitStore.match(ex.prints, s);
      var known = DigitLearning.digitsOf(m, r.value ?? r.localValue);
      // az LCD kevesebb jegyet mutathat a beállítottnál: a vezető nullák elhagyhatók
      if (m.isLcd && known != null && known.length > ex.prints.length) {
        final extra = known.length - ex.prints.length;
        known = known.substring(0, extra) == '0' * extra ? known.substring(extra) : null;
      }
      final labels = <String>[];
      for (var i = 0; i < ex.prints.length; i++) {
        if (known != null && known.length == ex.prints.length) {
          labels.add(known[i]);
        } else if (i < ms.length && ms[i].digit >= 0) {
          labels.add('${ms[i].digit}');
        } else {
          labels.add('?');
        }
      }
      if (!mounted) return;
      setState(() {
        _ex = ex;
        _ms = ms;
        _labels = labels;
        _samples = s.length;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _err = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _pick(int i) async {
    final v = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('${i + 1}. számjegy'),
        children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (var d = 0; d < 10; d++)
              SizedBox(
                width: 52,
                child: OutlinedButton(onPressed: () => Navigator.pop(c, '$d'), child: Text('$d')),
              ),
          ]),
        ],
      ),
    );
    if (v == null) return;
    setState(() => _labels[i] = v);
  }

  Future<void> _learn() async {
    final ex = _ex;
    if (ex == null || _labels.contains('?')) return;
    final messenger = ScaffoldMessenger.of(context);
    final n = await DigitStore.learn(widget.meter.id!, ex.prints, _labels.join());
    final s = await DigitStore.samples(widget.meter.id!);
    final ms = await DigitStore.match(ex.prints, s);
    if (!mounted) return;
    setState(() {
      _ms = ms;
      _samples = s.length;
    });
    messenger.showSnackBar(SnackBar(content: Text('Betanítva: $n új minta.')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ex = _ex;
    return Scaffold(
      appBar: AppBar(title: const Text('Cellák')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _err != null || ex == null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Nem sikerült: $_err')))
              : ListView(padding: const EdgeInsets.all(16), children: [
                  SizedBox(
                      height: 70,
                      child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: ReadingImage(reading: widget.reading, fit: BoxFit.contain))),
                  const SizedBox(height: 12),
                  Text('Koppints egy cellára a számjegy átírásához. A „Betanítás” az itt látható számjegyeket '
                      'menti mintának.',
                      style: theme.textTheme.bodySmall),
                  const SizedBox(height: 12),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (var i = 0; i < ex.previews.length; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: InkWell(
                            onTap: () => _pick(i),
                            child: Column(children: [
                              Image.memory(ex.previews[i], fit: BoxFit.contain, gaplessPlayback: true),
                              const SizedBox(height: 4),
                              Text(i < _ms.length && _ms[i].digit >= 0 ? '${_ms[i].digit}' : '–',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                      color: i < _ms.length && _ms[i].ok ? null : theme.colorScheme.error)),
                              Text(i < _ms.length && _ms[i].digit >= 0 ? _ms[i].sim.toStringAsFixed(2) : '',
                                  style: theme.textTheme.labelSmall),
                              const Divider(height: 8),
                              Text(_labels[i],
                                  style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.primary)),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 8),
                  Text('Felső sor: a tanult felismerés (piros: nem biztos), alsó sor: a számjegy, amit betanítanál.',
                      style: theme.textTheme.bodySmall),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _labels.contains('?') ? null : _learn,
                    icon: const Icon(Icons.school_outlined),
                    label: Text('Betanítás ($_samples minta van)'),
                  ),
                ]),
    );
  }
}
