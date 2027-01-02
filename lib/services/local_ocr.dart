import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models.dart';
import 'image_prep.dart';
import 'ocr_tuning.dart';
import 'pipeline.dart';
import 'digit_learning.dart';
import 'digit_matcher.dart';
import 'digit_net_reader.dart';
import 'digit_net_store.dart';
import 'digit_store.dart';
import 'segment_reader.dart';

class OcrLine {
  final String text;
  final double left;
  final double top;
  const OcrLine(this.text, this.left, this.top);
}

class OcrText {
  final String text;
  final List<OcrLine> lines;
  const OcrText(this.text, this.lines);
  static const empty = OcrText('', []);
}

/// Megszakítható olvasás: a felhasználó leállíthatja a feldolgozást.
class OcrCancel {
  bool cancelled = false;
  final Completer<void> _c = Completer<void>();
  Future<void> get future => _c.future;
  void cancel() {
    cancelled = true;
    if (!_c.isCompleted) _c.complete();
  }
}

class LocalOcrResult {
  final double? value;
  final String raw;

  /// A fekete / piros határ helye a szélesség arányában, ha szétválasztva olvasott.
  final double? split;

  /// Mi olvasott: 'mlkit', 'tanult' (csak a tanult sablonok), 'vegyes' (számjegyenként a kettő)
  /// vagy 'halo' (a neurális háló).
  final String source;

  /// A tanult motor nyers olvasata, a bizonytalan számjegyek helyén `?`-lel (hibakereséshez).
  final String? learned;

  /// A háló bizonyossága (a leggyengébb számjegy valószínűsége), ha a háló olvasott.
  final double? confidence;
  LocalOcrResult(this.value, this.raw, {this.split, this.source = 'mlkit', this.learned, this.confidence});
}

/// Egy motor egy felismerése (naplózáshoz és szavazáshoz).
class EngineRun {
  final String engine;
  final OcrText text;
  final String? error;
  final int ms;
  const EngineRun(this.engine, this.text, this.error, this.ms);
}

