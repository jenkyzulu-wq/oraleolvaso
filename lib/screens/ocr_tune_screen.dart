import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app_state.dart';
import '../models.dart';
import '../services/image_prep.dart';
import '../services/local_ocr.dart';
import '../services/ocr_autotune.dart';
import '../widgets/autotune_dialog.dart';
import '../services/ocr_tuning.dart';
import '../services/pipeline.dart';
import '../services/tesseract_service.dart';
import 'camera_screen.dart';

/// Kép- és OCR-hangolás: lépésenként összeállítható képfeldolgozási lánc (szürke, kontraszt,
/// inverz...), külön lánc a fekete egész és a piros tizedes számjegyekre, felismerő motor
/// paraméterekkel, sablonok, automatikus hangolás részletes naplóval, és megosztás.
class OcrTuneScreen extends StatefulWidget {
  const OcrTuneScreen({super.key});

  @override
  State<OcrTuneScreen> createState() => _OcrTuneScreenState();
}

class _OcrTuneScreenState extends State<OcrTuneScreen> {
  late OcrTuning _t;
  int? _meterId;
  Uint8List? _sample; // a kivágott számsor (JPEG, teljes felbontás)
  Uint8List? _small; // előnézethez kicsinyítve
  String? _samplePath;
  Uint8List? _prevInt;
  Uint8List? _prevDec;
  double? _autoFrac;
  String _autoSrc = '';
  double _autoStrength = 0;
  int _gen = 0;
  Timer? _debounce;
  final _target = TextEditingController();
  final _whitelist = TextEditingController();

