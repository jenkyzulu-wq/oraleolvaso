import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'digit_locator.dart';

/// Tanult számjegy-felismerő (sablonillesztés).
///
/// A kivágott számsort számjegyenként egyenlő cellákra vágja, minden cellát fix méretű,
/// kontrasztnormált szürke ujjlenyomattá alakít, és az órához eltárolt, számjeggyel
/// címkézett mintákhoz hasonlítja (normalizált keresztkorreláció, kis eltolás-tűréssel).
/// A mintákat az elfogadott leolvasásokból és a kézi javításokból tanulja.
class DigitMatcher {
  /// Az ujjlenyomat mérete (képpont).
  static const int cw = 20;
  static const int ch = 30;

  /// Legalább ekkora hasonlóság kell egy cella elfogadásához.
  static const double minSim = 0.80;

  /// A legjobb és a második legjobb számjegy hasonlóságának legkisebb különbsége.
  static const double minMargin = 0.04;

  /// Ennél hasonlóbb mintát már nem tárolunk újra (ugyanaz a kinézet).
  static const double dupSim = 0.97;

  /// Számjegyenként legfeljebb ennyi minta marad (a legrégebbi törlődik).
  static const int maxPerDigit = 24;

  /// Ennyi tanult minta alatt még nem olvas a tanult motor (az ML Kit olvas).
  static const int minSamples = 10;

  /// Az ujjlenyomatok eltolás-tűrése: vízszintesen ±1, függőlegesen ±2 képpont.
  static const List<int> _dxs = [-1, 0, 1];
  static const List<int> _dys = [-2, -1, 0, 1, 2];

  /// Két ujjlenyomat hasonlósága: a legjobb Pearson-korreláció az eltolások között (−1..1).
  static double sim(Uint8List a, Uint8List b) {
    var best = -1.0;
    for (final dy in _dys) {
      for (final dx in _dxs) {
        final c = _corr(a, b, dx, dy);
        if (c > best) best = c;
      }
    }
    return best;
  }

  static double _corr(Uint8List a, Uint8List b, int dx, int dy) {
    final x0 = max(0, dx), x1 = min(cw, cw + dx);
    final y0 = max(0, dy), y1 = min(ch, ch + dy);
    final n = (x1 - x0) * (y1 - y0);
    if (n < 100) return -1;
    var sa = 0, sb = 0, saa = 0, sbb = 0, sab = 0;
    for (var y = y0; y < y1; y++) {
      final ra = y * cw, rb = (y - dy) * cw - dx;
      for (var x = x0; x < x1; x++) {
        final va = a[ra + x], vb = b[rb + x];
        sa += va;
        sb += vb;
        saa += va * va;
        sbb += vb * vb;
        sab += va * vb;
      }
    }
    final cov = sab - sa * sb / n;
    final va = saa - sa * sa / n, vb = sbb - sb * sb / n;
    if (va < 1 || vb < 1) return -1;
    return cov / sqrt(va * vb);
  }
}

/// A számsor feldarabolásához szükséges adatok.
class CellArgs {
  final Uint8List bytes;
  final int cells;

  /// Ha igaz, a cellákról nagyobb, színes előnézeti PNG is készül (a tanító képernyőhöz).
  final bool preview;

  /// A talált rács eltolása ennyi dobbal (ha elsőre egy hellyel elcsúszva találta meg).
  final int shift;
  const CellArgs(this.bytes, this.cells, {this.preview = false, this.shift = 0});
}

/// A feldarabolt számsor.
class CellExtract {
  /// Cellánként egy [DigitMatcher.cw] × [DigitMatcher.ch] méretű ujjlenyomat.
  final List<Uint8List> prints;

  /// Cellánként előnézeti PNG (csak [CellArgs.preview] esetén).
  final List<Uint8List> previews;

  /// A talált számlap-sáv a kép képpontjaiban: x0, y0, x1, y1.
  final List<int> band;
  final int width;
  final int height;
  /// Igaz, ha a számjegyeket egyenként sikerült megtalálni (nem a tartalék vágás).
  final bool located;
  const CellExtract(this.prints, this.previews, this.band, this.width, this.height, {this.located = false});
}

