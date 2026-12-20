import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Hétszegmenses (LCD) kijelző offline olvasója.
///
/// Nem szövegfelismerés: a kivágott számsort kétszínűre küszöböli, megkeresi a számjegyek
/// sávját, oszlopfolytonos számjegyekre vágja (a tizedespontot, a kis jeleket és a
/// fogyasztásjelzőt a magasságuk alapján kihagyja), és minden számjegynél a hét szegmens
/// meglétét méri. A szegmenskombinációból táblázat adja a számjegyet.
class SegmentReading {
  /// A számjegyek (jobbról igazítva, a hiányzó vezető helyek '0'), ismeretlen: '?'.
  final String digits;
  final int found;
  final bool darkOnLight;
  const SegmentReading(this.digits, this.found, this.darkOnLight);
  bool get complete => !digits.contains('?');
}

class SegmentArgs {
  final Uint8List bytes;
  final int total;
  const SegmentArgs(this.bytes, this.total);
}

class SegmentReader {
  // szegmens-bitek: a=1 b=2 c=4 d=8 e=16 f=32 g=64
  static const Map<int, String> table = {
    1 + 2 + 4 + 8 + 16 + 32: '0',
    2 + 4: '1',
    1 + 2 + 8 + 16 + 64: '2',
    1 + 2 + 4 + 8 + 64: '3',
    2 + 4 + 32 + 64: '4',
    1 + 4 + 8 + 32 + 64: '5',
    1 + 4 + 8 + 16 + 32 + 64: '6',
    1 + 2 + 4: '7',
    1 + 2 + 4 + 32: '7',
    127: '8',
    1 + 2 + 4 + 8 + 32 + 64: '9',
    2 + 4 + 8 + 32 + 64: '9',
  };

  /// Ésszerűségi ellenőrzés: nem csupa 0, és nem „sok 8-as” (a kijelző próbaképe).
  static bool plausible(String digits) {
    if (digits.isEmpty || digits.contains('?')) return false;
    if (RegExp(r'^0+$').hasMatch(digits)) return false;
    final eights = '8'.allMatches(digits).length;
    if (digits.length >= 4 && eights * 2 > digits.length) return false;
    return true;
  }

  static Future<SegmentReading?> read(Uint8List bytes, int total) =>
      compute(readSync, SegmentArgs(bytes, total));