  bool _busy = false;
  String? _result;
  bool? _ok;
  String? _info;
  Map<String, dynamic>? _log; // a Kipróbálás naplója
  Map<String, dynamic>? _autoLog; // az automatikus keresés naplója
  final Map<String, bool> _langs = {};

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    _t = app.settings.ocrTuning;
    _whitelist.text = _t.whitelist;
    if (app.meters.isNotEmpty) _meterId = app.meters.first.id;
    unawaited(_checkLangs());
  }

  Future<void> _checkLangs() async {
    for (final l in TesseractService.langs) {
      _langs[l.id] = await TesseractService.hasLang(l.id);
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _target.dispose();
    _whitelist.dispose();
    final sp = _samplePath;
    if (sp != null) {
      try {
        File(sp).deleteSync();
      } catch (_) {}
    }
    super.dispose();
  }

  Meter? get _meter => context.read<AppState>().meterById(_meterId);

  double? get _targetValue =>
      double.tryParse(_target.text.trim().replaceAll(',', '.').replaceAll(' ', ''));

  // ---------------------------------------------------------------- minta

  Future<void> _setSample(String path, CropFraction? crop) async {
    final prep = await ImagePrep.prepare(path, crop: crop, cropOnly: crop != null);
    final bytes = crop != null ? prep?.crop : prep?.full;
    if (bytes == null) return;
    final tmp = await getTemporaryDirectory();
    final f = File(p.join(tmp.path, 'tune_sample.jpg'));
    await f.writeAsBytes(bytes);
    final small = await compute(downscaleSync, bytes);
    if (!mounted) return;
    setState(() {
      _sample = bytes;
      _small = small;
      _samplePath = f.path;
      _result = null;
      _ok = null;
      _info = null;
      _log = null;
      _autoLog = null;
      _autoFrac = null;
    });
    unawaited(_detectSplit());
    _schedulePreview();
  }

  Future<void> _fromCamera() async {
    final res = await Navigator.of(context)
        .push<CaptureResult>(MaterialPageRoute(builder: (_) => const CameraScreen()));
    if (res == null || !mounted) return;
    if (res.meterId != null) setState(() => _meterId = res.meterId);
    await _setSample(res.path, res.crop);
  }

  Future<void> _fromGallery() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null || !mounted) return;
    await _setSample(x.path, null);
  }

  Future<void> _detectSplit() async {
    final m = _meter, s = _small;
    if (m == null || s == null) return;
    final r = await compute(detectSplitSync, SplitArgs(s, m.intDigits, m.decDigits));
    if (!mounted) return;
    setState(() {
      _autoFrac = r.frac;
      _autoSrc = r.source;
      _autoStrength = r.strength;
    });
    _schedulePreview();
  }

  // ------------------------------------------------------------- előnézet

  double get _splitNow => _t.splitMode == 'manual' ? _t.splitFrac : (_autoFrac ?? _t.splitFrac);

  void _set(OcrTuning t) {
    setState(() {
      _t = t;
      _ok = null;
      _result = null;
    });
    _schedulePreview();
  }

  void _schedulePreview() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 90), () async {
      final s = _small;
      if (s == null) return;
      final gen = ++_gen;
      final decSteps = _t.decSteps.isEmpty ? _t.steps : _t.decSteps;
      Uint8List? a, b;
      if (_t.splitOn) {
        final f = _splitNow;
        a = await compute(runPipelineSync, PipeArgs(s, _t.steps, x0: 0, x1: f));
        b = await compute(runPipelineSync, PipeArgs(s, decSteps, x0: f, x1: 1));
      } else {
        a = await compute(runPipelineSync, PipeArgs(s, _t.steps));
        b = null;
      }
      if (!mounted || gen != _gen) return;
      setState(() {
        _prevInt = a != null && a.isNotEmpty ? a : null;
        _prevDec = b != null && b.isNotEmpty ? b : null;
      });
    });
  }

  // ---------------------------------------------------------- felismerés

  Future<void> _try() async {
    final m = _meter, path = _samplePath;
    if (m == null || path == null) return;
    setState(() {
      _busy = true;
      _result = null;
      _ok = null;
    });
    try {
      final trace = <Map<String, dynamic>>[];
      final sw = Stopwatch()..start();
      final r = await LocalOcr.read(path, m, enhance: true, tuning: _t, trace: trace);
      final assets = await TesseractService.assetInfo();
      final target = _targetValue;
      final match = target != null && r.value != null && (r.value! - target).abs() < 0.5 / _pow10(m.decDigits);
      if (!mounted) return;
      setState(() {
        _result = r.value == null
            ? 'Nem sikerült számot olvasni (nyers: "${r.raw}")'
            : '${m.format(r.value!)} ${m.unit}';
        _ok = target == null ? null : match;
        _log = {
          'app': 'Óraleolvasó',
          'type': 'ocr-try-log',
          'created': DateTime.now().toIso8601String(),
          'meter': {'name': m.name, 'type': m.type, 'intDigits': m.intDigits, 'decDigits': m.decDigits},
          'target': target,
          'tuning': _t.toJson(),
          'result': {'value': r.value, 'raw': r.raw, 'split': r.split, 'match': match, 'ms': sw.elapsedMilliseconds},
          'trace': trace,
          'tessdata': _langs,
          'tessdataAssets': assets,
        };
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static double _pow10(int n) {
    var r = 1.0;
    for (var i = 0; i < n; i++) {
      r *= 10;
    }
    return r;
  }

  Future<void> _auto() async {
    final m = _meter, s = _sample, target = _targetValue;
    if (m == null || s == null) return;
    if (target == null) {
      setState(() => _info = 'Írd be a helyes mérőállást az automatikus kereséshez.');
      return;
    }
    final session = AutoTuneSession(sample: s, meter: m, target: target, start: _t);
    setState(() {
      _busy = true;
      _info = null;
      _result = null;
      _ok = null;
    });
    unawaited(session.startRun());
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AutoTuneDialog(
        session: session,
        onShare: () => _shareBundle(session.best, autoLog: session.buildLog()),
      ),
    );
    // bezáráskor a legjobb eddigi beállítás kerül be
    session.stop();
    await session.done;
    if (!mounted) return;
    setState(() {
      _busy = false;
      _t = session.best.copyWith(name: _t.name);
      _whitelist.text = _t.whitelist;
      _autoLog = session.buildLog();
      _info = 'A legjobb beállítás betöltve: ${(session.bestScore * 100).round()}% '
          '(${session.bestEngine.isEmpty ? '–' : session.bestEngine}), ${session.trials} próba. '
          'Az Alkalmaz gombbal mented, a Megosztás elküldi a naplót.';
    });
    _schedulePreview();
  }

  // --------------------------------------------------------------- sablon

  List<OcrTuning> _allTemplates(AppState app) => [...OcrTuning.builtIns, ...app.settings.ocrTemplates];

  Future<void> _saveTemplate() async {
    final app = context.read<AppState>();
    final c = TextEditingController(text: _t.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mentés sablonként'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(labelText: 'Sablon neve')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Mégse')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Mentés')),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final tpl = _t.copyWith(name: name);
    app.settings.ocrTemplates = [
      for (final e in app.settings.ocrTemplates)
        if (e.name != name) e,
      tpl,
    ];
    await app.saveSettings();
    if (!mounted) return;
    setState(() => _t = tpl);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sablon mentve: $name')));
  }

  Future<void> _deleteTemplate() async {
    final app = context.read<AppState>();
    app.settings.ocrTemplates = [for (final e in app.settings.ocrTemplates) if (e.name != _t.name) e];
    await app.saveSettings();
    if (mounted) setState(() {});
  }

  Future<void> _importTemplate() async {
    final picked = await FilePicker.pickFiles(type: FileType.any);
    final path = picked?.single.path;
    if (path == null) return;
    try {
      final j = jsonDecode(await File(path).readAsString());
      final map = j is Map && j['tuning'] is Map ? j['tuning'] : j;
      final t = OcrTuning.fromJson(map);
      if (!mounted) return;
      _set(t);
      _whitelist.text = t.whitelist;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Nem sikerült beolvasni: $e')));
      }
    }
  }

  // ------------------------------------------------------------ megosztás

  Future<void> _share() => _shareBundle(_t);

  /// Megosztási csomag: sablon, mintakép, a feldolgozott képek (egész / tizedes), a kipróbálás
  /// naplója és az automatikus keresés naplója.
  Future<void> _shareBundle(OcrTuning tuning, {Map<String, dynamic>? autoLog}) async {
    final tmp = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final files = <XFile>[];
    const enc = JsonEncoder.withIndent('  ');
    Future<void> addJson(String name, Object data) async {
      final f = File(p.join(tmp.path, name));
      await f.writeAsString(enc.convert(data));
      files.add(XFile(f.path, mimeType: 'application/json'));
    }

    Future<void> addPng(String name, Uint8List? bytes) async {
      if (bytes == null || bytes.isEmpty) return;
      final f = File(p.join(tmp.path, name));
      await f.writeAsBytes(bytes);
      files.add(XFile(f.path, mimeType: 'image/png'));
    }

    await addJson('oraleolvaso_ocr_sablon_$stamp.json', {'type': 'ocr-template', 'tuning': tuning.toJson()});
    final s = _sample;
    if (s != null) {
      final img = File(p.join(tmp.path, 'oraleolvaso_minta_$stamp.jpg'));
      await img.writeAsBytes(s);
      files.add(XFile(img.path, mimeType: 'image/jpeg'));
      // a feldolgozott képek teljes felbontáson, az éppen megosztott beállítással
      try {
        final decSteps = tuning.decSteps.isEmpty ? tuning.steps : tuning.decSteps;
        if (tuning.splitOn) {
          final f = tuning.splitMode == 'manual' ? tuning.splitFrac : (_autoFrac ?? tuning.splitFrac);
          await addPng('oraleolvaso_feldolgozott_egesz_$stamp.png',
              await compute(runPipelineSync, PipeArgs(s, tuning.steps, x0: 0, x1: f)));
          await addPng('oraleolvaso_feldolgozott_tizedes_$stamp.png',
              await compute(runPipelineSync, PipeArgs(s, decSteps, x0: f, x1: 1)));
        } else {
          await addPng('oraleolvaso_feldolgozott_$stamp.png', await compute(runPipelineSync, PipeArgs(s, tuning.steps)));
        }
      } catch (_) {}
    }
    if (_log != null) await addJson('oraleolvaso_ocr_kiprobalas_naplo_$stamp.json', _log!);
    final al = autoLog ?? _autoLog;
    if (al != null) await addJson('oraleolvaso_ocr_automata_naplo_$stamp.json', al);
    await Share.shareXFiles(files,
        subject: 'Óraleolvasó OCR hangolás', text: 'OCR beállítások, mintakép, feldolgozott képek és naplók');
  }

  /// Tesseract diagnosztika: mi van az app csomagjában, és egy próbafelismerés pontos hibaüzenete.
  Future<void> _tessDiag() async {
    setState(() => _busy = true);
    final buf = StringBuffer();
    try {
      final info = await TesseractService.assetInfo();
      buf.writeln('Csomagolt tessdata fájlok: ${info['tessdata'] ?? info['manifestError']}');
      buf.writeln('tessdata_config.json: ${info['config'] ?? info['configError']}');
      for (final l in TesseractService.langs) {
        final has = await TesseractService.hasLang(l.id);
        buf.writeln('\n${l.id}: ${has ? 'benne van az appban' : 'NINCS az appban'}');
        if (has && _samplePath != null) {
          final r = await TesseractService.recognize(_samplePath!, l.id, psm: 7);
          buf.writeln('  próbafelismerés: ${r.error != null ? 'HIBA: ${r.error}' : '"${r.text.text}"'}');
        }
      }
      if (_samplePath == null) buf.writeln('\n(Mintakép nélkül próbafelismerés nem fut.)');
    } catch (e) {
      buf.writeln('Hiba: $e');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tesseract diagnosztika'),
        content: SingleChildScrollView(child: SelectableText(buf.toString())),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Bezár'))],
      ),
    );
  }

  Future<void> _apply() async {
    final app = context.read<AppState>();
    app.settings.ocrTuning = _t;
    await app.saveSettings();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Mentve: az élő olvasás ezt a beállítást használja.')));
  }

  // ------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final theme = Theme.of(context);
    final canRun = _sample != null && _meter != null && !_busy;
    final templates = _allTemplates(app);
    final tplIndex = templates.indexWhere((e) => e.name == _t.name && e.name.isNotEmpty);
    final saved = app.settings.ocrTemplates.any((e) => e.name == _t.name && _t.name.isNotEmpty);

    return Scaffold(
      appBar: AppBar(title: const Text('Kép- és OCR-hangolás')),
      body: Column(children: [
        if (_sample != null) _dock(theme),
        Expanded(
          child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
              'Készíts mintaképet, írd be a helyes mérőállást, állítsd össze a képfeldolgozási lépéseket '
              '(az előnézet azonnal követi), vagy bízd az automatikus keresésre. A beállítás, a kép és a napló megosztható.'),
          const SizedBox(height: 12),
          if (app.meters.isEmpty)
            const Text('Előbb vegyél fel egy órát az Órák nyilvántartásában.')
          else ...[
            DropdownButtonFormField<int>(
              value: _meterId,
              decoration: const InputDecoration(labelText: 'Óra'),
              items: [for (final m in app.meters) DropdownMenuItem(value: m.id, child: Text(m.name))],
              onChanged: _busy
                  ? null
                  : (v) {
                      setState(() => _meterId = v);
                      unawaited(_detectSplit());
                    },
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _fromCamera,
                  icon: const Icon(Icons.photo_camera),
                  label: const Text('Mintakép'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _fromGallery,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Galéria'),
                ),
              ),
            ]),
          ],
          if (_sample != null) ...[
            const SizedBox(height: 12),
            Text('Eredeti', style: theme.textTheme.labelMedium),
            const SizedBox(height: 4),
            _original(),
            const SizedBox(height: 8),
            const SizedBox(height: 12),
            TextField(
              controller: _target,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Helyes mérőállás a képen',
                helperText: 'Ezt keresi az automatikus mód, és ezzel veti össze a felismerést.',
                helperMaxLines: 2,
              ),
              onChanged: (_) => setState(() => _ok = null),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: canRun ? _try : null,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Kipróbálás'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: canRun ? _auto : null,
                  icon: const Icon(Icons.auto_fix_high),
                  label: const Text('Automatikus'),
                ),
              ),
            ]),
            if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
            if (_result != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(children: [
                  Icon(
                    _ok == null ? Icons.help_outline : (_ok! ? Icons.check_circle : Icons.cancel),
                    color: _ok == null ? null : (_ok! ? Colors.green : theme.colorScheme.error),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Felismerve: $_result${_ok == null ? '' : _ok! ? ' (egyezik)' : ' (nem egyezik)'}',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ]),
              ),
            if (_info != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_info!)),
            const Divider(height: 32),
            Text('Sablonok', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              value: tplIndex < 0 ? null : tplIndex,
              hint: Text(_t.name.isEmpty ? 'Egyedi beállítás' : _t.name),
              decoration: const InputDecoration(labelText: 'Betöltés sablonból'),
              items: [
                for (var i = 0; i < templates.length; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(i < OcrTuning.builtIns.length ? '${templates[i].name} (beépített)' : templates[i].name,
                        overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (i) {
                      if (i == null) return;
                      _set(templates[i]);
                      _whitelist.text = templates[i].whitelist;
                    },
            ),
            const SizedBox(height: 4),
            Wrap(spacing: 8, children: [
              TextButton.icon(onPressed: _busy ? null : _saveTemplate, icon: const Icon(Icons.save_outlined), label: const Text('Mentés sablonként')),
              if (saved)
                TextButton.icon(onPressed: _busy ? null : _deleteTemplate, icon: const Icon(Icons.delete_outline), label: const Text('Törlés')),
              TextButton.icon(onPressed: _busy ? null : _importTemplate, icon: const Icon(Icons.file_open_outlined), label: const Text('Importálás')),
            ]),
          ],
          if (_sample != null) ..._editor(theme),
          const SizedBox(height: 32),
        ],
          ),
        ),
      ]),
    );
  }

  /// A képernyő tetejére rögzített sáv: a feldolgozott kép mindig látszik, amíg a
  /// csúszkákat állítod.
  Widget _dock(ThemeData theme) {
    return Material(
      elevation: 3,
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_t.splitOn ? 'Feldolgozott kép: egész | tizedes' : 'Feldolgozott kép', style: theme.textTheme.labelSmall),
            const SizedBox(height: 3),
            if (_t.splitOn)
              Row(children: [
                Expanded(flex: 3, child: _pic(_prevInt)),
                const SizedBox(width: 6),
                Expanded(flex: 2, child: _pic(_prevDec)),
              ])
            else
              _pic(_prevInt),
            if (_result != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(children: [
                  Icon(_ok == null ? Icons.help_outline : (_ok! ? Icons.check_circle : Icons.cancel),
                      size: 16, color: _ok == null ? null : (_ok! ? Colors.green : theme.colorScheme.error)),
                  const SizedBox(width: 6),
                  Expanded(child: Text(_result!, style: theme.textTheme.bodySmall, overflow: TextOverflow.ellipsis)),
                ]),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _editor(ThemeData theme) {
    final hasLang = _langs[_t.tessLang] == true;
    return [
      const Divider(height: 32),
      Text('Szétválasztás: fekete egész / piros tizedes', style: theme.textTheme.titleMedium),
      const SizedBox(height: 8),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'off', label: Text('Ki')),
          ButtonSegment(value: 'auto', label: Text('Automatikus')),
          ButtonSegment(value: 'manual', label: Text('Kézi')),
        ],
        selected: {_t.splitMode},
        onSelectionChanged: _busy ? null : (v) => _set(_t.copyWith(splitMode: v.first)),
      ),
      if (_t.splitOn) ...[
        const SizedBox(height: 4),
        Text(
          _t.splitMode == 'auto'
              ? 'Talált határ: ${_autoFrac == null ? '–' : (_autoFrac! * 100).round()}% '
                  '(${_autoSrc == 'color' ? 'a piros zóna kezdete, erősség ${_autoStrength.toStringAsFixed(2)}' : 'a számjegyek számából becsülve, nincs egyértelmű piros zóna'})'
              : 'Határ helye: ${(_t.splitFrac * 100).round()}% (a kamera képén a sárga vonal húzásával is állítható)',
          style: theme.textTheme.bodySmall,
        ),
        if (_t.splitMode == 'manual')
          Slider(
            min: 0.05,
            max: 0.95,
            value: _t.splitFrac.clamp(0.05, 0.95).toDouble(),
            onChanged: _busy ? null : (v) => _set(_t.copyWith(splitFrac: v)),
          ),
        const Text('Külön képfeldolgozási lánc és külön felismerés az egész és a tizedes számjegyekre.'),
      ],
      const Divider(height: 32),
      Text('Felismerő motor', style: theme.textTheme.titleMedium),
      const SizedBox(height: 8),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'mlkit', label: Text('ML Kit')),
          ButtonSegment(value: 'tesseract', label: Text('Tesseract')),
          ButtonSegment(value: 'both', label: Text('Mindkettő')),
        ],
        selected: {_t.engine},
        onSelectionChanged: _busy ? null : (v) => _set(_t.copyWith(engine: v.first)),
      ),
      if (_t.engine != 'mlkit') ...[
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _t.tessLang,
          decoration: const InputDecoration(labelText: 'Tesseract nyelvi adat'),
          items: [for (final l in TesseractService.langs) DropdownMenuItem(value: l.id, child: Text(l.label))],
          onChanged: _busy ? null : (v) => v == null ? null : _set(_t.copyWith(tessLang: v)),
        ),
        const SizedBox(height: 4),
        Row(children: [
          Icon(hasLang ? Icons.check_circle : Icons.warning_amber_outlined, size: 18, color: hasLang ? Colors.green : null),
          const SizedBox(width: 6),
          Expanded(
            child: Text(hasLang
                ? 'A nyelvi adat az appban van.'
                : 'Ez a nyelvi adat nincs az appban (assets/tessdata, lásd a README.txt-t), addig az ML Kit olvas.'),
          ),
        ]),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          value: const [3, 6, 7, 8, 13].contains(_t.psm) ? _t.psm : 7,
          decoration: const InputDecoration(labelText: 'Oldalszegmentálás (PSM)'),
          items: const [
            DropdownMenuItem(value: 7, child: Text('7: egy szövegsor (ajánlott)')),
            DropdownMenuItem(value: 8, child: Text('8: egy szó')),
            DropdownMenuItem(value: 13, child: Text('13: nyers sor')),
            DropdownMenuItem(value: 6, child: Text('6: egy egységes szövegblokk')),
            DropdownMenuItem(value: 3, child: Text('3: teljes automatikus')),
          ],
          onChanged: _busy ? null : (v) => v == null ? null : _set(_t.copyWith(psm: v)),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _whitelist,
          decoration: const InputDecoration(labelText: 'Engedélyezett karakterek', helperText: 'Üresen minden karakter engedett.'),
          onChanged: (v) => _t = _t.copyWith(whitelist: v),
        ),
      ],
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Az eredeti kép is szavaz'),
        subtitle: const Text('Kikapcsolva csak a feldolgozott kép olvasódik: gyorsabb.'),
        value: _t.useOriginal,
        onChanged: _busy ? null : (v) => _set(_t.copyWith(useOriginal: v)),
      ),
      const Divider(height: 32),
      Text(_t.splitOn ? 'Képfeldolgozás: egész számjegyek' : 'Képfeldolgozás lépései', style: theme.textTheme.titleMedium),
      const SizedBox(height: 4),
      if (!_t.usesPipeline)
        const Text('Nincs lépés: a régi automatikus többváltozatos mód működik. Adj hozzá lépést a saját lánchoz.'),
      _StepsEditor(
        steps: _t.steps,
        enabled: !_busy,
        onChanged: (s) => _set(_t.copyWith(steps: s)),
      ),
      if (_t.splitOn) ...[
        const Divider(height: 32),
        Text('Képfeldolgozás: tizedes számjegyek', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        if (_t.decSteps.isEmpty) const Text('Üresen az egész számjegyek láncát használja.'),
        _StepsEditor(
          steps: _t.decSteps,
          enabled: !_busy,
          onChanged: (s) => _set(_t.copyWith(decSteps: s)),
        ),
        TextButton.icon(
          onPressed: _busy ? null : () => _set(_t.copyWith(decSteps: [..._t.steps])),
          icon: const Icon(Icons.copy_all),
          label: const Text('Az egész számjegyek láncának másolása ide'),
        ),
      ],
      const Divider(height: 32),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton(onPressed: _busy ? null : () => _set(const OcrTuning()), child: const Text('Alaphelyzet')),
        FilledButton.icon(onPressed: _busy ? null : _apply, icon: const Icon(Icons.check), label: const Text('Alkalmaz')),
        OutlinedButton.icon(onPressed: _busy ? null : _tessDiag, icon: const Icon(Icons.bug_report_outlined), label: const Text('Tesseract diagnosztika')),
        FilledButton.tonalIcon(onPressed: _busy ? null : _share, icon: const Icon(Icons.ios_share), label: const Text('Megosztás (beállítás, kép, napló)')),
      ]),
    ];
  }

  Widget _original() {
    final bytes = _sample;
    if (bytes == null) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (ctx, cons) => Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(_small ?? bytes, width: cons.maxWidth, fit: BoxFit.fitWidth, gaplessPlayback: true),
          ),
          if (_t.splitOn)
            Positioned.fill(
              child: Align(
                alignment: Alignment(_splitNow * 2 - 1, 0),
                child: Container(width: 3, color: Colors.amberAccent),
              ),
            ),
        ],
      ),
    );
  }

  Widget _pic(Uint8List? bytes) {
    if (bytes == null) return const SizedBox(height: 64, child: Center(child: Text('…')));
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        color: Colors.grey.shade700,
        width: double.infinity,
        child: Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true, height: 64),
      ),
    );
  }
}