/// A számsor cellákra vágása. Először magukat a számjegyeket keresi meg ([locateDigits]);
/// ha ez nem sikerül, a kép szélének színétől eltérő sávot vágja egyenlő részekre.
CellExtract? extractCellsSync(CellArgs a) {
  var src = img.decodeImage(a.bytes);
  if (src == null || a.cells < 1) return null;
  if (src.width > 900) src = img.copyResize(src, width: 900, interpolation: img.Interpolation.average);
  final w = src.width, h = src.height;
  if (w < a.cells * 6 || h < 12) return null;

  final g = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      // a zöld csatorna: a piros tizedes-keret ugyanolyan sötét benne, mint a fekete dob
      g[y * w + x] = src.getPixel(x, y).g.toInt().clamp(0, 255).toInt();
    }
  }

  final grid = locateDigits(g, w, h, a.cells);
  final rects = <(int, int, int, int)>[];
  List<int> band;
  if (grid != null) {
    for (var i = 0; i < a.cells; i++) {
      final (cx, cy, cwid, chei) = grid.cell(i + a.shift);
      rects.add((cx.round(), cy.round(), cwid.round(), chei.round()));
    }
    band = [rects.first.$1, rects.first.$2, rects.last.$1 + rects.last.$3, rects.last.$2 + rects.last.$4];
  } else {
    band = _bandCells(g, w, h, a.cells, rects);
  }

  final prints = <Uint8List>[];
  final previews = <Uint8List>[];
  for (final (rx, ry, rw, rh) in rects) {
    final px = rx.clamp(0, w - 2).toInt();
    final py = ry.clamp(0, h - 2).toInt();
    final cwid = min(max(2, rw), w - px);
    final chei = min(max(2, rh), h - py);
    final crop = img.copyCrop(src, x: px, y: py, width: cwid, height: chei);
    final small = img.copyResize(crop,
        width: DigitMatcher.cw, height: DigitMatcher.ch, interpolation: img.Interpolation.average);
    prints.add(_normalize(small));
    if (a.preview) {
      final big = img.copyResize(crop, width: 40, height: 60, interpolation: img.Interpolation.average);
      previews.add(Uint8List.fromList(img.encodePng(big)));
    }
  }
  return CellExtract(prints, previews, band, w, h, located: grid != null);
}

/// Tartalék vágás: a háttértől eltérő sáv egyenlő részekre osztva. A cellákat a [rects]
/// listába teszi, és a sávot adja vissza.
List<int> _bandCells(Uint8List g, int w, int h, int cells, List<(int, int, int, int)> rects) {
  // a háttér világossága: a kép szélső sávjainak mediánja
  final edge = <int>[];
  final bw = max(1, w ~/ 40), bh = max(1, h ~/ 12);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (x < bw || x >= w - bw || y < bh || y >= h - bh) edge.add(g[y * w + x]);
    }
  }
  edge.sort();
  final bg = edge[edge.length ~/ 2];

  final colFg = List<int>.filled(w, 0);
  final rowFg = List<int>.filled(h, 0);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if ((g[y * w + x] - bg).abs() > 45) {
        colFg[x]++;
        rowFg[y]++;
      }
    }
  }
  int first(List<int> v, int n, double frac) {
    for (var i = 0; i < v.length; i++) {
      if (v[i] > n * frac) return i;
    }
    return 0;
  }

  int last(List<int> v, int n, double frac) {
    for (var i = v.length - 1; i >= 0; i--) {
      if (v[i] > n * frac) return i + 1;
    }
    return v.length;
  }

  var x0 = first(colFg, h, 0.3), x1 = last(colFg, h, 0.3);
  var y0 = first(rowFg, w, 0.3), y1 = last(rowFg, w, 0.3);
  if (x1 - x0 < w * 0.5 || y1 - y0 < h * 0.3) {
    x0 = 0;
    x1 = w;
    y0 = 0;
    y1 = h;
  }
  final bandH = y1 - y0;
  final cellW = (x1 - x0) / cells;
  final padX = (cellW * 0.06).round(), padY = (bandH * 0.03).round();
  for (var i = 0; i < cells; i++) {
    final cx0 = (x0 + i * cellW).round() + padX;
    final cx1 = (x0 + (i + 1) * cellW).round() - padX;
    rects.add((cx0, y0 + padY, cx1 - cx0, y1 - y0 - 2 * padY));
  }
  return [x0, y0, x1, y1];
}

