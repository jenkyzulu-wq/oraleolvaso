import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models.dart';
import 'local_ocr.dart';
import 'ocr_tuning.dart';
import 'pipeline.dart';
import 'tesseract_service.dart';

const double _eps = 1e-9;

/// Egy lefuttatott próba az élő naplóhoz.
class TuneLine {
  final int n;
  final String region;
  final String phase;
  final String change;
  final String mlText;
  final double mlScore;
  final String? tessText;
  final double? tessScore;
  final String? tessError;
  final int ms;
  final bool newBest;
  const TuneLine(this.n, this.region, this.phase, this.change, this.mlText, this.mlScore, this.tessText,
      this.tessScore, this.tessError, this.ms, this.newBest);

  Map<String, dynamic> toJson() => {
        'n': n,
        'region': region,
        'phase': phase,
        'change': change,
        'mlkit': {'digits': mlText, 'score': double.parse(mlScore.toStringAsFixed(3))},
        if (tessScore != null)
          'tesseract': {
            'digits': tessText,
            'score': double.parse(tessScore!.toStringAsFixed(3)),
            if (tessError != null) 'error': tessError,
          },
        'ms': ms,
        'newBest': newBest,
      };
}

class _Num {
  final double min, max, coarse, fine, init;

  /// Ennél az értéknél a lépés kikapcsolt (nem csinál semmit); null = nincs ilyen érték.
  final double? offValue;

  /// Igaz: a kiinduló érték eleve "semmit nem csináló" (kontraszt 1.0 stb.).
  final bool identity;
  const _Num(this.min, this.max, this.coarse, this.fine, this.init, {this.offValue, this.identity = false});
}

const _nums = <String, _Num>{
  'scale': _Num(32, 160, 16, 4, 80),
  'pad': _Num(0, 48, 8, 2, 24, offValue: 0),
  'blur': _Num(0, 3, 1, 1, 1, offValue: 0),
  'stretch': _Num(0, 10, 2, 1, 2, offValue: 0),
  'contrast': _Num(0.5, 3.0, 0.25, 0.05, 1.0, identity: true),
  'brightness': _Num(-60, 60, 20, 5, 0, identity: true),
  'gamma': _Num(0.5, 2.0, 0.25, 0.05, 1.0, identity: true),
  'threshold': _Num(20, 235, 30, 5, 128),
};

const _numOrder = ['scale', 'pad', 'blur', 'stretch', 'contrast', 'brightness', 'gamma', 'threshold'];
const _psms = [7, 8, 13, 6];
const _whitelists = ['0123456789.,', '0123456789', ''];

/// Egy tartomány (teljes / egész / tizedes) beállításai a kereséshez.
class _Cfg {
  final Map<String, double> v;
  final Set<String> off;
  String channel;
  bool invert;
  int binMode; // 0 ki, 1 Otsu, 2 fix küszöb
  String tessLang;
  int psm;
  int wl; // fehérlista indexe

  /// Azok a szűrők, amelyeknek már megvan a középértéke: ezeket nem állítjuk újra.
  final Set<String> frozen;

  /// A legutóbbi kiértékelés pontszámai ehhez a beállításhoz.
  double score = -1, ml = 0, tess = 0;

  _Cfg(this.v, this.off, this.channel, this.invert, this.binMode, this.tessLang, this.psm, this.wl,
      [Set<String>? frozen])
      : frozen = frozen ?? <String>{};

  /// Kiindulás: csak a szürkeárnyalat-lépés, minden szűrő kikapcsolva.
  factory _Cfg.base(String lang, int psm) => _Cfg(
        {for (final e in _nums.entries) e.key: e.value.init},
        {..._nums.keys},
        'lum',
        false,
        0,
        lang,
        psm,
        0,
      );

  factory _Cfg.initial(String lang, int psm) => _Cfg(
        {for (final e in _nums.entries) e.key: e.value.init},
        <String>{},
        'lum',
        false,
        0,
        lang,
        psm,
        0,
      );

  _Cfg copy() {
    final c = _Cfg({...v}, {...off}, channel, invert, binMode, tessLang, psm, wl, {...frozen});
    c.score = score;
    c.ml = ml;
    c.tess = tess;
    return c;
  }

  List<OcrStep> steps() {
    bool on(String id) => !off.contains(id);
    return [
      OcrStep('gray', s: channel),
      if (on('blur') && v['blur']! >= 1) OcrStep('blur', a: v['blur']!),
      if (on('stretch') && v['stretch']! > 0) OcrStep('stretch', a: v['stretch']!),
      if (on('contrast')) OcrStep('contrast', a: v['contrast']!),
      if (on('brightness')) OcrStep('brightness', a: v['brightness']!),
      if (on('gamma')) OcrStep('gamma', a: v['gamma']!),
      if (invert) const OcrStep('invert'),
      if (binMode == 1) const OcrStep('otsu'),
      if (binMode == 2 && on('threshold')) OcrStep('threshold', a: v['threshold']!),
      if (on('scale')) OcrStep('scale', a: v['scale']!),
      if (on('pad') && v['pad']! > 0) OcrStep('pad', a: v['pad']!, s: 'auto'),
    ];
  }

  int get stepCount => steps().length;

  String get whitelist => _whitelists[wl];
}

/// Az automatikus hangolás menete. Élő naplót vezet, bármikor leállítható, és a leállításig
/// talált legjobb beállítást adja vissza ([best]).
///
/// Módszer: minden beállítást mindkét offline motorral (ML Kit, Tesseract) kiértékel, a
/// pontosság a kettő jobbika. Kezdéskor a lehető legtöbb lépés bent van. Paraméterenként
/// vonalkeresés: ha az érték növelésével romlik az eredmény, a legjobb tartomány közepét
/// keresi meg, és a paramétert befagyasztja. Ha még nem 100%, a lépésköz csökkentésével
/// finomít. 100%-nál a paraméterek 100%-os tartományának közepére áll be. Az
/// [optimize] lépésenként elhagyja azokat a lépéseket, amelyek nélkül nem romlik az eredmény.
class AutoTuneSession extends ChangeNotifier {
  final Uint8List sample;
  final Meter meter;
  final double target;
  final OcrTuning start;

