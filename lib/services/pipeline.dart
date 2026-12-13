import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'ocr_tuning.dart';

/// Egy képfeldolgozási lánc lefuttatásának bemenete (isolate-ban fut).
class PipeArgs {
  final Uint8List bytes;
  final List<OcrStep> steps;

  /// A kivágás szélességének [x0, x1] arányú sávja (0..1); a teljes képhez 0 és 1.
  final double x0;
  final double x1;
  const PipeArgs(this.bytes, this.steps, {this.x0 = 0, this.x1 = 1});
}

class _Buf {
  int w;
  int h;
  Uint8List rgb;
  _Buf(this.w, this.h, this.rgb);

  static _Buf fromImage(img.Image im) {
    final b = Uint8List(im.width * im.height * 3);
    var i = 0;
    for (var y = 0; y < im.height; y++) {
      for (var x = 0; x < im.width; x++) {
        final p = im.getPixel(x, y);
        b[i++] = p.r.toInt();
        b[i++] = p.g.toInt();
        b[i++] = p.b.toInt();
      }
    }
    return _Buf(im.width, im.height, b);
  }

  img.Image toImage() {
    final im = img.Image(width: w, height: h);
    var i = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        im.setPixelRgb(x, y, rgb[i], rgb[i + 1], rgb[i + 2]);
        i += 3;
      }
    }
    return im;
  }
}

List<int> _histogram(_Buf b) {
  final hist = List<int>.filled(256, 0);
  for (var i = 0; i < b.rgb.length; i += 3) {
    final v = (0.299 * b.rgb[i] + 0.587 * b.rgb[i + 1] + 0.114 * b.rgb[i + 2]).round();
    hist[v.clamp(0, 255).toInt()]++;
  }
  return hist;
}

void _applyLut(_Buf b, Uint8List lut) {
  for (var i = 0; i < b.rgb.length; i++) {
    b.rgb[i] = lut[b.rgb[i]];
  }
}

int _otsu(List<int> hist, int total) {
  var sum = 0.0;
  for (var i = 0; i < 256; i++) {
    sum += i * hist[i];
  }
  var sumB = 0.0, wB = 0, best = 0;
  var maxVar = -1.0;
  for (var t = 0; t < 256; t++) {
    wB += hist[t];
    if (wB == 0) continue;
    final wF = total - wB;
    if (wF == 0) break;
    sumB += t * hist[t];
    final mB = sumB / wB;
    final mF = (sum - sumB) / wF;
    final v = wB * wF * (mB - mF) * (mB - mF);
    if (v > maxVar) {
      maxVar = v;
      best = t;
    }
  }
  return best;
}