/// A zöld csatorna 2–98%-os kontrasztnyújtással 0..255-re.
Uint8List _normalize(img.Image im) {
  final n = im.width * im.height;
  final v = Uint8List(n);
  var i = 0;
  for (var y = 0; y < im.height; y++) {
    for (var x = 0; x < im.width; x++) {
      v[i++] = im.getPixel(x, y).g.toInt().clamp(0, 255).toInt();
    }
  }
  final sorted = [...v]..sort();
  final lo = sorted[(n * 0.02).floor()], hi = sorted[min(n - 1, (n * 0.98).floor())];
  final span = max(1, hi - lo);
  final out = Uint8List(n);
  for (var k = 0; k < n; k++) {
    out[k] = ((v[k] - lo) * 255 / span).round().clamp(0, 255).toInt();
  }
  return out;
}

/// Egy cella illesztésének eredménye.
class CellMatch {
  /// A legjobb számjegy (0–9), vagy −1, ha nincs minta.
  final int digit;

  /// A legjobb számjegy hasonlósága (−1..1).
  final double sim;

  /// A második legjobb (más) számjegy.
  final int second;
  final double secondSim;

  const CellMatch(this.digit, this.sim, this.second, this.secondSim);

  double get margin => sim - secondSim;

  /// Elég biztos-e a döntés.
  bool get ok => digit >= 0 && sim >= DigitMatcher.minSim && margin >= DigitMatcher.minMargin;
}

/// Az illesztés bemenete (izolátumnak átadható alak).
class MatchArgs {
  final List<Uint8List> prints;
  final List<int> sampleDigits;
  final List<Uint8List> sampleData;
  const MatchArgs(this.prints, this.sampleDigits, this.sampleData);
}

List<CellMatch> matchCellsSync(MatchArgs a) {
  final out = <CellMatch>[];
  for (final p in a.prints) {
    final best = List<double>.filled(10, -2);
    for (var k = 0; k < a.sampleData.length; k++) {
      final d = a.sampleDigits[k];
      if (d < 0 || d > 9) continue;
      final s = DigitMatcher.sim(p, a.sampleData[k]);
      if (s > best[d]) best[d] = s;
    }
    var b1 = -1, b2 = -1;
    for (var d = 0; d < 10; d++) {
      if (best[d] <= -2) continue;
      if (b1 < 0 || best[d] > best[b1]) {
        b2 = b1;
        b1 = d;
      } else if (b2 < 0 || best[d] > best[b2]) {
        b2 = d;
      }
    }
    out.add(CellMatch(b1, b1 < 0 ? -1 : best[b1], b2, b2 < 0 ? -1 : best[b2]));
  }
  return out;
}

/// A tanítás bemenete: a cellák ujjlenyomatai, a címkék és a meglévő minták.
class LearnArgs {
  final List<Uint8List> prints;
  final String labels;
  final List<int> sampleDigits;
  final List<Uint8List> sampleData;
  const LearnArgs(this.prints, this.labels, this.sampleDigits, this.sampleData);
}

/// Mely cellák kerüljenek új mintaként a tárba: azok, amelyekhez a címkével még nincs
/// (közel) azonos kinézetű minta. Visszaadja a cellák indexét.
List<int> learnCellsSync(LearnArgs a) {
  final add = <int>[];
  final extraDigits = <int>[];
  final extraData = <Uint8List>[];
  for (var i = 0; i < a.prints.length && i < a.labels.length; i++) {
    final d = int.tryParse(a.labels[i]);
    if (d == null) continue;
    var best = -2.0;
    for (var k = 0; k < a.sampleData.length; k++) {
      if (a.sampleDigits[k] != d) continue;
      best = max(best, DigitMatcher.sim(a.prints[i], a.sampleData[k]));
    }
    for (var k = 0; k < extraData.length; k++) {
      if (extraDigits[k] != d) continue;
      best = max(best, DigitMatcher.sim(a.prints[i], extraData[k]));
    }
    if (best < DigitMatcher.dupSim) {
      add.add(i);
      extraDigits.add(d);
      extraData.add(a.prints[i]);
    }
  }
  return add;
}
