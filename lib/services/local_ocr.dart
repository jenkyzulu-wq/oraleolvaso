import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models.dart';
import 'image_prep.dart';
import 'ocr_tuning.dart';
import 'pipeline.dart';
import 'tesseract_service.dart';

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

class LocalOcrResult {
  final double? value;
  final String raw;

  /// A fekete / piros határ helye a szélesség arányában, ha szétválasztva olvasott.
  final double? split;
  LocalOcrResult(this.value, this.raw, {this.split});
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

  /// Egy képfájl felismerése a beállított motor(ok)kal. Ha a Tesseract nyelvi adata
  /// hiányzik, az ML Kit olvas helyette (és ez a hibamezőben látszik).
  static Future<List<EngineRun>> ocrPath(String path, OcrTuning t) async {
    final out = <EngineRun>[];
    var engine = t.engine;
    String? note;
    if (engine != 'mlkit' && !await TesseractService.hasLang(t.tessLang)) {
      note = 'A(z) ${t.tessLang} nyelvi adat nincs az appban, ML Kit olvas.';
      engine = 'mlkit';
    }
    if (engine != 'tesseract') {
      final sw = Stopwatch()..start();
      final o = await recognize(path);
      out.add(EngineRun('mlkit', o, note, sw.elapsedMilliseconds));
    }
    if (engine != 'mlkit') {
      final sw = Stopwatch()..start();
      final r = await TesseractService.recognize(path, t.tessLang, psm: t.psm, whitelist: t.whitelist);
      out.add(EngineRun('tesseract', r.text, r.error, sw.elapsedMilliseconds));
    }
    return out;
  }

  /// A szétvágás jó, ha az egész rész a várt számjegyszámú (a bevezető 0 elveszhet), a tizedes
  /// rész pedig pontosan annyi számjegyű, amennyi a tizedes helyek száma.
  static bool _splitOk(String di, String dd, Meter m) =>
      di.length >= max(1, m.intDigits - 1) && di.length <= m.intDigits && dd.length == m.decDigits;

  static LocalOcrResult _atLeast(LocalOcrResult r, double? minValue) {
    if (minValue == null || r.value == null) return r;
    return r.value! >= minValue - 1e-9 ? r : LocalOcrResult(null, r.raw, split: r.split);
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

      /// Az óra utolsó elfogadott értéke: ennél kisebb olvasatot nem fogadunk el.
      double? minValue}) async {
    if (!enhance || meter == null) {
      final r = digitsFrom(await recognize(path), meter);
      return _atLeast(r, minValue);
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
        for (final v in variants) {
          final vp = await _writeTemp(v, temps, 'jpg');
          final runs = await ocrPath(vp, tuning);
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
      var results = [for (final t in voters) digitsFrom(t, meter)];
      if (minValue != null) {
        final okOnes = [for (final r in results) if (r.value != null && r.value! >= minValue - 1e-9) r];
        trace?.add({'part': 'monoton ellenőrzés', 'minValue': minValue, 'megmaradt': okOnes.length, 'összes': results.length});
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