/// Gyors, offline felismerés a telefonon (ML Kit). A teljes képről a gyári szám
/// és az óra azonosítása, a kivágott számsorról a mérőállás olvasható ki.
class LocalOcr {
  static Future<OcrText> recognize(String path) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final t = await recognizer.processImage(InputImage.fromFilePath(path));
      final lines = <OcrLine>[];
      for (final b in t.blocks) {
        for (final l in b.lines) {
          lines.add(OcrLine(l.text, l.boundingBox.left, l.boundingBox.top));
        }
      }
      return OcrText(t.text, lines);
    } catch (_) {
      return OcrText.empty;
    } finally {
      await recognizer.close();
    }
  }

  /// A felismert szövegből a mérőállás. A számjegyek sorrendje balról jobbra,
  /// felülről lefelé számít.
  static LocalOcrResult digitsFrom(OcrText o, Meter? meter) {
    if (meter != null && meter.isLcd) return _lcdFrom(o, meter);
    final lines = [...o.lines]..sort((a, b) {
        if ((a.top - b.top).abs() < 20) return a.left.compareTo(b.left);
        return a.top.compareTo(b.top);
      });
    final cands = <String>[];
    for (final l in lines) {
      final digits = l.text.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.isNotEmpty) cands.add(digits);
    }
    if (cands.isEmpty) return LocalOcrResult(null, '');
    final all = cands.join();
    if (meter == null) return LocalOcrResult(null, cands.join(' | '));

    final total = meter.intDigits + meter.decDigits;
    String? pick;
    for (final c in cands) {
      if (c.length == total) {
        pick = c;
        break;
      }
    }
    // a számjegyek külön "sorokban" jöttek: összefűzve pont a várt hosszúságú
    if (pick == null && all.length == total) pick = all;
    if (pick == null) {
      for (final c in cands) {
        if (c.length == meter.intDigits) {
          pick = c;
          break;
        }
      }
    }
    if (pick == null) return LocalOcrResult(null, cands.join(' | '));

    final intPart = pick.substring(0, meter.intDigits);
    final decPart = pick.length > meter.intDigits ? pick.substring(meter.intDigits) : '';
    return LocalOcrResult(meter.fromDigits(intPart, decPart), pick);
  }

  /// LCD / hétszegmenses kijelző: a számban tizedespont van, mellette pedig
  /// gyakran regiszterkód (OBIS, pl. 1.8.0), mértékegység (kWh) és tarifa jelzés
  /// is látszik, ezeket nem szabad a mérőállásba keverni.
  static LocalOcrResult _lcdFrom(OcrText o, Meter meter) {
    final lines = [...o.lines]..sort((a, b) {
        if ((a.top - b.top).abs() < 20) return a.left.compareTo(b.left);
        return a.top.compareTo(b.top);
      });
    final cleaned = <String>[];
    for (final l in lines) {
      var t = l.text.toUpperCase();
      t = t.replaceAll(RegExp(r'\b\d{1,2}\.\d{1,2}\.\d{1,2}(\.\d{1,2})?\b'), ' '); // OBIS
      t = t.replaceAll(RegExp(r'K\s*W\s*H|M\s*[3³]|KVARH|KW\b'), ' '); // mértékegység
      t = t.replaceAll('O', '0').replaceAll(RegExp(r'[^0-9.,\s]'), ' ');
      if (t.trim().isNotEmpty) cleaned.add(t);
    }
    if (cleaned.isEmpty) return LocalOcrResult(null, '');
    final total = meter.intDigits + meter.decDigits;

    // 1) tizedesponttal olvasott szám, a várt tizedesszámmal
    String? best;
    for (final t in cleaned) {
      for (final m in RegExp(r'(\d+)\s?[.,]\s?(\d+)').allMatches(t)) {
        final i = m.group(1)!;
        final d = m.group(2)!;
        if (d.length == meter.decDigits && i.length <= meter.intDigits) {
          if (best == null || i.length > best.split('.')[0].length) best = '$i.$d';
        }
      }
    }
    if (best != null) {
      final parts = best.split('.');
      return LocalOcrResult(meter.fromDigits(parts[0], parts[1]), best);
    }

    // 2) a tizedespontot nem látta: pont annyi számjegy, amennyi a kijelzőn van
    for (final t in cleaned) {
      // a tizedesponttal vagy vesszővel tagolt szám itt nem jó: ott a pont helye már ismert
      for (final m in RegExp(r'\d[\d ]*').allMatches(t)) {
        final g = m.group(0)!.replaceAll(' ', '');
        if (g.length == total) {
          return LocalOcrResult(
              meter.fromDigits(g.substring(0, meter.intDigits), g.substring(meter.intDigits)), g);
        }
      }
    }
    return LocalOcrResult(null, cleaned.join(' | '));
  }

  /// Több képet ugyanazzal a felismerővel dolgoz fel (gyorsabb, mint képenként újat nyitni).
  static Future<List<OcrText>> recognizeMany(List<String> paths) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    final out = <OcrText>[];
    try {
      for (final path in paths) {
        try {
          final t = await recognizer.processImage(InputImage.fromFilePath(path));
          final lines = <OcrLine>[];
          for (final b in t.blocks) {
            for (final l in b.lines) {
              lines.add(OcrLine(l.text, l.boundingBox.left, l.boundingBox.top));
            }
          }
          out.add(OcrText(t.text, lines));
        } catch (_) {
          out.add(OcrText.empty);
        }
      }
    } finally {
      await recognizer.close();
    }
    return out;
  }

  /// Egy képfájl felismerése (ML Kit). A [t] beállítás motorra vonatkozó mezői nem számítanak:
  /// a Tesseract helyét a tanult sablonillesztés vette át (lásd [DigitMatcher]).
  static Future<List<EngineRun>> ocrPath(String path, OcrTuning t) async {
    final sw = Stopwatch()..start();
    final o = await recognize(path);
    return [EngineRun('mlkit', o, null, sw.elapsedMilliseconds)];
  }

  /// A szétvágás jó, ha az egész rész a várt számjegyszámú (a bevezető 0 elveszhet), a tizedes
  /// rész pedig pontosan annyi számjegyű, amennyi a tizedes helyek száma.
  static bool _splitOk(String di, String dd, Meter m) =>
      di.length >= max(1, m.intDigits - 1) && di.length <= m.intDigits && dd.length == m.decDigits;

  /// Az olvasat megfelel-e az elfogadható tartománynak: nem kisebb az utolsó elfogadott
  /// értéknél, és nem nagyobb a [maxValue]-nál (ésszerű növekedés).
  static bool inRange(double v, double? minValue, double? maxValue) =>
      (minValue == null || v >= minValue - 1e-9) && (maxValue == null || v <= maxValue + 1e-9);

  /// A tartományban (min..max) változó számjegyek: a legkisebb és a legnagyobb elfogadható
  /// érték számjegyei közül a közös elejű rész fix, csak a maradék (a „farok”) változhat.
  /// Visszaadja a fix előtagot és a változó számjegyek számát, vagy null-t, ha nincs tartomány.
  static ({String prefix, int k})? changing(Meter m, double? lo, double? hi) {
    if (lo == null || hi == null) return null;
    final a = DigitLearning.digitsOf(m, lo), b = DigitLearning.digitsOf(m, hi);
    if (a == null || b == null || a.length != b.length) return null;
    var p = 0;
    while (p < a.length && a[p] == b[p]) {
      p++;
    }
    if (p >= a.length) p = a.length - 1;
    return (prefix: a.substring(0, p), k: a.length - p);
  }

  /// Tartományra szűkített dekódolás: az olvasott számjegyek utolsó `k` jegyét a fix
  /// előtaggal egészíti ki (így a magas helyiértékek tévesztése és az elveszett vezető nulla
  /// nem számít). Csak elég hosszú olvasatot fogad el, és az eredménynek a tartományban kell lennie.
  static LocalOcrResult? decodeInRange(String digits, Meter m, double? lo, double? hi) {
    final c = changing(m, lo, hi);
    if (c == null) return null;
    final total = m.intDigits + m.decDigits;
    if (digits.length < min(total, c.k + 2) || digits.length < c.k) return null;
    final full = c.prefix + digits.substring(digits.length - c.k);
    if (full.length != total) return null;
    final v = DigitLearning.valueOfDigits(m, full);
    return inRange(v, lo, hi) ? LocalOcrResult(v, full) : null;
  }

  /// Az olvasat megmentése a tartomány segítségével: ha az ML Kit olvasata kívül esik, vagy nincs
  /// teljes értéke, a sorok számjegyeinek végéből próbálja a tartományba eső értéket kiolvasni.
  static LocalOcrResult _rescue(OcrText o, LocalOcrResult r, Meter m, double? lo, double? hi) {
    if (r.value != null && inRange(r.value!, lo, hi)) return r;
    if (changing(m, lo, hi) == null) return r;
    final cands = <String>[
      for (final l in o.lines)
        if (l.text.replaceAll(RegExp(r'[^0-9]'), '').isNotEmpty) l.text.replaceAll(RegExp(r'[^0-9]'), ''),
      digitsOnly(o),
    ];
    for (final c in cands) {
      final d = decodeInRange(c, m, lo, hi);
      if (d != null) return d;
    }
    return r;
  }

  /// Gyors út: ha a tartomány miatt csak az utolsó néhány számjegy változhat, csak azok celláit
  /// illeszti a tanult mintákkal (több szálon), az ML Kitet nem is indítja. Ha az érintett cellák
  /// mind biztosak és az érték a tartományban van, kész az olvasat; különben null.
  static Future<LocalOcrResult?> _fastLearned(String path, Meter meter, double? minValue, double? maxValue,
      List<Map<String, dynamic>>? trace) async {
    final total = meter.intDigits + meter.decDigits;
    // tartomány nélkül minden cellát illeszt (előtag nélkül)
    final c = changing(meter, minValue, maxValue) ?? (prefix: '', k: total);
    final samples = await DigitStore.samples(meter.id!);
    if (samples.length < DigitMatcher.minSamples) return null;
    final sw = Stopwatch()..start();
    final ex = await DigitStore.cells(await File(path).readAsBytes(), meter);
    if (ex == null || ex.prints.length != total) return null;
    final ms = await DigitStore.match(ex.prints.sublist(total - c.k), samples);
    final ok = ms.every((m) => m.ok);
    trace?.add({
      'part': 'gyors olvasás (utolsó ${c.k} számjegy)',
      'előtag': c.prefix,
      'cellák': [for (final m in ms) {'szám': m.digit, 'hasonlóság': double.parse(m.sim.toStringAsFixed(3)), 'biztos': m.ok}],
      'ms': sw.elapsedMilliseconds,
    });
    if (!ok) return null;
    final full = c.prefix + ms.map((m) => m.digit).join();
    final v = DigitLearning.valueOfDigits(meter, full);
    if (!inRange(v, minValue, maxValue)) return null;
    return LocalOcrResult(v, full, source: 'tanult-gyors', learned: full);
  }

  /// Az ML Kit gyors, háttérben futó kontrollolvasása a kivágott számsoron: az érték, vagy null,
  /// ha nem olvasható ki. Nem szükséges megvárni, csak jelzés a felhasználónak.
  static Future<double?> mlControl(String path, Meter meter) async {
    try {
      return digitsFrom(await recognize(path), meter).value;
    } catch (_) {
      return null;
    }
  }

  static LocalOcrResult _atLeast(LocalOcrResult r, double? minValue, [double? maxValue]) {
    if (r.value == null || inRange(r.value!, minValue, maxValue)) return r;
    return LocalOcrResult(null, r.raw, split: r.split);
  }

  static String digitsOnly(OcrText o) => o.text.replaceAll(RegExp(r'[^0-9]'), '');

  static OcrText _asText(String digits) =>
      digits.isEmpty ? OcrText.empty : OcrText(digits, [OcrLine(digits, 0, 0)]);

  static Future<String> _writeTemp(Uint8List bytes, List<String> temps, String ext) async {
    final tmp = await getTemporaryDirectory();
    final f = File(p.join(tmp.path, 'ocr_${DateTime.now().microsecondsSinceEpoch}_${temps.length}.$ext'));
    await f.writeAsBytes(bytes);
    temps.add(f.path);
    return f.path;
  }

  /// Egy képsáv feldolgozása a lépésekkel, majd felismerés. A lépések nélküli,
  /// teljes szélességű sáv az eredeti kép.
  static Future<List<EngineRun>> runPart(
      Uint8List bytes, List<OcrStep> steps, double x0, double x1, OcrTuning t, List<String> temps) async {
    final png = await compute(runPipelineSync, PipeArgs(bytes, steps, x0: x0, x1: x1));
    if (png.isEmpty) return const [];
    return ocrPath(await _writeTemp(png, temps, 'png'), t);
  }

  /// A kivágott számsor olvasása. [enhance] esetén a beállított lánccal (vagy a régi
  /// automatikus változatokkal) dolgozik, és az olvasatokat szavaztatja. Szétválasztáskor
  /// a fekete egész és a piros tizedes számjegyeket külön képfeldolgozással és külön
  /// felismeréssel olvassa, majd összefűzi.
  static Future<LocalOcrResult> read(String path, Meter? meter,
      {bool enhance = false,
      OcrTuning tuning = const OcrTuning(),
      List<Map<String, dynamic>>? trace,
      double? minValue,
      double? maxValue,
      bool learned = true,
      bool cropped = true,

      /// A betanított neurális háló használata (csak kivágott, gördülő számsoron).
      bool net = true}) async {
    final r = await _read0(path, meter,
        enhance: enhance,
        tuning: tuning,
        trace: trace,
        minValue: minValue,
        maxValue: maxValue,
        learned: learned,
        cropped: cropped,
        net: net);
    return _guard(r, meter, minValue, maxValue, trace);
  }

  /// Végső védelem: egyik olvasási út (szavazás, tanult/ML Kit keverés, szegmens-olvasó) sem
  /// adhat vissza a tartományon kívüli értéket. Ha a számjegyek vége a tartományból pótolható,
  /// azt adja, különben nincs olvasat.
  static LocalOcrResult _guard(
      LocalOcrResult r, Meter? meter, double? lo, double? hi, List<Map<String, dynamic>>? trace) {
    if (meter == null || r.value == null || inRange(r.value!, lo, hi)) return r;
    final fixed = decodeInRange(r.raw.replaceAll(RegExp(r'[^0-9]'), ''), meter, lo, hi);
    trace?.add({
      'part': 'ésszerűségi ellenőrzés',
      'megjegyzés': 'a végső olvasat tartományon kívüli volt',
      'olvasat': r.value,
      'javított': fixed?.value,
    });
    return fixed ?? LocalOcrResult(null, r.raw, split: r.split);
  }

  static Future<LocalOcrResult> _read0(String path, Meter? meter,
      {bool enhance = false,
      OcrTuning tuning = const OcrTuning(),
      List<Map<String, dynamic>>? trace,

      /// Az óra utolsó elfogadott értéke: ennél kisebb olvasatot nem fogadunk el.
      double? minValue,

      /// Az elfogadható legnagyobb érték (az utolsó elfogadott érték + ésszerű növekedés).
      double? maxValue,

      /// A tanult számjegy-illesztő használata az ML Kit mellett.
      bool learned = true,

      /// Igaz, ha a [path] a kivágott számsor (a tanult illesztő csak ilyenen működik).
      bool cropped = true,
      bool net = true}) async {
    if (meter != null && meter.isLcd) {
      // előbb a betanított hálók (a teljes fotón is működnek), utána a régebbi módszerek
      if (net) {
        final lcd = await _readNet(path, meter, minValue, maxValue, trace);
        if (lcd != null && _lcdUsable(meter, lcd, minValue, maxValue)) return _netResult(meter, lcd);
      }
      return _readLcd(path, meter, enhance, tuning, trace, minValue, maxValue);
    }
    NetReading? nr;
    if (net && cropped && meter != null) {
      nr = await _readNet(path, meter, minValue, maxValue, trace);
      if (nr != null && nr.confidence >= netSure) return _netResult(meter, nr);
    }
    final other = await _readClassic(path, meter,
        enhance: enhance,
        tuning: tuning,
        trace: trace,
        minValue: minValue,
        maxValue: maxValue,
        learned: learned,
        cropped: cropped);
    // ha a többi módszer semmit nem ad, a kevésbé biztos háló is jobb a semminél
    if (other.value == null && nr != null && nr.confidence >= netUsable) return _netResult(meter!, nr);
    return other;
  }

  /// Ennyi bizonyosság felett a háló olvasata magában is elfogadható.
  static const double netSure = 0.75;

  /// Ennyi alatt a háló olvasatát nem vesszük figyelembe.
  static const double netUsable = 0.35;

  /// Elég biztos, ésszerű és a tartományba eső LCD-olvasat.
  static bool _lcdUsable(Meter meter, NetReading nr, double? minValue, double? maxValue) =>
      nr.confidence >= netUsable &&
      SegmentReader.plausible(nr.digits) &&
      inRange(DigitLearning.valueOfDigits(meter, nr.digits), minValue, maxValue);

  static Future<NetReading?> _readNet(String path, Meter meter, double? minValue, double? maxValue,
      List<Map<String, dynamic>>? trace) async {
    try {
      final sw = Stopwatch()..start();
      final nr = await DigitNetStore.read(await File(path).readAsBytes(), meter, lo: minValue, hi: maxValue);
      trace?.add({
        'part': 'neurális háló',
        if (nr == null) 'megjegyzés': 'a számjegyek helye nem található',
        if (nr != null) 'számjegyek': nr.digits,
        if (nr != null) 'tartomány nélkül': nr.raw,
        if (nr != null) 'valószínűség': [for (final p in nr.probs) double.parse(p.toStringAsFixed(3))],
        'ms': sw.elapsedMilliseconds,
      });
      return nr;
    } catch (e) {
      trace?.add({'part': 'neurális háló', 'hiba': '$e'});
      return null;
    }
  }

  static LocalOcrResult _netResult(Meter meter, NetReading nr) => LocalOcrResult(
      DigitLearning.valueOfDigits(meter, nr.digits), nr.digits,
      source: 'halo', confidence: nr.confidence);

  static Future<LocalOcrResult> _readClassic(String path, Meter? meter,
      {bool enhance = false,
      OcrTuning tuning = const OcrTuning(),
      List<Map<String, dynamic>>? trace,
      double? minValue,
      double? maxValue,
      bool learned = true,
      bool cropped = true}) async {
    if (learned && cropped && meter != null && meter.id != null) {
      try {
        final fast = await _fastLearned(path, meter, minValue, maxValue, trace);
        if (fast != null) return fast;
      } catch (e) {
        trace?.add({'part': 'gyors olvasás', 'hiba': '$e'});
      }
    }
    final ml = await _readMl(path, meter,
        enhance: enhance, tuning: tuning, trace: trace, minValue: minValue, maxValue: maxValue);
    if (!learned || !cropped || meter == null || meter.id == null) return ml;
    try {
      return await _withLearned(path, meter, ml, trace, minValue, maxValue);
    } catch (e) {
      trace?.add({'part': 'tanult illesztés', 'hiba': '$e'});
      return ml;
    }
  }


  /// LCD (hétszegmenses) kijelző olvasása: előbb a szegmens-olvasó, majd az ML Kit.
  /// Minden olvasatnak ésszerűnek kell lennie: nem 0, nem „sok 8-as”, nem kisebb az előző
  /// értéknél és nem nagyobb a megengedett növekedésnél.
  static Future<LocalOcrResult> _readLcd(String path, Meter meter, bool enhance, OcrTuning tuning,
      List<Map<String, dynamic>>? trace, double? minValue, double? maxValue) async {
    final total = meter.intDigits + meter.decDigits;
    bool ok(String digits) {
      if (!SegmentReader.plausible(digits)) return false;
      return inRange(DigitLearning.valueOfDigits(meter, digits), minValue, maxValue);
    }

    LocalOcrResult? partial;
    try {
      final sw = Stopwatch()..start();
      final sr = await SegmentReader.read(await File(path).readAsBytes(), total);
      trace?.add({
        'part': 'szegmens-olvasó',
        'számjegyek': sr?.digits,
        'ismert': sr?.found,
        'sötét a világoson': sr?.darkOnLight,
        'ms': sw.elapsedMilliseconds,
      });
      if (sr != null) {
        if (sr.complete && ok(sr.digits)) {
          return LocalOcrResult(DigitLearning.valueOfDigits(meter, sr.digits), sr.digits, source: 'szegmens');
        }
        // néhány ismeretlen számjegy: a tartomány utolsó jegyeivel pótoljuk
        if (!sr.complete) {
          final tail = RegExp(r'\d+$').firstMatch(sr.digits)?.group(0) ?? '';
          final d = tail.isEmpty ? null : decodeInRange(tail.padLeft(total, '0'), meter, minValue, maxValue);
          if (d != null && ok(d.raw)) {
            return LocalOcrResult(d.value, d.raw, source: 'szegmens');
          }
        }
        if (sr.complete && SegmentReader.plausible(sr.digits)) {
          partial = LocalOcrResult(DigitLearning.valueOfDigits(meter, sr.digits), sr.digits, source: 'szegmens');
        }
      }
    } catch (e) {
      trace?.add({'part': 'szegmens-olvasó', 'hiba': '$e'});
    }
    final ml = await _readMl(path, meter,
        enhance: enhance, tuning: tuning, trace: trace, minValue: minValue, maxValue: maxValue);
    final mlDigits = ml.value == null ? '' : DigitLearning.digitsOf(meter, ml.value) ?? '';
    if (ml.value != null && ok(mlDigits)) return ml;
    trace?.add({'part': 'ésszerűségi ellenőrzés', 'megjegyzés': 'az LCD olvasat nem ésszerű', 'ml': ml.value});
    // az ésszerűtlen ML Kit olvasatnál a (tartományon kívüli, de ésszerű) szegmens-olvasat jobb a semminél
    return partial != null && inRange(partial.value!, minValue, maxValue) ? partial : LocalOcrResult(null, ml.raw);
  }

  /// Egyetlen képből, több módszerrel olvas: előbb a beállított hangolással (és a tanult
  /// sablonokkal), és ha ez nem ad teljes értékű olvasatot (a várt számjegyszám), az alap
  /// többváltozatos móddal és szétvágás nélküli sorral is próbálkozik. Az első teljes értékű
  /// olvasatot adja, ha nincs ilyen, a legtöbbször előforduló értéket.
  static Future<LocalOcrResult> readThorough(String path, Meter? meter,
      {bool enhance = false,
      OcrTuning tuning = const OcrTuning(),
      List<Map<String, dynamic>>? trace,
      double? minValue,
      double? maxValue,
      bool learned = true,
      bool cropped = true,

      bool net = true,

      /// A felhasználó leállíthatja: ekkor a már kész módszerek eredményéből dolgozik tovább.
      OcrCancel? cancel,

      /// Folyamatjelzés: a kész módszer neve, sorszáma, az összes módszer és az eddigi legjobb olvasat.
      void Function(String stage, int done, int all, LocalOcrResult? best)? onProgress}) async {
    final total = meter == null ? null : meter.intDigits + meter.decDigits;
    bool good(LocalOcrResult r) =>
        r.value != null && (total == null || r.raw.replaceAll(RegExp(r'[^0-9]'), '').length == total);
    final plans = <(String, OcrTuning, bool, bool)>[
      ('beállított', tuning, enhance, learned),
      ('alap többváltozatos', const OcrTuning(), true, learned),
      if (tuning.splitOn) ('szétvágás nélkül', tuning.copyWith(splitMode: 'off'), true, learned),
      if (learned && cropped && meter != null && !meter.isLcd) ('csak ML Kit (kontroll)', const OcrTuning(), true, false),
    ];
    final seen = <String>{};
    final tried = <LocalOcrResult>[];
    var done = 0;
    // LCD-nél a háló maga keresi meg a számjegyeket, ezért kivágás nélkül is használható
    final useNet = net && meter != null && (cropped || meter.isLcd);
    final all = plans.length + (useNet ? 1 : 0);
    LocalOcrResult? fromNet;
    if (useNet && cancel?.cancelled != true) {
      onProgress?.call('neurális háló', 0, all, null);
      final nr = await _readNet(path, meter, minValue, maxValue, trace);
      done++;
      if (nr != null && (meter.isLcd ? _lcdUsable(meter, nr, minValue, maxValue) : nr.confidence >= netUsable)) {
        final r = _netResult(meter, nr);
        fromNet = r;
        // a biztosabb háló-olvasat több szavazatot ér; döntetlennél az első (a háló) nyer
        final votes = nr.confidence >= 0.9 ? 4 : (nr.confidence >= netSure ? 2 : 1);
        tried.addAll(List.filled(votes, r));
      }
      onProgress?.call('neurális háló', done, all, fromNet);
      // biztos LCD-olvasatnál a többi (LCD-n gyengébb) módszerre nincs szükség
      if (nr != null && meter.isLcd && nr.confidence >= netSure && _lcdUsable(meter, nr, minValue, maxValue)) {
        return fromNet!;
      }
    }
    for (final (name, t, enh, lrn) in plans) {
      final key = '${jsonEncode(t.toJson())}|$enh|$lrn';
      if (!seen.add(key)) continue;
      if (cancel?.cancelled == true) break;
      onProgress?.call(name, done, all, _bestOf(tried, meter, total, minValue, maxValue));
      final run = read(path, meter,
          enhance: enh,
          tuning: t,
          trace: trace,
          minValue: minValue,
          maxValue: maxValue,
          learned: lrn,
          cropped: cropped,
          net: false);
      final r = cancel == null ? await run : await Future.any<LocalOcrResult?>([run, cancel.future.then((_) => null)]);
      if (r == null) break; // leállították
      done++;
      trace?.add({'part': 'alapos olvasás', 'módszer': name, 'érték': r.value, 'nyers': r.raw, 'teljes': good(r)});
      tried.add(r);
      onProgress?.call(name, done, all, _bestOf(tried, meter, total, minValue, maxValue));
    }
    if (tried.isEmpty) return LocalOcrResult(null, '');
    final best = _bestOf(tried, meter, total, minValue, maxValue) ?? tried.first;
    // ha a szavazás a háló értékét hozta, a forrás is a háló (a tévesztés-javítás nem írja át)
    return (fromNet != null && best.value == fromNet.value) ? fromNet : best;
  }

  /// A kész olvasatok közös eredménye: a teljes hosszúságú, a tartományba eső olvasatok
  /// számjegyenkénti szavazása; ha nincs ilyen, a legtöbbször előforduló érték.
  static LocalOcrResult? _bestOf(
      List<LocalOcrResult> tried, Meter? meter, int? total, double? minValue, double? maxValue) {
    if (tried.isEmpty) return null;
    final goods = [
      for (final r in tried)
        if (r.value != null &&
            (total == null || r.raw.replaceAll(RegExp(r'[^0-9]'), '').length == total) &&
            inRange(r.value!, minValue, maxValue))
          r
    ];
    if (goods.isNotEmpty && meter != null) {
      return _guard(consensus(goods, meter), meter, minValue, maxValue, null);
    }
    if (goods.isNotEmpty) return goods.first;
    final counts = <double, int>{};
    for (final r in tried) {
      if (r.value != null) counts[r.value!] = (counts[r.value!] ?? 0) + 1;
    }
    if (counts.isEmpty) return tried.first;
    final bestV = counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    return tried.firstWhere((r) => r.value == bestV);
  }

  /// Az ML Kit olvasatának összevetése a tanult sablonokkal. Ahol a tanult motor biztos
  /// (elég hasonló és egyértelmű minta), az ő számjegye számít, máshol az ML Kité.
  static Future<LocalOcrResult> _withLearned(String path, Meter meter, LocalOcrResult ml,
      List<Map<String, dynamic>>? trace, double? minValue, double? maxValue) async {
    final total = meter.intDigits + meter.decDigits;
    final samples = await DigitStore.samples(meter.id!);
    if (samples.length < DigitMatcher.minSamples) {
      trace?.add({'part': 'tanult illesztés', 'minták': samples.length, 'megjegyzés': 'kevés minta, az ML Kit olvas'});
      return ml;
    }
    final ex = await DigitStore.cells(await File(path).readAsBytes(), meter);
    if (ex == null || ex.prints.length != total) {
      trace?.add({'part': 'tanult illesztés', 'hiba': 'a számsor nem vágható cellákra'});
      return ml;
    }
    final ms = await DigitStore.match(ex.prints, samples);
    final mlD = ml.raw.replaceAll(RegExp(r'[^0-9]'), '');
    final mlOk = ml.value != null && mlD.length == total;
    final buf = StringBuffer(), raw = StringBuffer();
    var fromLearned = 0, fromMl = 0;
    var complete = true;
    for (var i = 0; i < total; i++) {
      final m = ms[i];
      if (m.ok) {
        buf.write(m.digit);
        raw.write(m.digit);
        fromLearned++;
      } else {
        raw.write('?');
        if (mlOk) {
          buf.write(mlD[i]);
          fromMl++;
        } else {
          complete = false;
        }
      }
    }
    trace?.add({
      'part': 'tanult illesztés',
      'minták': samples.length,
      'sablon': raw.toString(),
      'mlkit': mlOk ? mlD : ml.raw,
      'cellák': [
        for (final m in ms)
          {
            'szám': m.digit,
            'hasonlóság': double.parse(m.sim.toStringAsFixed(3)),
            'második': m.second,
            'különbség': double.parse(m.margin.toStringAsFixed(3)),
            'biztos': m.ok,
          }
      ],
    });
    if (fromLearned == 0 || !complete) {
      return LocalOcrResult(ml.value, ml.raw, split: ml.split, source: ml.source, learned: raw.toString());
    }
    final digits = buf.toString();
    final value = meter.fromDigits(digits.substring(0, meter.intDigits), digits.substring(meter.intDigits));
    if (!inRange(value, minValue, maxValue)) {
      trace?.add({'part': 'tanult illesztés', 'megjegyzés': 'a tanult olvasat kívül esik az elfogadható tartományon, az ML Kit marad'});
      return LocalOcrResult(ml.value, ml.raw, split: ml.split, source: ml.source, learned: raw.toString());
    }
    return LocalOcrResult(value, digits,
        split: ml.split, source: fromMl == 0 ? 'tanult' : 'vegyes', learned: raw.toString());
  }

  static Future<LocalOcrResult> _readMl(String path, Meter? meter,
      {bool enhance = false,
      OcrTuning tuning = const OcrTuning(),
      List<Map<String, dynamic>>? trace,
      double? minValue,
      double? maxValue}) async {
    if (!enhance || meter == null) {
      final o = await recognize(path);
      var r = digitsFrom(o, meter);
      if (meter != null) r = _rescue(o, r, meter, minValue, maxValue);
      return _atLeast(r, minValue, maxValue);
    }

    void log(String part, List<EngineRun> runs) {
      if (trace == null) return;
      for (final r in runs) {
        trace.add({
          'part': part,
          'engine': r.engine,
          'raw': r.text.text,
          'digits': digitsOnly(r.text),
          'ms': r.ms,
          if (r.error != null) 'error': r.error,
        });
      }
    }

    final temps = <String>[];
    final voters = <OcrText>[];
    double? usedSplit;
    try {
      if (tuning.useOriginal) {
        final runs = await ocrPath(path, tuning);
        log('original', runs);
        for (final r in runs) {
          voters.add(r.text);
        }
      }
      if (!tuning.usesPipeline) {
        final variants = await ImagePrep.enhancedVariants(path);
        // a változatok felismerése egyszerre indul (a natív felismerő párhuzamosan dolgozik)
        final paths = [for (final v in variants) await _writeTemp(v, temps, 'jpg')];
        final all = await Future.wait([for (final vp in paths) ocrPath(vp, tuning)]);
        for (final runs in all) {
          log('variáns', runs);
          for (final r in runs) {
            voters.add(r.text);
          }
        }
      } else {
        final bytes = await File(path).readAsBytes();
        if (tuning.splitOn && meter.decDigits > 0) {
          final decSteps = tuning.decSteps.isEmpty ? tuning.steps : tuning.decSteps;
          // határjelöltek: automatikusan több módszerrel, kézi módban a megadott hely
          var cands = <double>[tuning.splitFrac];
          var width = 0;
          if (tuning.splitMode == 'auto') {
            final sr = await compute(detectSplitSync, SplitArgs(bytes, meter.intDigits, meter.decDigits));
            width = sr.width;
            cands = [sr.frac];
            for (final c in sr.cands) {
              if (cands.every((x) => (x - c.frac).abs() > 0.012)) cands.add(c.frac);
            }
            // a legjobb jelölt körüli kis eltolások is, ha az első próbák nem adnak 5+3 számjegyet
            for (final d in const [-0.02, 0.02, -0.04, 0.04]) {
              final f = sr.frac + d;
              if (f > 0.05 && f < 0.95 && cands.every((x) => (x - f).abs() > 0.012)) cands.add(f);
            }
            if (cands.length > 6) cands = cands.sublist(0, 6);
          }
          List<EngineRun>? firstIp, firstDp;
          double? firstF;
          var chosen = false;
          for (final f in cands) {
            final ip = await runPart(bytes, tuning.steps, 0, f, tuning, temps);
            final dp = await runPart(bytes, decSteps, f, 1, tuning, temps);
            firstIp ??= ip;
            firstDp ??= dp;
            firstF ??= f;
            final pairs = <OcrText>[];
            var nInt = 0, nDec = 0;
            for (var k = 0; k < min(ip.length, dp.length); k++) {
              final di = digitsOnly(ip[k].text), dd = digitsOnly(dp[k].text);
              nInt = di.length;
              nDec = dd.length;
              if (_splitOk(di, dd, meter)) {
                pairs.add(_asText(di.padLeft(meter.intDigits, '0') + dd));
              }
            }
            final ok = pairs.isNotEmpty;
            trace?.add({
              'part': 'szétvágás',
              'frac': double.parse(f.toStringAsFixed(4)),
              if (width > 0) 'px': (f * width).round(),
              'intDigits': nInt,
              'decDigits': nDec,
              'expected': '${meter.intDigits},${meter.decDigits}',
              'valid': ok,
            });
            if (ok) {
              usedSplit = f;
              log('egész (0–${f.toStringAsFixed(2)})', ip);
              log('tizedes (${f.toStringAsFixed(2)}–1)', dp);
              voters.addAll(pairs);
              chosen = true;
              break;
            }
          }
          if (!chosen) {
            // egyik határ sem adott a várt számjegyszámot: az első jelölt nyers olvasata marad,
            // és a teljes sor olvasása is szavaz
            usedSplit = firstF;
            if (firstIp != null && firstDp != null) {
              final ff = firstF ?? 0.5;
              log('egész (0–${ff.toStringAsFixed(2)})', firstIp);
              log('tizedes (${ff.toStringAsFixed(2)}–1)', firstDp);
              for (var k = 0; k < min(firstIp.length, firstDp.length); k++) {
                voters.add(_asText(digitsOnly(firstIp[k].text) + digitsOnly(firstDp[k].text)));
              }
            }
            final whole = await runPart(bytes, tuning.steps, 0, 1, tuning, temps);
            log('teljes (tartalék)', whole);
            for (final r in whole) {
              voters.add(r.text);
            }
          }
        } else {
          final runs = await runPart(bytes, tuning.steps, 0, 1, tuning, temps);
          log('teljes', runs);
          for (final r in runs) {
            voters.add(r.text);
          }
        }
      }
      var results = [for (final t in voters) _rescue(t, digitsFrom(t, meter), meter, minValue, maxValue)];
      if (minValue != null || maxValue != null) {
        final okOnes = [for (final r in results) if (r.value != null && inRange(r.value!, minValue, maxValue)) r];
        trace?.add({
          'part': 'ésszerűségi ellenőrzés',
          'min': minValue,
          'max': maxValue,
          'megmaradt': okOnes.length,
          'összes': results.length
        });
        results = okOnes;
      }
      if (results.isEmpty) return LocalOcrResult(null, '', split: usedSplit);
      final c = consensus(results, meter);
      return LocalOcrResult(c.value, c.raw, split: usedSplit);
    } finally {
      for (final f in temps) {
        try {
          File(f).deleteSync();
        } catch (_) {}
      }
    }
  }

  /// Több felismerési eredményből egy: gördülő számjegyeknél számjegyenkénti szavazás
  /// a teljes hosszúságú olvasatok között, LCD-nél a leggyakoribb érték. Döntetlennél a
  /// korábbi (az eredeti képről származó) olvasat nyer.
  static LocalOcrResult consensus(List<LocalOcrResult> results, Meter meter) {
    if (meter.isLcd) {
      final counts = <String, int>{};
      final first = <String, LocalOcrResult>{};
      for (final r in results) {
        if (r.value == null) continue;
        final k = r.value!.toStringAsFixed(meter.decDigits);
        counts[k] = (counts[k] ?? 0) + 1;
        first.putIfAbsent(k, () => r);
      }
      if (counts.isEmpty) return results.isEmpty ? LocalOcrResult(null, '') : results.first;
      var bestK = counts.keys.first;
      for (final k in counts.keys) {
        if (counts[k]! > counts[bestK]!) bestK = k;
      }
      return first[bestK]!;
    }

    final total = meter.intDigits + meter.decDigits;
    final full = [
      for (final r in results)
        if (r.value != null && r.raw.length == total) r.raw,
    ];
    if (full.isEmpty) {
      for (final r in results) {
        if (r.value != null) return r;
      }
      return results.isEmpty ? LocalOcrResult(null, '') : results.first;
    }
    final buf = StringBuffer();
    for (var pos = 0; pos < total; pos++) {
      final counts = List<int>.filled(10, 0);
      for (final s in full) {
        final d = int.tryParse(s[pos]);
        if (d != null) counts[d]++;
      }
      var best = int.parse(full.first[pos]);
      for (var d = 0; d < 10; d++) {
        if (counts[d] > counts[best]) best = d;
      }
      buf.write(best);
    }
    final voted = buf.toString();
    return LocalOcrResult(
      meter.fromDigits(voted.substring(0, meter.intDigits), voted.substring(meter.intDigits)),
      voted,
    );
  }
}