  AutoTuneSession({required this.sample, required this.meter, required this.target, required this.start}) {
    best = start;
    _want = targetDigits(meter, target);
  }

  late final ({String all, String ip, String dp}) _want;

  final List<TuneLine> lines = [];
  final List<String> notes = [];
  final Map<String, Map<String, Map<String, dynamic>>> impacts = {};
  late OcrTuning best;
  String phase = 'Indul…';
  String region = '';
  int trials = 0;
  double bestScore = 0;
  String bestEngine = '';
  bool running = false;
  bool finished = false;
  bool _stop = false;
  Future<void>? _task;
  Future<void> get done => _task ?? Future.value();

  final Map<String, _Cfg> _regionBest = {};
  final _temps = <String>[];
  bool _hasTess = false;
  String _baseLang = 'eng';
  List<String> _langs = [];
  Map<String, bool> _langAvail = {};
  double _split = 0.7;
  Map<String, dynamic> _splitLog = {};
  bool _canSplit = false;
  int _lastImproveTrial = 0;

  /// A legutóbb kipróbált feldolgozott kép (a felugró ablak tetején látszik).
  Uint8List? lastPng;

  /// A főbb lépések szöveges naplója (szétvágás helye, számjegyszám, befagyasztott szűrők...).
  final List<String> milestones = [];
  int _imgW = 0;
  String lastLabel = '';

  /// Célszám a bővített kereséshez: ennyi különböző 100%-os beállításig keres tovább.
  static const wantPerfect = 10;
  final Map<String, Map<String, _Cfg>> _perfect = {};
  final Set<String> _seen = {};
  final Random _rnd = Random();
  Map<String, dynamic> tessAssets = {};

  /// Hány különböző 100%-os beállítás van a tartományonként.
  Map<String, int> get perfectCounts => {for (final e in _perfect.entries) e.key: e.value.length};
  /// A felugró ablak számlálója: a 100%-os beállítások száma (felosztott keresésnél a gyengébbik rész).
  int get perfectMin {
    if (_regionBest.containsKey('int') || _regionBest.containsKey('dec')) {
      return min(_perfect['int']?.length ?? 0, _perfect['dec']?.length ?? 0);
    }
    return _perfect['all']?.length ?? 0;
  }

  String _key(_Cfg c) =>
      '${c.steps().map((e) => '${e.type}:${e.a}:${e.s}').join('|')}#${c.tessLang}#${c.psm}#${c.wl}';

  void stop() => _stop = true;

  void _ms(String text) {
    milestones.add(text);
    notifyListeners();
  }


  Future<void> startRun() => _task = _run();
  Future<void> startOptimize() => _task = _optimize();

  // --------------------------------------------------------------- segédek