_Buf _step(_Buf b, OcrStep s) {
  switch (s.type) {
    case 'gray':
      for (var i = 0; i < b.rgb.length; i += 3) {
        final r = b.rgb[i], g = b.rgb[i + 1], bl = b.rgb[i + 2];
        final v = switch (s.s) {
          'red' => r,
          'green' => g,
          'blue' => bl,
          _ => (0.299 * r + 0.587 * g + 0.114 * bl).round().clamp(0, 255).toInt(),
        };
        b.rgb[i] = v;
        b.rgb[i + 1] = v;
        b.rgb[i + 2] = v;
      }
      return b;
    case 'stretch':
      final hist = _histogram(b);
      final total = b.w * b.h;
      final cut = total * (s.a <= 0 ? 2 : s.a) / 100.0;
      var lo = 0, acc = 0;
      while (lo < 255 && acc + hist[lo] < cut) {
        acc += hist[lo];
        lo++;
      }
      var hi = 255;
      acc = 0;
      while (hi > 0 && acc + hist[hi] < cut) {
        acc += hist[hi];
        hi--;
      }
      if (hi - lo < 20) return b;
      final scale = 255.0 / (hi - lo);
      final lut = Uint8List(256);
      for (var v = 0; v < 256; v++) {
        lut[v] = ((v - lo) * scale).round().clamp(0, 255).toInt();
      }
      _applyLut(b, lut);
      return b;
    case 'contrast':
      final lut = Uint8List(256);
      for (var v = 0; v < 256; v++) {
        lut[v] = ((v - 128) * s.a + 128).round().clamp(0, 255).toInt();
      }
      _applyLut(b, lut);
      return b;
    case 'brightness':
      final lut = Uint8List(256);
      for (var v = 0; v < 256; v++) {
        lut[v] = (v + s.a * 2.55).round().clamp(0, 255).toInt();
      }
      _applyLut(b, lut);
      return b;
    case 'gamma':
      final lut = Uint8List(256);
      final g = s.a <= 0 ? 1.0 : s.a;
      for (var v = 0; v < 256; v++) {
        lut[v] = (255.0 * pow(v / 255.0, 1.0 / g)).round().clamp(0, 255).toInt();
      }
      _applyLut(b, lut);
      return b;
    case 'invert':
      final lut = Uint8List(256);
      for (var v = 0; v < 256; v++) {
        lut[v] = 255 - v;
      }
      _applyLut(b, lut);
      return b;
    case 'threshold':
    case 'otsu':
      final t = s.type == 'otsu' ? _otsu(_histogram(b), b.w * b.h) : s.a.round();
      final lut = Uint8List(256);
      for (var v = 0; v < 256; v++) {
        lut[v] = v > t ? 255 : 0;
      }
      _applyLut(b, lut);
      return b;
    case 'blur':
      final im = img.gaussianBlur(b.toImage(), radius: max(1, s.a.round()));
      return _Buf.fromImage(im);
    case 'scale':
      final h = max(8, s.a.round());
      if (b.h == h) return b;
      final im = img.copyResize(b.toImage(), height: h, interpolation: img.Interpolation.cubic);
      return _Buf.fromImage(im);
    case 'pad':
      final px = s.a.round();
      if (px <= 0) return b;
      // a háttér színe: a szélső képpontok átlaga (auto), vagy fehér / fekete
      int bg;
      if (s.s == 'white') {
        bg = 255;
      } else if (s.s == 'black') {
        bg = 0;
      } else {
        var sum = 0, n = 0;
        void take(int x, int y) {
          final i = (y * b.w + x) * 3;
          sum += b.rgb[i];
          n++;
        }
        for (var x = 0; x < b.w; x++) {
          take(x, 0);
          take(x, b.h - 1);
        }
        for (var y = 0; y < b.h; y++) {
          take(0, y);
          take(b.w - 1, y);
        }
        bg = n == 0 ? 255 : (sum / n).round();
      }
      final nw = b.w + 2 * px, nh = b.h + 2 * px;
      final out = Uint8List(nw * nh * 3);
      out.fillRange(0, out.length, bg);
      for (var y = 0; y < b.h; y++) {
        final src = y * b.w * 3;
        final dst = ((y + px) * nw + px) * 3;
        out.setRange(dst, dst + b.w * 3, b.rgb, src);
      }
      return _Buf(nw, nh, out);
  }
  return b;
}

/// A lánc lefuttatása; a kimenet PNG (veszteségmentes, a küszöbölt képhez is jó).
/// Hibás képnél üres listát ad.
Uint8List runPipelineSync(PipeArgs a) {
  var im = img.decodeImage(a.bytes);
  if (im == null) return Uint8List(0);
  if (a.x0 > 0 || a.x1 < 1) {
    final x = (a.x0 * im.width).round().clamp(0, im.width - 2).toInt();
    final w = ((a.x1 - a.x0) * im.width).round().clamp(1, im.width - x).toInt();
    im = img.copyCrop(im, x: x, y: 0, width: w, height: im.height);
  }
  var b = _Buf.fromImage(im);
  for (final s in a.steps) {
    b = _step(b, s);
  }
  return Uint8List.fromList(img.encodePng(b.toImage()));
}

/// Egy módszer által talált határjelölt.
class SplitCand {
  /// A határ helye a szélesség arányában.
  final double frac;

  /// A módszer neve (naplóhoz).
  final String method;

  /// Megbízhatóság (0..1).
  final double strength;
  const SplitCand(this.frac, this.method, this.strength);

  Map<String, dynamic> toJson() => {
        'frac': double.parse(frac.toStringAsFixed(4)),
        'method': method,
        'strength': double.parse(strength.toStringAsFixed(3)),
      };
}

/// A fekete és a piros számjegyek közti határ keresése.
class SplitResult {
  /// A határ helye a szélesség arányában.
  final double frac;

  /// 'color' = a piros zóna kezdete alapján, 'prior' = a számjegyek számából becsült arány.
  final String source;

  /// A legjobb jelölt "piros-különbsége" (0..1), a megbízhatóság jele.
  final double strength;

