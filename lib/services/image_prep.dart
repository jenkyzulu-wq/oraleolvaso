import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;


/// A kép egy téglalapja a kép méretéhez viszonyított törtekkel (0..1).
class CropFraction {
  final double x;
  final double y;
  final double w;
  final double h;
  const CropFraction(this.x, this.y, this.w, this.h);
}

class PrepareArgs {
  final Uint8List bytes;
  final CropFraction? crop;
  final int maxSide;

  /// Csak a kivágást kódolja (élő mintavételhez), a teljes képet nem.
  final bool cropOnly;

  /// Megméri a kivágás élességét és fényerejét (élő mintavételhez).
  final bool measure;

  /// Ha > 0, az adatbázisba mentendő kisebb képet is elkészíti (a hosszabb oldal ennyi képpont).
  final int storeSide;
  const PrepareArgs(this.bytes, this.crop, this.maxSide,
      {this.cropOnly = false, this.measure = false, this.storeSide = 0});
}

class PreparedImages {
  final Uint8List full;
  final Uint8List? crop;

  /// Az adatbázisba mentendő, lekicsinyített kép (a számsor, vagy ha nincs kivágás, a teljes kép).
  final Uint8List? stored;

  /// A kivágás élessége (a Laplace-szűrő varianciája, kontrasztnyújtás után; minél nagyobb, annál élesebb).
  final double? sharpness;

  /// A kivágás átlagos fényereje (0..255).
  final double? brightness;
  const PreparedImages(this.full, this.crop, {this.stored, this.sharpness, this.brightness});
}

/// Élesség és fényerő mérése: a kép szürkeárnyalatos, legfeljebb 320 px széles változatán,
/// 2-98%-os kontrasztnyújtás után a Laplace-szűrő varianciája. A kontrasztnyújtás miatt a
/// halvány, de éles számsor sem esik ki.
({double sharp, double bright}) measureSharpness(img.Image src) {
  var im = src;
  if (im.width > 320) im = img.copyResize(im, width: 320, interpolation: img.Interpolation.average);
  final w = im.width, h = im.height;
  if (w < 3 || h < 3) return (sharp: 0, bright: 0);
  final lum = Uint8List(w * h);
  final hist = List<int>.filled(256, 0);
  var sum = 0.0;
  var i = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final px = im.getPixel(x, y);
      final v = (0.299 * px.r + 0.587 * px.g + 0.114 * px.b).round().clamp(0, 255).toInt();
      lum[i++] = v;
      hist[v]++;
      sum += v;
    }
  }
  final total = w * h;
  var lo = 0, acc = 0;
  while (lo < 255 && acc + hist[lo] < total * 0.02) {
    acc += hist[lo];
    lo++;
  }
  var hi = 255;
  acc = 0;
  while (hi > 0 && acc + hist[hi] < total * 0.02) {
    acc += hist[hi];
    hi--;
  }
  if (hi - lo < 10) hi = lo + 10;
  final scale = 255.0 / (hi - lo);
  double s(int idx) => ((lum[idx] - lo) * scale).clamp(0.0, 255.0).toDouble();
  var n = 0;
  var mean = 0.0, m2 = 0.0;
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final c = y * w + x;
      final l = 4 * s(c) - s(c - 1) - s(c + 1) - s(c - w) - s(c + w);
      n++;
      final d = l - mean;
      mean += d / n;
      m2 += d * (l - mean);
    }
  }
  return (sharp: n > 1 ? m2 / (n - 1) : 0, bright: sum / total);
}