  static int _lev(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0);
      cur[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        cur[j] = min(min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
      }
      prev = cur;
    }
    return prev[b.length];
  }

  /// 1 = pontosan a várt számjegysor, 0 = semmi sem egyezik.
  static double score(String got, String want) {
    if (want.isEmpty) return 0;
    return 1 - _lev(got, want) / max(got.length, want.length);
  }

  static ({String all, String ip, String dp}) targetDigits(Meter m, double v) {
    final s = v.toStringAsFixed(m.decDigits);
    final parts = s.split('.');
    final ip = parts[0].padLeft(m.intDigits, '0');
    final dp = parts.length > 1 ? parts[1] : '';
    return (all: ip + dp, ip: ip, dp: dp);
  }

  static double _snap(double x, double step) => (x / step).round() * step;

  static String _fmt(double x) => x == x.roundToDouble() ? x.toStringAsFixed(0) : x.toStringAsFixed(2);

  static String _regName(String r) => switch (r) {
        'int' => 'egész rész',
        'dec' => 'tizedes rész',
        _ => 'teljes sor',
      };

  String _want_(String r) => switch (r) {
        'int' => _want.ip,
        'dec' => _want.dp,
        _ => _want.all,
      };

  // ----------------------------------------------------------- kiértékelés

  Future<({double s, double ml, double tess})> _eval(String reg, _Cfg cfg, String change) async {
    trials++;
    region = reg;
    final sw = Stopwatch()..start();
    final want = _want_(reg);
    final (x0, x1) = switch (reg) {
      'int' => (0.0, _split),
      'dec' => (_split, 1.0),
      _ => (0.0, 1.0),
    };
    final steps = cfg.steps();
    final png = await compute(runPipelineSync, PipeArgs(sample, steps, x0: x0, x1: x1));
    if (png.isNotEmpty) {
      lastPng = png;
      lastLabel = '${_regName(reg)} · $change';
    }
    var mlDigits = '';
    String? tessDigits;
    String? tessErr;
    if (png.isNotEmpty) {
      final tmp = await getTemporaryDirectory();
      final file = File(p.join(tmp.path, 'tune_${DateTime.now().microsecondsSinceEpoch}.png'));
      await file.writeAsBytes(png);
      _temps.add(file.path);
      final t = start.copyWith(
          engine: _hasTess ? 'both' : 'mlkit', tessLang: cfg.tessLang, psm: cfg.psm, whitelist: cfg.whitelist);
      final runs = await LocalOcr.ocrPath(file.path, t);
      for (final r in runs) {
        if (r.engine == 'mlkit') mlDigits = LocalOcr.digitsOnly(r.text);
        if (r.engine == 'tesseract') {
          tessDigits = LocalOcr.digitsOnly(r.text);
          tessErr = r.error;
        }
      }
      try {
        File(file.path).deleteSync();
        _temps.remove(file.path);
      } catch (_) {}
    }
    final ml = score(mlDigits, want);
    final ts = tessDigits == null ? null : score(tessDigits, want);
    final s = max(ml, ts ?? 0);
    cfg
      ..score = s
      ..ml = ml
      ..tess = ts ?? 0;

    final k = _key(cfg);
    _seen.add(k);
    if (s >= 1 - _eps) _perfect.putIfAbsent(reg, () => {}).putIfAbsent(k, () => cfg.copy());

    // legjobb-e eddig ebben a tartományban? (döntetlennél a kevesebb lépés)
    final rb = _regionBest[reg];
    var isBest = false;
    if (rb == null || s > rb.score + _eps || ((s - rb.score).abs() <= _eps && cfg.stepCount < rb.stepCount)) {
      _regionBest[reg] = cfg.copy();
      isBest = true;
      _lastImproveTrial = trials;
      _refreshBest();
    }
    lines.add(TuneLine(trials, reg, phase, change, mlDigits, ml, tessDigits, ts, tessErr, sw.elapsedMilliseconds, isBest));
    notifyListeners();
    return (s: s, ml: ml, tess: ts ?? 0);
  }

  OcrTuning _build(_Cfg? all, _Cfg? ip, _Cfg? dp) {
    if (ip != null && dp != null) {
      final total = max(1, _want.all.length);
      final ml = (ip.ml * _want.ip.length + dp.ml * _want.dp.length) / total;
      final ts = (ip.tess * _want.ip.length + dp.tess * _want.dp.length) / total;
      return start.copyWith(
        engine: _hasTess && ts > ml + _eps ? 'tesseract' : 'mlkit',
        steps: ip.steps(),
        decSteps: dp.steps(),
        splitMode: start.splitMode == 'manual' ? 'manual' : 'auto',
        splitFrac: _split,
        tessLang: ts > ml + _eps ? ip.tessLang : start.tessLang,
        psm: ip.psm,
        whitelist: ip.whitelist,
        useOriginal: false,
      );
    }
    final c = all!;
    return start.copyWith(
      engine: _hasTess && c.tess > c.ml + _eps ? 'tesseract' : 'mlkit',
      steps: c.steps(),
      decSteps: const [],
      splitMode: 'off',
      tessLang: c.tessLang,
      psm: c.psm,
      whitelist: c.whitelist,
      useOriginal: false,
    );
  }

  ({double score, double ml, double tess})? _splitScore() {
    final ip = _regionBest['int'], dp = _regionBest['dec'];
    if (ip == null || dp == null) return null;
    final total = max(1, _want.all.length);
    double w(double a, double b) => (a * _want.ip.length + b * _want.dp.length) / total;
    final ml = w(ip.ml, dp.ml), ts = w(ip.tess, dp.tess);
    return (score: max(ml, ts), ml: ml, tess: ts);
  }

  void _refreshBest() {
    final all = _regionBest['all'];
    final sp = _splitScore();
    final allScore = all?.score ?? -1;
    if (sp != null && sp.score >= allScore) {
      best = _build(null, _regionBest['int'], _regionBest['dec']);
      bestScore = sp.score;
      bestEngine = _hasTess && sp.tess > sp.ml + _eps ? 'Tesseract' : 'ML Kit';
    } else if (all != null) {
      best = _build(all, null, null);
      bestScore = all.score;
      bestEngine = _hasTess && all.tess > all.ml + _eps ? 'Tesseract' : 'ML Kit';
    }
  }

  // --------------------------------------------------------------- keresés

  bool get _cancelled => _stop;

  /// Kategorikus paraméter: minden értéket kipróbál, a legjobbat (döntetlennél a jelenlegit) tartja meg.
  Future<void> _cat<T>(String reg, _Cfg cfg, String id, List<T> values, T Function() get, void Function(T) set,
      String Function(T) label) async {
    final base = cfg.score;
    final orig = get();
    var bestV = orig;
    var bestS = base;
    final seen = <String, double>{label(orig): base};
    for (final v in values) {
      if (_cancelled) break;
      if (v == orig) continue;
      set(v);
      final e = await _eval(reg, cfg, '$id = ${label(v)}');
      seen[label(v)] = e.s;
      if (e.s > bestS + _eps) {
        bestS = e.s;
        bestV = v;
      }
    }
    set(bestV);
    cfg.score = bestS;
    _noteImpact(reg, id, seen.values, base, bestS, false);
    notifyListeners();
  }

  void _noteImpact(String reg, String id, Iterable<double> scores, double base, double chosen, bool removed) {
    final all = scores.toList();
    final spread = all.isEmpty ? 0.0 : all.reduce(max) - all.reduce(min);
    impacts.putIfAbsent(reg, () => {})[id] = {
      'gain': double.parse((chosen - base).toStringAsFixed(3)),
      'spread': double.parse(spread.toStringAsFixed(3)),
      'removed': removed,
    };
  }

  // ------------------------------------------------- szűrőnkénti keresés

  static const _filters = ['scale', 'stretch', 'contrast', 'gamma', 'brightness', 'blur', 'pad', 'invert', 'bin'];

  static String _fname(String id) => switch (id) {
        'bin' => 'binarizálás',
        'invert' => 'inverz',
        _ => id,
      };

  static String _vlabel(String id, double v) => switch (id) {
        'bin' => v < 0 ? 'Otsu' : 'fix küszöb ${_fmt(v)}',
        'invert' => 'be',
        _ => _fmt(v),
      };

  /// Egy szűrő kipróbálandó értékei (durva rács). A 'bin': -1 = Otsu, utána küszöbértékek.
  static List<double> _vals(String id) {
    if (id == 'invert') return [1];
    if (id == 'bin') {
      final t = _nums['threshold']!;
      return [-1, for (var x = t.min; x <= t.max + _eps; x += t.coarse) x];
    }
    final d = _nums[id]!;
    return [for (var x = d.min; x <= d.max + _eps; x += d.coarse) _snap(x, d.fine)];
  }

  static List<double> _sample(List<double> all, int n) {
    if (all.length <= n) return all;
    return [for (var i = 0; i < n; i++) all[(i * (all.length - 1) / (n - 1)).round()]];
  }

  static void _put(_Cfg c, String id, double v) {
    switch (id) {
      case 'invert':
        c.invert = true;
      case 'bin':
        if (v < 0) {
          c.binMode = 1;
        } else {
          c.binMode = 2;
          c.v['threshold'] = v;
          c.off.remove('threshold');
        }
      default:
        c.off.remove(id);
        c.v[id] = v;
    }
  }

  static void _drop(_Cfg c, String id) {
    switch (id) {
      case 'invert':
        c.invert = false;
      case 'bin':
        c.binMode = 0;
      default:
        c.off.add(id);
    }
  }

  /// A 100%-os (vagy legjobb) tartomány széle egy irányban: durva lépésekkel, majd felezéssel.
  Future<double> _edge(String reg, _Cfg cfg, String id, int dir, double target) async {
    final d = _nums[id]!;
    final cur = cfg.v[id]!;
    var lastOk = cur;
    double? firstBad;
    var x = cur;
    for (var i = 0; i < 8; i++) {
      if (_cancelled) return lastOk;
      x = x + dir * d.coarse;
      if (x < d.min - _eps || x > d.max + _eps) break;
      final old = cfg.v[id]!;
      cfg.v[id] = x;
      final e = await _eval(reg, cfg, '${_fname(id)} = ${_fmt(x)} (tartomány)');
      cfg.v[id] = old;
      if (e.s >= target - _eps) {
        lastOk = x;
      } else {
        firstBad = x;
        break;
      }
    }
    if (firstBad != null) {
      var a = lastOk, b = firstBad;
      for (var i = 0; i < 3; i++) {
        if (_cancelled) break;
        final mid = _snap((a + b) / 2, d.fine);
        if (mid == a || mid == b) break;
        final old = cfg.v[id]!;
        cfg.v[id] = mid;
        final e = await _eval(reg, cfg, '${_fname(id)} = ${_fmt(mid)} (tartomány)');
        cfg.v[id] = old;
        if (e.s >= target - _eps) {
          a = mid;
        } else {
          b = mid;
        }
      }
      lastOk = a;
    }
    return lastOk;
  }

  /// Egy szám típusú szűrő középértékének megkeresése: a legjobb pontszámú tartomány közepére áll.
  Future<void> _plateau(String reg, _Cfg cfg, String id, double target) async {
    if (_cancelled) return;
    final d = _nums[id]!;
    final cur = cfg.v[id]!;
    final lo = await _edge(reg, cfg, id, -1, target);
    final hi = await _edge(reg, cfg, id, 1, target);
    final mid = _snap((lo + hi) / 2, d.fine).clamp(d.min, d.max).toDouble();
    if ((mid - cur).abs() > _eps && !_cancelled) {
      cfg.v[id] = mid;
      final e = await _eval(reg, cfg, '${_fname(id)} = ${_fmt(mid)} (közép: ${_fmt(lo)}–${_fmt(hi)})');
      if (e.s >= target - _eps) {
        cfg.score = e.s;
      } else {
        cfg.v[id] = cur;
        cfg.score = target;
      }
    } else {
      cfg.score = target;
    }
    final m = impacts.putIfAbsent(reg, () => {}).putIfAbsent(id, () => {});
    m['plateau'] = [double.parse(lo.toStringAsFixed(2)), double.parse(hi.toStringAsFixed(2))];
    m['center'] = double.parse(cfg.v[id]!.toStringAsFixed(2));
  }

  /// A kiválasztott érték(ek) beállítása után a középérték keresése és a szűrő befagyasztása.
  Future<void> _settle(String reg, _Cfg cfg, String id, double v, double target) async {
    if (id == 'bin' && v >= 0) {
      await _plateau(reg, cfg, 'threshold', target);
    } else if (id != 'invert' && id != 'bin') {
      await _plateau(reg, cfg, id, target);
    }
    cfg.frozen.add(id);
    _ms('Szűrő befagyasztva (${_regName(reg)}): ${_fname(id)}'
        '${id == 'invert' ? '' : ' = ${_vlabel(id, id == 'bin' ? v : cfg.v[id] ?? v)}'}, pontszám: ${(cfg.score * 100).round()}%');
  }

  /// 1 szűrő egyedül: végigpróbálja az értékeit a jelenlegi (befagyasztott) beállítás tetején.
  /// Ha javít, megkeresi a középértéket és befagyasztja.
  Future<bool> _single(String reg, _Cfg cfg, String id) async {
    final base = cfg.score;
    final vals = _vals(id);
    final scores = <double>[];
    for (final v in vals) {
      if (_cancelled) break;
      _put(cfg, id, v);
      final e = await _eval(reg, cfg, '${_fname(id)} = ${_vlabel(id, v)} (egyedül)');
      scores.add(e.s);
    }
    _drop(cfg, id);
    cfg.score = base;
    if (scores.length < vals.length || scores.isEmpty) return false;
    final best = scores.reduce(max);
    final spread = best - scores.reduce(min);
    impacts.putIfAbsent(reg, () => {})[id] = {
      'gain': double.parse((best - base).toStringAsFixed(3)),
      'spread': double.parse(spread.toStringAsFixed(3)),
      'frozen': false,
    };
    if (best <= base + _eps) return false;

    // a legjobb értékek leghosszabb összefüggő sora, ennek a közepe
    var idx = [for (var i = 0; i < scores.length; i++) if (scores[i] >= best - _eps) i];
    if (id == 'bin' && idx.any((i) => vals[i] >= 0)) idx = idx.where((i) => vals[i] >= 0).toList();
    var runStart = 0, runLen = 0, curStart = 0, curLen = 0;
    for (var k = 0; k < idx.length; k++) {
      if (k > 0 && idx[k] == idx[k - 1] + 1) {
        curLen++;
      } else {
        curStart = k;
        curLen = 1;
      }
      if (curLen > runLen) {
        runLen = curLen;
        runStart = curStart;
      }
    }
    final pick = vals[idx[runStart + (runLen - 1) ~/ 2]];
    _put(cfg, id, pick);
    final e = await _eval(reg, cfg, '${_fname(id)} = ${_vlabel(id, pick)} (a legjobb tartomány közepe)');
    cfg.score = e.s;
    await _settle(reg, cfg, id, pick, best);
    impacts[reg]![id]!['frozen'] = true;
    return true;
  }

  /// 2-3 szűrő együtt: rácson próbálja az értékeiket. Ha a kombináció javít, megkeresi az egyes
  /// szűrők középértékét; amelyik nélkül nem romlik az eredmény, azt kiveszi.
  Future<bool> _combo(String reg, _Cfg cfg, List<String> ids) async {
    final base = cfg.score;
    final k = ids.length == 2 ? 5 : 4;
    final lists = [for (final id in ids) _sample(_vals(id), k)];
    var best = -1.0;
    List<double>? bestVals;
    final pos = List<int>.filled(ids.length, 0);
    var done = false;
    while (!done) {
      if (_cancelled) break;
      final vs = [for (var i = 0; i < ids.length; i++) lists[i][pos[i]]];
      for (var i = 0; i < ids.length; i++) {
        _put(cfg, ids[i], vs[i]);
      }
      final e = await _eval(reg, cfg,
          '${[for (var i = 0; i < ids.length; i++) '${_fname(ids[i])} = ${_vlabel(ids[i], vs[i])}'].join(' + ')} (együtt)');
      if (e.s > best + _eps) {
        best = e.s;
        bestVals = vs;
      }
      var i = ids.length - 1;
      while (i >= 0) {
        pos[i]++;
        if (pos[i] < lists[i].length) break;
        pos[i] = 0;
        i--;
      }
      if (i < 0) done = true;
    }
    for (final id in ids) {
      _drop(cfg, id);
    }
    cfg.score = base;
    if (_cancelled || bestVals == null || best <= base + _eps) return false;

    final used = <String, double>{for (var i = 0; i < ids.length; i++) ids[i]: bestVals[i]};
    for (final e in used.entries) {
      _put(cfg, e.key, e.value);
    }
    var cur = (await _eval(reg, cfg, 'a legjobb kombináció')).s;
    // amelyik nélkül nem romlik, az felesleges
    for (final id in ids) {
      if (_cancelled) break;
      _drop(cfg, id);
      final e = await _eval(reg, cfg, '${_fname(id)} nélkül');
      if (e.s >= cur - _eps) {
        used.remove(id);
        cur = max(cur, e.s);
      } else {
        _put(cfg, id, used[id]!);
      }
    }
    cfg.score = cur;
    if (used.isEmpty) return false;
    for (final e in used.entries) {
      await _settle(reg, cfg, e.key, e.value, cur);
      impacts.putIfAbsent(reg, () => {}).putIfAbsent(e.key, () => {})['frozen'] = true;
    }
    return true;
  }

  /// Bővített keresés: véletlenszerű, 1-3 (néha több) paraméteres változtatások a legjobb és a
  /// már 100%-os beállításokból, amíg [wantPerfect] különböző 100%-os találat nincs, vagy le
  /// nem állítják. [limit]: legfeljebb ennyi próba (null = korlátlan).
  Future<void> _explore(String reg, {int? limit}) async {
    var n = 0;
    var misses = 0;
    while (!_cancelled && (_perfect[reg]?.length ?? 0) < wantPerfect && (limit == null || n < limit)) {
      final pool = _perfect[reg]?.values.toList() ?? const <_Cfg>[];
      final rb = _regionBest[reg];
      if (rb == null) return;
      final _Cfg cfg;
      if (pool.isNotEmpty && _rnd.nextDouble() < 0.7) {
        cfg = pool[_rnd.nextInt(pool.length)].copy();
      } else {
        cfg = rb.copy();
      }
      final loose = pool.isEmpty;
      final k = _rnd.nextDouble() < 0.12 ? 4 + _rnd.nextInt(3) : 1 + _rnd.nextInt(3);
      final what = <String>[];
      for (var i = 0; i < k; i++) {
        what.add(_mutate(cfg, loose));
      }
      final key = _key(cfg);
      if (_seen.contains(key)) {
        if (++misses > 60) {
          // beragadtunk: nagyobb ugrás
          for (var i = 0; i < 5; i++) {
            what.add(_mutate(cfg, loose));
          }
          misses = 0;
        }
        continue;
      }
      misses = 0;
      n++;
      final got = _perfect[reg]?.length ?? 0;
      phase = 'Bővített keresés: $got/$wantPerfect db 100%-os beállítás (${_regName(reg)})';
      await _eval(reg, cfg, what.join(', '));
    }
  }

  /// Egy véletlen paraméter módosítása; a változtatás szövegét adja vissza.
  String _mutate(_Cfg c, bool loose) {
    final r = _rnd.nextInt(10);
    bool fr(String id) => !loose && (id == 'threshold' ? c.frozen.contains('bin') : c.frozen.contains(id));
    if (r == 0 && loose) {
      c.channel = const ['lum', 'red', 'green', 'blue'][_rnd.nextInt(4)];
      return 'csatorna = ${OcrStep.channelLabels[c.channel] ?? c.channel}';
    }
    if (r == 1 && !fr('invert')) {
      c.invert = !c.invert;
      return 'inverz = ${c.invert ? 'be' : 'ki'}';
    }
    if (r == 2 && !fr('bin')) {
      c.binMode = _rnd.nextInt(3);
      return 'binarizálás = ${const ['ki', 'Otsu', 'fix küszöb'][c.binMode]}';
    }
    if (_hasTess && r == 3) {
      c.psm = _psms[_rnd.nextInt(_psms.length)];
      return 'PSM = ${c.psm}';
    }
    if (_hasTess && r == 4) {
      c.wl = _rnd.nextInt(_whitelists.length);
      return 'fehérlista = ${c.wl}';
    }
    if (_hasTess && r == 5) {
      final ok = _langs.where((l) => _langAvail[l] == true).toList();
      if (ok.isNotEmpty) {
        c.tessLang = ok[_rnd.nextInt(ok.length)];
        return 'nyelv = ${c.tessLang}';
      }
    }
    final id = _numOrder[_rnd.nextInt(_numOrder.length)];
    final d = _nums[id]!;
    final canOff = d.offValue != null || d.identity;
    if (fr(id)) {
      if (c.off.contains(id)) return '$id (marad)';
      // befagyasztott szűrő: csak egészen kis lépés a középérték körül
      final j = (_rnd.nextBool() ? 1 : -1) * (1 + _rnd.nextInt(2)) * d.fine;
      c.v[id] = _snap(c.v[id]! + j, d.fine).clamp(d.min, d.max).toDouble();
      return '$id = ${_fmt(c.v[id]!)} (finom)';
    }
    if (c.off.contains(id)) {
      c.off.remove(id);
      final x = d.min + _rnd.nextDouble() * (d.max - d.min);
      c.v[id] = _snap(x, d.fine).clamp(d.min, d.max).toDouble();
      return '$id be: ${_fmt(c.v[id]!)}';
    }
    if (canOff && _rnd.nextDouble() < 0.15) {
      c.off.add(id);
      return '$id ki';
    }
    final steps = (1 + _rnd.nextInt(3)) * (_rnd.nextBool() ? 1 : -1);
    final x = (c.v[id]! + steps * d.coarse * (_rnd.nextBool() ? 1 : 0.5)).clamp(d.min, d.max).toDouble();
    c.v[id] = _snap(x, d.fine).clamp(d.min, d.max).toDouble();
    return '$id = ${_fmt(c.v[id]!)}';
  }

  Future<void> _searchRegion(String reg, {bool lastRegion = true}) async {
    final cfg = _Cfg.base(_baseLang, start.psm);
    _ms('5. ${_regName(reg)} keresése indul'
        '${reg == 'all' ? '' : ' (a szétvágás ${_px(_split)}-nél, elvárt: ${reg == 'int' ? _want.ip : _want.dp})'}');
    phase = 'Kiinduló beállítás: csak a szürkeárnyalat';
    await _eval(reg, cfg, 'kiinduló: csak szürkeárnyalat');
    if (_cancelled) return;

    phase = 'Csatorna és motorbeállítások';
    await _cat<String>(reg, cfg, 'csatorna', const ['lum', 'red', 'green', 'blue'], () => cfg.channel,
        (v) => cfg.channel = v, (v) => OcrStep.channelLabels[v] ?? v);
    if (_cancelled) return;
    if (_hasTess) {
      final langs = _langs.where((l) => _langAvail[l] == true).toList();
      if (langs.length > 1) {
        await _cat<String>(reg, cfg, 'Tesseract nyelv', langs, () => cfg.tessLang, (v) => cfg.tessLang = v, (v) => v);
      }
      await _cat<int>(reg, cfg, 'Tesseract PSM', _psms, () => cfg.psm, (v) => cfg.psm = v, (v) => '$v');
      await _cat<int>(reg, cfg, 'fehérlista', const [0, 1, 2], () => cfg.wl, (v) => cfg.wl = v,
          (v) => _whitelists[v].isEmpty ? 'nincs' : _whitelists[v]);
    }
    bool perfect() => cfg.score >= 1 - _eps;

    // 1. körök: minden szűrő egyesével; ami javít, megkapja a középértékét, és bent marad
    Future<void> singles() async {
      for (var round = 1; round <= 3 && !_cancelled && !perfect(); round++) {
        phase = '1 szűrő egyesével ($round. kör), befagyasztva: ${cfg.frozen.length}';
        var any = false;
        for (final id in _filters) {
          if (_cancelled || perfect()) return;
          if (cfg.frozen.contains(id)) continue;
          if (await _single(reg, cfg, id)) any = true;
        }
        if (!any) break;
      }
    }

    List<String> pending() {
      final l = [for (final id in _filters) if (!cfg.frozen.contains(id)) id];
      l.sort((a, b) {
        final sa = (impacts[reg]?[a]?['spread'] as double?) ?? 0;
        final sb = (impacts[reg]?[b]?['spread'] as double?) ?? 0;
        return sb.compareTo(sa);
      });
      return l;
    }

    await singles();

    // 2. ha egyedül nem ment: kettesével, majd hármasával
    if (!perfect() && !_cancelled) {
      var pool = pending().take(6).toList();
      for (var i = 0; i < pool.length && !_cancelled && !perfect(); i++) {
        for (var j = i + 1; j < pool.length && !_cancelled && !perfect(); j++) {
          if (cfg.frozen.contains(pool[i]) || cfg.frozen.contains(pool[j])) continue;
          phase = '2 szűrő együtt: ${_fname(pool[i])} + ${_fname(pool[j])}';
          if (await _combo(reg, cfg, [pool[i], pool[j]])) await singles();
        }
      }
      pool = pending().take(5).toList();
      for (var i = 0; i < pool.length && !_cancelled && !perfect(); i++) {
        for (var j = i + 1; j < pool.length && !_cancelled && !perfect(); j++) {
          for (var k = j + 1; k < pool.length && !_cancelled && !perfect(); k++) {
            if ([pool[i], pool[j], pool[k]].any(cfg.frozen.contains)) continue;
            phase = '3 szűrő együtt: ${_fname(pool[i])} + ${_fname(pool[j])} + ${_fname(pool[k])}';
            if (await _combo(reg, cfg, [pool[i], pool[j], pool[k]])) await singles();
          }
        }
      }
    }
    if (_cancelled) return;

    // záró ellenőrzés a kész beállításon
    phase = 'Végső ellenőrzés';
    final fin = await _eval(reg, cfg, 'végső ellenőrzés (befagyasztott szűrők: ${cfg.frozen.join(', ')})');
    cfg.score = fin.s;
    _ms('6. ${_regName(reg)}: a szűrők kész, pontszám ${(fin.s * 100).round()}%, befagyasztott szűrők: '
        '${cfg.frozen.isEmpty ? 'nincs' : cfg.frozen.join(', ')}, 100%-os beállítás eddig: ${_perfect[reg]?.length ?? 0}');
    if (_cancelled) return;

    // 3. legvégül: véletlenszerű beállítások, amíg nincs legalább 10 különböző 100%-os
    final anyPerfect = (_perfect[reg]?.isNotEmpty ?? false);
    await _explore(reg, limit: lastRegion || anyPerfect ? null : 80);
  }

  Future<void> _init() async {
    _langs = [for (final l in TesseractService.langs) l.id];
    _langAvail = {for (final l in _langs) l: await TesseractService.hasLang(l)};
    tessAssets = await TesseractService.assetInfo();
    _hasTess = _langAvail.values.any((v) => v);
    _baseLang = _langAvail[start.tessLang] == true ? start.tessLang : _langs.firstWhere((l) => _langAvail[l] == true, orElse: () => start.tessLang);
    if (!_hasTess) {
      notes.add('Nincs Tesseract nyelvi adat az appban (assets/tessdata), ezért csak az ML Kit próbálható.');
    }
    _ms('0. Motorok: ML Kit${_hasTess ? ' + Tesseract (${_langs.where((l) => _langAvail[l] == true).join(', ')})' : ' (a Tesseract nyelvi adat nincs az appban: ${tessAssets['tessdata'] ?? '?'})'}');
    _canSplit = meter.decDigits > 0 && meter.intDigits > 0;
    if (_canSplit) {
      await _chooseSplit();
    } else {
      _ms('1. Nincs tizedes rész vagy egész rész az órán, szétvágás nincs.');
    }
  }

  String _px(double f) => _imgW > 0 ? '${(f * _imgW).round()} px' : '${(f * 100).toStringAsFixed(1)}%';

  /// Egy kép-sáv számjegyei egyszerű (lépés nélküli) feldolgozással: két csatornával próbálja,
  /// a célhoz jobban hasonlító olvasatot adja vissza.
  Future<String> _probePart(double x0, double x1, String want) async {
    var best = '';
    var bestScore = -1.0;
    for (final ch in const ['lum', 'green']) {
      if (_cancelled) break;
      final png = await compute(
          runPipelineSync, PipeArgs(sample, [OcrStep('gray', s: ch), const OcrStep('scale', a: 80)], x0: x0, x1: x1));
      if (png.isEmpty) continue;
      final tmp = await getTemporaryDirectory();
      final f = File(p.join(tmp.path, 'tune_probe_${DateTime.now().microsecondsSinceEpoch}.png'));
      await f.writeAsBytes(png);
      _temps.add(f.path);
      final runs = await LocalOcr.ocrPath(f.path, start.copyWith(engine: 'mlkit'));
      try {
        f.deleteSync();
        _temps.remove(f.path);
      } catch (_) {}
      for (final r in runs) {
        final d = LocalOcr.digitsOnly(r.text);
        final sc = score(d, want);
        if (sc > bestScore) {
          bestScore = sc;
          best = d;
        }
      }
    }
    return best;
  }

  /// A fekete / piros határ kiválasztása: több módszer jelöltjét kipróbálja, és a számjegyek
  /// száma alapján ellenőrzi (egész rész = várt számjegy, tizedes rész = tizedes helyek száma).
  Future<void> _chooseSplit() async {
    final sr = await compute(detectSplitSync, SplitArgs(sample, meter.intDigits, meter.decDigits));
    _imgW = sr.width;
    final cands = <double>[];
    void add(double f) {
      if (f > 0.05 && f < 0.95 && cands.every((x) => (x - f).abs() > 0.01)) cands.add(f);
    }

    if (start.splitMode == 'manual') add(start.splitFrac);
    add(sr.frac);
    for (final c in sr.cands) {
      add(c.frac);
    }
    for (final d in const [-0.02, 0.02, -0.04, 0.04, -0.06, 0.06]) {
      add(sr.frac + d);
    }
    _ms('1. Határkeresés módszerenként: '
        '${sr.cands.isEmpty ? 'nincs piros zóna, becslés' : sr.cands.map((c) => '${c.method} ${_px(c.frac)}').join('; ')}'
        ' → összevont jelölt: ${_px(sr.frac)} (kép szélessége: ${_imgW > 0 ? '$_imgW px' : '?'})');

    // szétvágás nélkül: hány számjegyet ad a teljes sor?
    final whole = await _probePart(0, 1, _want.all);
    _ms('2. Teljes sor szétvágás nélkül: "$whole" = ${whole.length} számjegy '
        '(várt: ${_want.all.length}, a bevezető 0 elveszhet)');

    double? chosen;
    var chosenQ = -1.0;
    var chosenValid = false;
    final tried = <Map<String, dynamic>>[];
    var n = 0;
    for (final f in cands) {
      if (_cancelled) break;
      n++;
      final ip = await _probePart(0, f, _want.ip);
      final dp = await _probePart(f, 1, _want.dp);
      final valid = ip.length >= max(1, meter.intDigits - 1) && ip.length <= meter.intDigits && dp.length == meter.decDigits;
      final q = score(ip.padLeft(meter.intDigits, '0'), _want.ip) + score(dp, _want.dp);
      tried.add({
        'frac': double.parse(f.toStringAsFixed(4)),
        'px': _imgW > 0 ? (f * _imgW).round() : null,
        'int': ip,
        'dec': dp,
        'valid': valid,
        'quality': double.parse(q.toStringAsFixed(3)),
      });
      _ms('3.$n Szétvágás ${_px(f)}-nél (${(f * 100).toStringAsFixed(1)}%): egész "${ip}" = ${ip.length} számjegy, '
          'tizedes "$dp" = ${dp.length} számjegy (várt: ${meter.intDigits},${meter.decDigits}) → ${valid ? 'JÓ' : 'rossz'}');
      if ((valid && !chosenValid) || (valid == chosenValid && q > chosenQ + _eps)) {
        chosen = f;
        chosenQ = q;
        chosenValid = valid;
      }
      if (valid && q >= 2 - _eps) break; // tökéletes egyezés, nem kell tovább
    }
    _split = chosen ?? (start.splitMode == 'manual' ? start.splitFrac : sr.frac);
    _splitLog = {
      'frac': sr.frac,
      'source': sr.source,
      'strength': sr.strength,
      'imageWidth': _imgW,
      'startMode': start.splitMode,
      'methods': [for (final c in sr.cands) c.toJson()],
      'wholeLine': {'digits': whole, 'count': whole.length},
      'tried': tried,
      'chosen': _split,
      'chosenValid': chosenValid,
    };
    _ms('4. Választott szétvágás: ${_px(_split)} (${(_split * 100).toStringAsFixed(1)}%)'
        '${chosenValid ? ', a számjegyszám egyezik' : ', FIGYELEM: egyik jelölt sem adott a várt számjegyszámot'}');
  }

  Future<void> _run() async {
    running = true;
    finished = false;
    _stop = false;
    notifyListeners();
    try {
      await _init();
      final regions = <String>[];
      if (start.splitOn && _canSplit) {
        regions.addAll(['int', 'dec']);
      } else {
        regions.add('all');
      }
      for (final r in regions) {
        if (_cancelled) break;
        await _searchRegion(r, lastRegion: !(regions.length == 1 && _canSplit));
      }
      // ha a teljes sor nem lett 100%-os, és van értelme, külön keressük az egész és a tizedes részt
      if (!_cancelled && regions.length == 1 && _canSplit && (_regionBest['all']?.score ?? 0) < 1 - _eps) {
        notes.add('A teljes sor nem lett 100%-os: külön keresés a fekete egész és a piros tizedes részre.');
        for (final r in ['int', 'dec']) {
          if (_cancelled) break;
          await _searchRegion(r);
        }
      }
      phase = _cancelled ? 'Leállítva' : 'Kész';
    } catch (e) {
      notes.add('Hiba a keresés közben: $e');
      phase = 'Hiba';
    } finally {
      _cleanup();
      running = false;
      finished = true;
      notifyListeners();
    }
  }

  /// Optimalizálás: lépésenként kivesz egy lépést, és ha nem romlik az eredmény, véglegesen
  /// elhagyja. A legkisebb hatású lépéssel kezdi.
  Future<void> _optimize() async {
    running = true;
    _stop = false;
    notifyListeners();
    try {
      if (_langs.isEmpty) await _init();
      phase = 'Optimalizálás: felesleges lépések elhagyása';
      for (final reg in _regionBest.keys.toList()) {
        final cfg = _regionBest[reg]!.copy();
        final order = <String>[
          for (final id in _numOrder)
            if (!cfg.off.contains(id) && !(id == 'threshold' && cfg.binMode != 2)) id,
        ]..sort((a, b) {
            final sa = (impacts[reg]?[a]?['spread'] as double?) ?? 0;
            final sb = (impacts[reg]?[b]?['spread'] as double?) ?? 0;
            return sa.compareTo(sb);
          });
        // a kötelező szürke lépésen kívül mindent megpróbálunk kivenni
        for (final id in order) {
          if (_cancelled) break;
          cfg.off.add(id);
          final e = await _eval(reg, cfg, '$id elhagyva');
          if (e.s >= _regionBest[reg]!.score - _eps) {
            _noteImpact(reg, id, [e.s], e.s, e.s, true);
          } else {
            cfg.off.remove(id);
            cfg.score = _regionBest[reg]!.score;
          }
        }
        if (cfg.binMode != 0 && !_cancelled) {
          final old = cfg.binMode;
          cfg.binMode = 0;
          final e = await _eval(reg, cfg, 'binarizálás elhagyva');
          if (e.s < _regionBest[reg]!.score - _eps) cfg.binMode = old;
        }
        if (cfg.invert && !_cancelled) {
          cfg.invert = false;
          final e = await _eval(reg, cfg, 'inverz elhagyva');
          if (e.s < _regionBest[reg]!.score - _eps) cfg.invert = true;
        }
        // finomítás: a megmaradt szűrők értékét csak egészen kis lépésekkel mozgatjuk
        for (final id in _numOrder) {
          if (_cancelled) break;
          if (cfg.off.contains(id) || (id == 'threshold' && cfg.binMode != 2)) continue;
          final d = _nums[id]!;
          for (final dir in [1, -1]) {
            for (var i = 0; i < 2 && !_cancelled; i++) {
              final old = cfg.v[id]!;
              final x = (old + dir * d.fine).clamp(d.min, d.max).toDouble();
              if ((x - old).abs() < _eps) break;
              cfg.v[id] = x;
              final e = await _eval(reg, cfg, '$id = ${_fmt(x)} (finom)');
              if (e.s > _regionBest[reg]!.score + _eps) {
                continue;
              }
              cfg.v[id] = old;
              break;
            }
          }
        }
      }
      _refreshBest();
      phase = _cancelled ? 'Optimalizálás leállítva' : 'Optimalizálás kész';
    } catch (e) {
      notes.add('Hiba az optimalizálás közben: $e');
    } finally {
      _cleanup();
      running = false;
      finished = true;
      notifyListeners();
    }
  }

  void _cleanup() {
    for (final t in _temps) {
      try {
        File(t).deleteSync();
      } catch (_) {}
    }
    _temps.clear();
  }

  /// A teljes napló (JSON-ba írható): minden próba, paraméterek hatása, legjobb beállítás.
  Map<String, dynamic> buildLog() => {
        'app': 'Óraleolvasó',
        'type': 'ocr-autotune-log',
        'created': DateTime.now().toIso8601String(),
        'meter': {
          'name': meter.name,
          'type': meter.type,
          'intDigits': meter.intDigits,
          'decDigits': meter.decDigits,
          'lcd': meter.isLcd,
        },
        'target': {'value': target, 'digits': _want.all, 'int': _want.ip, 'dec': _want.dp},
        'sampleBytes': sample.length,
        'startTuning': start.toJson(),
        'tessdata': _langAvail,
        'tessdataAssets': tessAssets,
        'perfectCounts': perfectCounts,
        'perfectConfigs': {
          for (final e in _perfect.entries)
            e.key: [
              for (final c in e.value.values)
                {
                  'steps': [for (final st in c.steps()) st.toJson()],
                  'tessLang': c.tessLang,
                  'psm': c.psm,
                  'whitelist': c.whitelist,
                  'mlkit': double.parse(c.ml.toStringAsFixed(3)),
                  'tesseract': double.parse(c.tess.toStringAsFixed(3)),
                },
            ],
        },
        'splitDetect': _splitLog,
        'trialCount': trials,
        'lastImprovementAtTrial': _lastImproveTrial,
        'paramImpact': impacts,
        'trials': [for (final l in lines) l.toJson()],
        'best': best.toJson(),
        'bestScore': bestScore,
        'bestEngine': bestEngine,
        'notes': notes,
        'milestones': milestones,
        'phase': phase,
      };
}