  /// Az egyes módszerek jelöltjei (a végső [frac] mellett ezeket is érdemes kipróbálni).
  final List<SplitCand> cands;

  /// Az eredeti kép szélessége képpontban (a naplóhoz: "xxx px-nél").
  final int width;
  const SplitResult(this.frac, this.source, this.strength, {this.cands = const [], this.width = 0});
}

class SplitArgs {
  final Uint8List bytes;
  final int intDigits;
  final int decDigits;
  const SplitArgs(this.bytes, this.intDigits, this.decDigits);
}

/// Megkeresi, hol megy át a számlap háttere feketéből pirosba (a tizedes számjegyek kezdete).
///
/// Három, egymástól független módszert futtat az eredeti képen, és a jelöltek mediánját adja:
///  1. lépcső: több vízszintes sávban, keskeny ablakkal keresi a pirosság ugrását;
///  2. küszöb: az oszlopok átlagos pirosságának a piros zóna szintjének feléig emelkedése;
///  3. többség: a "piros" képpontok oszloparányára illesztett kétszintes (fekete / piros) modell.
/// Ha egyik sem talál érdemi piros zónát, a számjegyek számából becsült arányt adja.
SplitResult detectSplitSync(SplitArgs a) {
  final total = max(1, a.intDigits + a.decDigits);
  final prior = (a.intDigits / total).clamp(0.05, 0.95).toDouble();
  var im = img.decodeImage(a.bytes);
  if (im == null || a.decDigits <= 0) return SplitResult(prior, 'prior', 0);
  final origW = im.width;
  if (im.width > 600) im = img.copyResize(im, width: 600, interpolation: img.Interpolation.average);
  final w = im.width, h = im.height;
  final win = max(5, (w * 0.05).round());
  final lo = max(win + 1, ((prior - 0.3) * w).round());
  final hi = min(w - win - 1, ((prior + 0.3) * w).round());
  SplitResult fallback() => SplitResult(prior, 'prior', 0, width: origW, cands: [SplitCand(prior, 'becslés', 0)]);
  if (hi <= lo) return fallback();

  // képpontonkénti pirosság és "piros-e" maszk
  final rd = List<double>.filled(w * h, 0);
  final mask = List<bool>.filled(w * h, false);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final px = im.getPixel(x, y);
      final r = px.r.toInt(), g = px.g.toInt(), b = px.b.toInt();
      rd[y * w + x] = max(0, r - max(g, b)).toDouble();
      mask[y * w + x] = r > 70 && r > g * 1.5 && r > b * 1.5;
    }
  }

  final cands = <SplitCand>[];

  // 1. lépcső több sávban
  {
    const bands = 9;
    final y0 = (h * 0.08).round(), y1 = (h * 0.92).round();
    final bh = max(1, (y1 - y0) ~/ bands);
    final found = <({double x, double s})>[];
    for (var bnd = 0; bnd < bands; bnd++) {
      final ya = y0 + bnd * bh, yb = min(h, ya + bh);
      if (yb <= ya) continue;
      final pre = List<double>.filled(w + 1, 0);
      for (var x = 0; x < w; x++) {
        var sum = 0.0;
        for (var y = ya; y < yb; y++) {
          sum += rd[y * w + x];
        }
        pre[x + 1] = pre[x] + sum / (yb - ya);
      }
      double mean(int from, int to) => (pre[to] - pre[from]) / (to - from);
      var best = 0.0;
      final sc = List<double>.filled(w, 0);
      for (var x = lo; x <= hi; x++) {
        sc[x] = mean(x, x + win) - mean(x - win, x);
        if (sc[x] > best) best = sc[x];
      }
      if (best / 255 < 0.05) continue;
      for (var x = lo; x <= hi; x++) {
        if (sc[x] >= best * 0.9) {
          found.add((x: x.toDouble(), s: best / 255));
          break;
        }
      }
    }
    if (found.isNotEmpty) {
      final maxS = found.map((c) => c.s).reduce(max);
      final good = found.where((c) => c.s >= maxS * 0.4).toList()..sort((p, q) => p.x.compareTo(q.x));
      final sumW = good.fold<double>(0, (t, c) => t + c.s);
      var acc = 0.0, xm = good.last.x;
      for (final c in good) {
        acc += c.s;
        if (acc >= sumW / 2) {
          xm = c.x;
          break;
        }
      }
      cands.add(SplitCand(xm / w, 'lépcső (${good.length} sáv)', sumW / good.length));
    }
  }

  // oszlopprofilok az egész magasságon
  final colRd = List<double>.filled(w, 0), colMask = List<double>.filled(w, 0);
  for (var x = 0; x < w; x++) {
    var sr = 0.0, sm = 0;
    for (var y = 0; y < h; y++) {
      sr += rd[y * w + x];
      if (mask[y * w + x]) sm++;
    }
    colRd[x] = sr / h;
    colMask[x] = sm / h;
  }
  List<double> smooth(List<double> v, int k) {
    final out = List<double>.filled(v.length, 0);
    for (var i = 0; i < v.length; i++) {
      var s = 0.0, n = 0;
      for (var j = max(0, i - k); j <= min(v.length - 1, i + k); j++) {
        s += v[j];
        n++;
      }
      out[i] = s / n;
    }
    return out;
  }

  // 2. küszöb: a piros zóna szintjének feléig emelkedik az oszlop-pirosság
  {
    final sm = smooth(colRd, max(1, w ~/ 150));
    final sorted = [...sm]..sort();
    final level = sorted[(sorted.length * 0.9).floor().clamp(0, sorted.length - 1).toInt()];
    if (level >= 12) {
      for (var x = lo; x <= hi; x++) {
        if (sm[x] >= level * 0.5) {
          // marad is: a következő ablakban nem esik vissza 35% alá az átlag
          var m = 0.0;
          for (var j = x; j < min(w, x + win); j++) {
            m += sm[j];
          }
          if (m / min(win, w - x) >= level * 0.35) {
            cands.add(SplitCand(x / w, 'küszöb', (level / 255).clamp(0.0, 1.0).toDouble()));
            break;
          }
        }
      }
    }
  }

  // 3. többség: kétszintes (fekete / piros) illesztés a piros-képpont arányra
  {
    final f = smooth(colMask, 1);
    final mx = f.reduce(max);
    if (mx >= 0.12) {
      var xend = w - 1;
      while (xend > 0 && f[xend] < mx * 0.3) {
        xend--;
      }
      if (xend > lo + 4) {
        final pre = List<double>.filled(xend + 2, 0), pre2 = List<double>.filled(xend + 2, 0);
        for (var x = 0; x <= xend; x++) {
          pre[x + 1] = pre[x] + f[x];
          pre2[x + 1] = pre2[x] + f[x] * f[x];
        }
        double sse(int from, int to) {
          final n = to - from;
          if (n <= 0) return 0;
          final s1 = pre[to] - pre[from], s2 = pre2[to] - pre2[from];
          return s2 - s1 * s1 / n;
        }

        var bx = -1;
        var bs = double.infinity;
        for (var x = lo; x <= min(hi, xend - 3); x++) {
          final ml = (pre[x] - pre[0]) / x;
          final mr = (pre[xend + 1] - pre[x]) / (xend + 1 - x);
          if (mr <= ml) continue;
          final e = sse(0, x) + sse(x, xend + 1);
          if (e < bs) {
            bs = e;
            bx = x;
          }
        }
        if (bx >= 0) cands.add(SplitCand(bx / w, 'többség', mx.clamp(0.0, 1.0).toDouble()));
      }
    }
  }

  if (cands.isEmpty) return fallback();
  final xs = [for (final c in cands) c.frac]..sort();
  final med = xs[xs.length ~/ 2];
  // a mediánhoz közeli jelöltek átlaga
  final near = [for (final c in cands) if ((c.frac - med).abs() <= 0.03) c.frac];
  final frac = near.reduce((p, q) => p + q) / near.length;
  final strength = cands.fold<double>(0, (t, c) => t + c.strength) / cands.length;
  return SplitResult(frac, 'color', strength, cands: cands, width: origW);
}

/// Előnézethez: a képet legfeljebb [maxWidth] képpont szélesre kicsinyíti (JPEG).
Uint8List downscaleSync(Uint8List bytes) {
  final im = img.decodeImage(bytes);
  if (im == null) return bytes;
  if (im.width <= 1400) return bytes;
  return Uint8List.fromList(
      img.encodeJpg(img.copyResize(im, width: 1400, interpolation: img.Interpolation.average), quality: 92));
}
