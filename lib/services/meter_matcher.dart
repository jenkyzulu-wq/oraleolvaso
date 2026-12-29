import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:image/image.dart' as img;

import '../models.dart';
import 'serial_finder.dart';

class MatchResult {
  int? meterId;
  String? method; // barcode | serial | image
  double score = 0;
  String? barcode; // a képen talált (első) vonalkód
  String? hash; // a kép dHash-e

  /// Óránként a legjobb képi hasonlóság (0..1), akkor is, ha a küszöb alatt van.
  final Map<int, double> scores = {};
}

/// dHash: 16x16 = 256 bites ujjlenyomat szürkeárnyalatos, kicsinyített képből.
/// Top-level függvény, hogy `compute` isolate-ban futhasson.
String? dHashFromBytes(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final oriented = img.bakeOrientation(decoded);
  final small = img.grayscale(
    img.copyResize(oriented,
        width: 17, height: 16, interpolation: img.Interpolation.average),
  );
  final sb = StringBuffer();
  for (var y = 0; y < 16; y++) {
    for (var x = 0; x < 16; x++) {
      final a = small.getPixel(x, y).luminance;
      final b = small.getPixel(x + 1, y).luminance;
      sb.write(a > b ? '1' : '0');
    }
  }
  return sb.toString();
}

class MeterMatcher {
  static double similarity(String a, String b) {
    if (a.length != b.length || a.isEmpty) return 0;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      if (a.codeUnitAt(i) != b.codeUnitAt(i)) diff++;
    }
    return 1 - diff / a.length;
  }

  static Future<List<String>> scanBarcodes(String path) async {
    final scanner = BarcodeScanner();
    try {
      final codes = await scanner.processImage(InputImage.fromFilePath(path));
      return codes
          .map((c) => c.rawValue)
          .whereType<String>()
          .where((v) => v.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    } finally {
      await scanner.close();
    }
  }

  static Future<String?> hashOf(String path) async {
    final bytes = await File(path).readAsBytes();
    return compute(dHashFromBytes, bytes);
  }

  /// 1) vonalkód egyezés, 2) képi hasonlóság a mentett referenciákhoz
  /// (a felhasználói referencia fotók és az automatikusan tanultak együtt).
  static Future<MatchResult> identify(
    String path,
    List<Meter> meters,
    List<MeterRef> refs,
    double threshold, {
    String? ocrText,
  }) async {
    final res = MatchResult();
    final codes = await scanBarcodes(path);
    if (codes.isNotEmpty) res.barcode = codes.first;
    res.hash = await hashOf(path);

    if (res.hash != null) {
      for (final r in refs) {
        final s = similarity(res.hash!, r.hash);
        if (s > (res.scores[r.meterId] ?? 0)) res.scores[r.meterId] = s;
      }
    }

    for (final c in codes) {
      for (final m in meters) {
        if (m.barcode != null && m.barcode!.trim() == c.trim()) {
          res.meterId = m.id;
          res.method = 'barcode';
          res.score = 1;
          return res;
        }
      }
    }

    // A teljes kép OCR szövegében szereplő gyári szám alapján.
    if (ocrText != null && ocrText.isNotEmpty) {
      final m = SerialFinder.match(ocrText, meters);
      if (m != null) {
        res.meterId = m.meter.id;
        res.method = 'serial';
        res.score = 1;
        return res;
      }
    }

    final sorted = res.scores.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    if (sorted.isNotEmpty) {
      final top = sorted.first;
      final second = sorted.length > 1 ? sorted[1].value : 0.0;
      // elég hasonló, és egyértelműen jobb a többinél
      if (top.value >= threshold && top.value - second >= 0.03) {
        res.meterId = top.key;
        res.method = 'image';
        res.score = top.value;
      }
    }
    return res;
  }
}