/// Top-level függvény, hogy `compute` isolate-ban futhasson: kiegyenesíti az
/// EXIF-elforgatást, szükség esetén kicsinyíti a képet, és kivágja a keretet.
PreparedImages? prepareImagesSync(PrepareArgs a) {
  final decoded = img.decodeImage(a.bytes);
  if (decoded == null) return null;
  // az eredeti felbontású kép: a kivágás ebből készül, hogy a számjegyek a lehető
  // legtöbb képpontot kapják (a kicsinyítés csak a teljes képet érinti)
  final orig = img.bakeOrientation(decoded);

  img.Image shrink(img.Image src, int side) {
    final longest = max(src.width, src.height);
    if (longest <= side) return src;
    return src.width >= src.height
        ? img.copyResize(src, width: side, interpolation: img.Interpolation.average)
        : img.copyResize(src, height: side, interpolation: img.Interpolation.average);
  }

  final full = a.cropOnly
      ? Uint8List(0)
      : Uint8List.fromList(img.encodeJpg(shrink(orig, a.maxSide), quality: 90));

  Uint8List? cropBytes;
  Uint8List? stored;
  double? sharp, bright;
  final c = a.crop;
  if (c != null) {
    final x = (c.x * orig.width).round().clamp(0, orig.width - 1).toInt();
    final y = (c.y * orig.height).round().clamp(0, orig.height - 1).toInt();
    final w = (c.w * orig.width).round().clamp(1, orig.width - x).toInt();
    final h = (c.h * orig.height).round().clamp(1, orig.height - y).toInt();
    final cropped = img.copyCrop(orig, x: x, y: y, width: w, height: h);
    // a felismerésnek szánt kivágás: teljes felbontásban, de legfeljebb 2400 képpont
    final forOcr = shrink(cropped, 2400);
    cropBytes = Uint8List.fromList(img.encodeJpg(forOcr, quality: 92));
    if (a.storeSide > 0 && !a.cropOnly) {
      stored = Uint8List.fromList(img.encodeJpg(shrink(cropped, a.storeSide), quality: 85));
    }
    if (a.measure) {
      final m = measureSharpness(forOcr);
      sharp = m.sharp;
      bright = m.bright;
    }
  } else if (a.storeSide > 0 && !a.cropOnly) {
    stored = Uint8List.fromList(img.encodeJpg(shrink(orig, a.storeSide), quality: 85));
  }
  return PreparedImages(full, cropBytes, stored: stored, sharpness: sharp, brightness: bright);
}

/// Offline felismerést segítő képváltozatok a kivágott számsorból (isolate-ban fut):
/// szürkeárnyalat, illetve a zöld és a piros csatorna, mindegyik automatikus
/// kontrasztnyújtással. A zöld csatorna invertált változata a piros hátteres, fehér
/// számjegyeket adja sötét-világos formában. (A beállítható lánc a pipeline.dart-ban van.)
List<Uint8List> enhanceVariantsSync(Uint8List bytes) {
  var im = img.decodeImage(bytes);
  if (im == null) return const [];
  if (im.height < 160) {
    im = img.copyResize(im, height: 160, interpolation: img.Interpolation.cubic);
  }
  final w = im.width;
  final h = im.height;
  final lum = Uint8List(w * h);
  final g = Uint8List(w * h);
  final r = Uint8List(w * h);
  var i = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final px = im.getPixel(x, y);
      final pr = px.r.toInt();
      final pg = px.g.toInt();
      final pb = px.b.toInt();
      r[i] = pr;
      g[i] = pg;
      lum[i] = (0.299 * pr + 0.587 * pg + 0.114 * pb).round();
      i++;
    }
  }

  Uint8List encode(Uint8List ch, {bool invert = false}) {
    final hist = List<int>.filled(256, 0);
    for (final v in ch) {
      hist[v]++;
    }
    final total = ch.length;
    var lo = 0;
    var acc = 0;
    while (lo < 255 && acc + hist[lo] < total * 0.02) {
      acc += hist[lo];
      lo++;
    }
    var hi = 255;
    acc = 0;
    while (hi > 0 && acc + hist[hi] < total * 0.02) {
      acc += hist[hi];
      hi--;
    }
    if (hi - lo < 20) {
      lo = 0;
      hi = 255;
    }
    final scale = 255.0 / (hi - lo);
    final out = img.Image(width: w, height: h);
    var k = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var v = ((ch[k++] - lo) * scale).round().clamp(0, 255).toInt();
        if (invert) v = 255 - v;
        out.setPixelRgb(x, y, v, v, v);
      }
    }
    return Uint8List.fromList(img.encodeJpg(out, quality: 92));
  }

  return [encode(lum), encode(g), encode(g, invert: true), encode(r)];
}

class ImagePrep {
  /// A kivágott számsor képjavított változatai (lásd [enhanceVariantsSync]).
  static Future<List<Uint8List>> enhancedVariants(String path) async {
    final bytes = await File(path).readAsBytes();
    return compute(enhanceVariantsSync, bytes);
  }

  static Future<PreparedImages?> prepare(String path,
      {CropFraction? crop, bool cropOnly = false, bool measure = false, int storeSide = 0}) async {
    final bytes = await File(path).readAsBytes();
    return compute(
        prepareImagesSync,
        PrepareArgs(bytes, crop, 2048,
            cropOnly: cropOnly, measure: measure, storeSide: storeSide));
  }
}