  static SegmentReading? readSync(SegmentArgs a) {
    var src = img.decodeImage(a.bytes);
    if (src == null) return null;
    if (src.width > 700) src = img.copyResize(src, width: 700, interpolation: img.Interpolation.average);
    final w = src.width, h = src.height;
    final g = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final px = src.getPixel(x, y);
        g[y * w + x] = (0.299 * px.r + 0.587 * px.g + 0.114 * px.b).round().clamp(0, 255);
      }
    }
    // Otsu-küszöb
    final hist = List<int>.filled(256, 0);
    for (final v in g) {
      hist[v]++;
    }
    final n = g.length;
    var sum = 0.0;
    for (var i = 0; i < 256; i++) {
      sum += i * hist[i];
    }
    var wb = 0, sb = 0.0, best = -1.0, thr = 128;
    for (var t = 0; t < 256; t++) {
      wb += hist[t];
      if (wb == 0) continue;
      final wf = n - wb;
      if (wf == 0) break;
      sb += t * hist[t];
      final mb = sb / wb, mf = (sum - sb) / wf;
      final between = wb.toDouble() * wf * (mb - mf) * (mb - mf);
      if (between > best) {
        best = between;
        thr = t;
      }
    }
    SegmentReading? bestRes;
    for (final dark in [true, false]) {
      final mask = Uint8List(w * h);
      for (var i = 0; i < mask.length; i++) {
        mask[i] = (dark ? g[i] <= thr : g[i] > thr) ? 1 : 0;
      }
      final r = _decode(mask, w, h, a.total, dark);
      if (r == null) continue;
      if (r.complete && plausible(r.digits)) return r;
      if (bestRes == null || r.found > bestRes.found) bestRes = r;
    }
    return bestRes;
  }

  static SegmentReading? _decode(Uint8List m, int w, int h, int total, bool dark) {
    // vízszintes sávok: sorok, ahol van elég előtér
    final rowCnt = List<int>.filled(h, 0);
    var fg = 0;
    for (var y = 0; y < h; y++) {
      var c = 0;
      for (var x = 0; x < w; x++) {
        c += m[y * w + x];
      }
      rowCnt[y] = c;
      fg += c;
    }
    if (fg < w * h * 0.01 || fg > w * h * 0.6) return null; // nincs jel / a háttér az előtér
    // a legmagasabb összefüggő sávot (2 soros réseket átugorva) keressük
    final rowOn = [for (var y = 0; y < h; y++) rowCnt[y] > w * 0.02];
    var bandTop = 0, bandBot = 0, bestLen = 0;
    var y0 = -1, last = -1;
    for (var y = 0; y <= h; y++) {
      final on = y < h && rowOn[y];
      if (on) {
        if (y0 < 0) y0 = y;
        last = y;
      } else if (y0 >= 0 && (y >= h || y - last > 2)) {
        if (last - y0 + 1 > bestLen) {
          bestLen = last - y0 + 1;
          bandTop = y0;
          bandBot = last;
        }
        y0 = -1;
      }
    }
    final bandH = bandBot - bandTop + 1;
    if (bandH < 12) return null;
    // oszlopfolyamok a sávban
    final colOn = List<bool>.filled(w, false);
    for (var x = 0; x < w; x++) {
      var c = 0;
      for (var y = bandTop; y <= bandBot; y++) {
        c += m[y * w + x];
      }
      colOn[x] = c > 0;
    }
    final runs = <(int, int)>[]; // x0..x1
    var s = -1;
    for (var x = 0; x <= w; x++) {
      final on = x < w && colOn[x];
      if (on && s < 0) s = x;
      if (!on && s >= 0) {
        runs.add((s, x - 1));
        s = -1;
      }
    }
    // csak a magas folyamok számjegyek (a pont, a jelek alacsonyak)
    final digitRuns = <(int, int, int, int)>[]; // x0,x1,top,bottom
    for (final (x0, x1) in runs) {
      var top = bandBot, bot = bandTop;
      for (var y = bandTop; y <= bandBot; y++) {
        for (var x = x0; x <= x1; x++) {
          if (m[y * w + x] == 1) {
            top = min(top, y);
            bot = max(bot, y);
            break;
          }
        }
      }
      if (bot - top + 1 >= bandH * 0.6) digitRuns.add((x0, x1, top, bot));
    }
    if (digitRuns.isEmpty) return null;
    // a legszélesebb folyam a számjegy szélessége (a „1” keskeny)
    var dw = 0;
    for (final r in digitRuns) {
      dw = max(dw, r.$2 - r.$1 + 1);
    }
    var use = digitRuns;
    if (use.length > total) use = use.sublist(use.length - total);
    // összeolvadt (dőlt betűs) számjegyek: a nagyon széles folyamot felosztjuk
    final cells = <(int, int, int, int)>[];
    for (final r in use) {
      final rw = r.$2 - r.$1 + 1;
      if (rw > dw * 1.6 && dw > 0) {
        final k = (rw / (dw * 0.9)).round().clamp(2, total);
        for (var i = 0; i < k; i++) {
          cells.add((r.$1 + (rw * i / k).round(), r.$1 + (rw * (i + 1) / k).round() - 1, r.$3, r.$4));
        }
      } else {
        cells.add(r);
      }
    }
    var cu = cells;
    if (cu.length > total) cu = cu.sublist(cu.length - total);
    // a legjellemzőbb teljes szélesség: a legszélesebb ténylegesen különálló folyam
    final cellW = cu.map((c) => c.$2 - c.$1 + 1).reduce((a, b) => a > b ? a : b);
    final out = StringBuffer();
    var found = 0;
    for (final c in cu) {
      var x0 = c.$1, x1 = c.$2;
      final cwid = x1 - x0 + 1;
      if (cwid < cellW * 0.6) x0 = x1 - cellW + 1; // a keskeny jel („1”) a cella jobb oldalán áll
      final d = _digit(m, w, h, x0, x1, c.$3, c.$4);
      if (d != null) found++;
      out.write(d ?? '?');
    }
    var digits = out.toString();
    // a hiányzó vezető helyek nullák (a kijelző nem mutatja a vezető nullát)
    if (digits.length < total) digits = digits.padLeft(total, '0');
    return SegmentReading(digits, found, dark);
  }

  static String? _digit(Uint8List m, int w, int h, int x0, int x1, int y0, int y1) {
    final cw = x1 - x0 + 1, ch = y1 - y0 + 1;
    if (cw < 3 || ch < 8) return null;
    double frac(double fx0, double fx1, double fy0, double fy1) {
      final xa = (x0 + fx0 * cw).floor(), xb = max(xa + 1, (x0 + fx1 * cw).ceil());
      final ya = (y0 + fy0 * ch).floor(), yb = max(ya + 1, (y0 + fy1 * ch).ceil());
      var on = 0, all = 0;
      for (var y = ya; y < yb && y < h; y++) {
        for (var x = xa; x < xb && x < w; x++) {
          if (x < 0 || y < 0) continue;
          all++;
          on += m[y * w + x];
        }
      }
      return all == 0 ? 0 : on / all;
    }

    const thr = 0.40;
    var bits = 0;
    if (frac(0.25, 0.75, 0.0, 0.16) > thr) bits |= 1; // a
    if (frac(0.70, 1.0, 0.14, 0.46) > thr) bits |= 2; // b
    if (frac(0.70, 1.0, 0.54, 0.86) > thr) bits |= 4; // c
    if (frac(0.25, 0.75, 0.84, 1.0) > thr) bits |= 8; // d
    if (frac(0.0, 0.30, 0.54, 0.86) > thr) bits |= 16; // e
    if (frac(0.0, 0.30, 0.14, 0.46) > thr) bits |= 32; // f
    if (frac(0.25, 0.75, 0.42, 0.58) > thr) bits |= 64; // g
    return table[bits];
  }
}