/// Képfeldolgozási lépések szerkesztője: sorrend, paraméterek, törlés, hozzáadás.
class _StepsEditor extends StatelessWidget {
  final List<OcrStep> steps;
  final bool enabled;
  final ValueChanged<List<OcrStep>> onChanged;
  const _StepsEditor({required this.steps, required this.enabled, required this.onChanged});

  void _replace(int i, OcrStep s) {
    final n = [...steps];
    n[i] = s;
    onChanged(n);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < steps.length; i++) _row(context, i),
        Align(
          alignment: Alignment.centerLeft,
          child: PopupMenuButton<String>(
            enabled: enabled,
            onSelected: (t) => onChanged([...steps, OcrStep.fresh(t)]),
            itemBuilder: (_) => [
              for (final e in OcrStep.meta.entries) PopupMenuItem(value: e.key, child: Text(e.value.label)),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.add, color: enabled ? null : Theme.of(context).disabledColor),
                const SizedBox(width: 6),
                const Text('Lépés hozzáadása'),
              ]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, int i) {
    final s = steps[i];
    final m = OcrStep.meta[s.type]!;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              CircleAvatar(radius: 11, child: Text('${i + 1}', style: const TextStyle(fontSize: 12))),
              const SizedBox(width: 8),
              Expanded(child: Text(s.label, style: Theme.of(context).textTheme.titleSmall)),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Feljebb',
                onPressed: enabled && i > 0
                    ? () {
                        final n = [...steps];
                        n.insert(i - 1, n.removeAt(i));
                        onChanged(n);
                      }
                    : null,
                icon: const Icon(Icons.arrow_upward, size: 20),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Lejjebb',
                onPressed: enabled && i < steps.length - 1
                    ? () {
                        final n = [...steps];
                        n.insert(i + 1, n.removeAt(i));
                        onChanged(n);
                      }
                    : null,
                icon: const Icon(Icons.arrow_downward, size: 20),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Törlés',
                onPressed: enabled ? () => onChanged([...steps]..removeAt(i)) : null,
                icon: const Icon(Icons.close, size: 20),
              ),
            ]),
            if (s.type == 'gray')
              Wrap(spacing: 6, children: [
                for (final e in OcrStep.channelLabels.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: s.s == e.key,
                    onSelected: enabled ? (_) => _replace(i, s.copyWith(s: e.key)) : null,
                  ),
              ])
            else if (s.type == 'pad') ...[
              Wrap(spacing: 6, children: [
                for (final c in const ['auto', 'white', 'black'])
                  ChoiceChip(
                    label: Text(c == 'auto' ? 'háttérszín' : (c == 'white' ? 'fehér' : 'fekete')),
                    selected: s.s == c,
                    onSelected: enabled ? (_) => _replace(i, s.copyWith(s: c)) : null,
                  ),
              ]),
              _slider(i, s, m),
            ] else if (m.hasValue)
              _slider(i, s, m),
          ],
        ),
      ),
    );
  }

  Widget _slider(int i, OcrStep s, StepMeta m) => Slider(
        min: m.min!,
        max: m.max!,
        value: s.a.clamp(m.min!, m.max!).toDouble(),
        onChanged: enabled ? (v) => _replace(i, s.copyWith(a: _round(s.type, v))) : null,
      );

  static double _round(String type, double v) => switch (type) {
        'contrast' || 'gamma' => (v * 20).round() / 20,
        _ => v.roundToDouble(),
      };
}
