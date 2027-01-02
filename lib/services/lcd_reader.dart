import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'digit_matcher.dart';
import 'digit_net.dart';
import 'digit_net_reader.dart';

/// Hétszegmenses (LCD) kijelző olvasása két betanított hálóval, tiszta Dartban.
///
/// 1. [LcdDetector]: megkeresi a képen a számjegyek közepét és méretét. Nem küszöbölésre
///    épül, ezért a sötét keret, a csillanás és a ház feliratai nem zavarják meg.
/// 2. A talált számjegyek közül kiválasztja a nagy számsort (a kis regiszterjel és a
///    mértékegység kimarad), és az osztás alapján pótolja a kimaradt helyeket.
/// 3. Minden számjegyet egy 20 × 30 pontos cellába vág, és a [DigitNet] felépítésű,
///    hétszegmenses számjegyeken tanított háló olvassa fel.
///
/// A hálók tanítása: tools/lcdnet. A fájl nem függ a Fluttertől, így külön is próbálható.

/// Egy megtalált számjegy a kép képpontjaiban (középpont, szélesség, magasság).
class LcdBox {
  final double x, y, w, h;

  /// A keresőháló bizonyossága; 0, ha a helyet csak az osztás alapján vettük fel.
  final double p;
  const LcdBox(this.x, this.y, this.w, this.h, this.p);
}

class _Layer {
  final Float32List w, b;
  final int ic, oc, dil;
  final bool pool;
  const _Layer(this.w, this.b, this.ic, this.oc, this.dil, this.pool);
}

/// Számjegykereső háló (a tools/lcdnet/det_model.py párja).
class LcdDetector {
  static const int _magic = 0x4444434c; // 'LCDD'
  static const List<(int, int, int, bool)> _shape = [
    (1, 8, 1, true),
    (8, 16, 1, true),
    (16, 32, 1, false),
    (32, 32, 2, false),
    (32, 32, 4, false),
    (32, 32, 1, false),
  ];

  final List<_Layer> _layers;
  final Float32List _outW, _outB;

  LcdDetector._(this._layers, this._outW, this._outB);

  factory LcdDetector.parse(Uint8List bytes) {
    final d = ByteData.sublistView(bytes);
    if (bytes.length < 8 || d.getUint32(0, Endian.little) != _magic || d.getUint32(4, Endian.little) != 1) {
      throw const FormatException('ismeretlen hálófájl');
    }
    var o = 8;
    Float32List take(int n) {
      final out = Float32List(n);
      for (var i = 0; i < n; i++) {
        out[i] = d.getFloat32(o, Endian.little);
        o += 4;
      }
      return out;
    }

    final layers = [
      for (final (ic, oc, dil, pool) in _shape) _Layer(take(oc * ic * 9), take(oc), ic, oc, dil, pool)
    ];
    return LcdDetector._(layers, take(5 * 32), take(5));
  }

  /// 3×3-as konvolúció (adott ritkítással, nullás kerettel) és ReLU.
  static Float32List _conv(Float32List x, int h, int w, _Layer l) {
    final d = l.dil, pw = w + 2 * d, ph = h + 2 * d;
    final pad = Float32List(l.ic * ph * pw);
    for (var c = 0; c < l.ic; c++) {
      for (var y = 0; y < h; y++) {
        final from = c * h * w + y * w;
        pad.setRange(c * ph * pw + (y + d) * pw + d, c * ph * pw + (y + d) * pw + d + w, x, from);
      }
    }
    final out = Float32List(l.oc * h * w);
    for (var o = 0; o < l.oc; o++) {
      final base = o * h * w;
      out.fillRange(base, base + h * w, l.b[o]);
      for (var i = 0; i < l.ic; i++) {
        final k = (o * l.ic + i) * 9;
        final w0 = l.w[k], w1 = l.w[k + 1], w2 = l.w[k + 2];
        final w3 = l.w[k + 3], w4 = l.w[k + 4], w5 = l.w[k + 5];
        final w6 = l.w[k + 6], w7 = l.w[k + 7], w8 = l.w[k + 8];
        for (var y = 0; y < h; y++) {
          var r0 = i * ph * pw + y * pw;
          var r1 = r0 + d * pw;
          var r2 = r1 + d * pw;
          var t = base + y * w;
          for (var xx = 0; xx < w; xx++) {
            out[t] += w0 * pad[r0] +
                w1 * pad[r0 + d] +
                w2 * pad[r0 + 2 * d] +
                w3 * pad[r1] +
                w4 * pad[r1 + d] +
                w5 * pad[r1 + 2 * d] +
                w6 * pad[r2] +
                w7 * pad[r2 + d] +
                w8 * pad[r2 + 2 * d];
            t++;
            r0++;
            r1++;
            r2++;
          }
        }
      }
      for (var t = base; t < base + h * w; t++) {
        if (out[t] < 0) out[t] = 0;
      }
    }
    return out;
  }

  static Float32List _pool(Float32List x, int c, int h, int w) {
    final ph = h ~/ 2, pw = w ~/ 2;
    final out = Float32List(c * ph * pw);
    for (var o = 0; o < c; o++) {
      for (var y = 0; y < ph; y++) {
        var s = o * h * w + 2 * y * w;
        var t = o * ph * pw + y * pw;
        for (var xx = 0; xx < pw; xx++) {
          var m = x[s];
          if (x[s + 1] > m) m = x[s + 1];
          if (x[s + w] > m) m = x[s + w];
          if (x[s + w + 1] > m) m = x[s + w + 1];
          out[t++] = m;
          s += 2;
        }
      }
    }
    return out;
  }

  /// A számjegyek a [input] képen (sorfolytonos, -0,5..0,5; az oldalak 4-gyel oszthatók).
  /// A visszaadott dobozok a bemeneti kép képpontjaiban értendők.
  List<LcdBox> detect(Float32List input, int width, int height, {double minP = 0.08}) {
    var x = input;
    var h = height, w = width;
    for (final l in _layers) {
      x = _conv(x, h, w, l);
      if (l.pool) {
        x = _pool(x, l.oc, h, w);
        h ~/= 2;
        w ~/= 2;
      }
    }
    final n = h * w;
    double out(int c, int i) {
      var s = _outB[c].toDouble();
      for (var k = 0; k < 32; k++) {
        s += _outW[c * 32 + k] * x[k * n + i];
      }
      return s;
    }

    final heat = Float64List(n);
    for (var i = 0; i < n; i++) {
      heat[i] = 1 / (1 + exp(-out(0, i)));
    }
    final found = <LcdBox>[];
    for (var y = 0; y < h; y++) {
      for (var xx = 0; xx < w; xx++) {
        final i = y * w + xx, p = heat[i];
        if (p < minP) continue;
        var peak = true;
        for (var dy = -1; dy <= 1 && peak; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            final yy = y + dy, x2 = xx + dx;
            if (yy >= 0 && yy < h && x2 >= 0 && x2 < w && heat[yy * w + x2] > p) {
              peak = false;
              break;
            }
          }
        }
        if (!peak) continue;
        found.add(LcdBox(
          (xx + 0.5 + out(1, i).clamp(-1.5, 1.5)) * 4,
          (y + 0.5 + out(2, i).clamp(-1.5, 1.5)) * 4,
          20 * exp(out(4, i).clamp(-2.0, 2.5)),
          32 * exp(out(3, i).clamp(-2.0, 2.5)),
          p,
        ));
      }
    }
    return found;
  }
}

/// Szürke kép összegtáblával: tetszőleges (törtszámú határú) téglalap átlaga gyorsan.
class _Gray {
  final int w, h;
  final Float64List sum; // (w+1) × (h+1)
  _Gray(this.w, this.h, this.sum);

  factory _Gray.of(img.Image src) {
    final w = src.width, h = src.height;
    final sum = Float64List((w + 1) * (h + 1));
    for (var y = 0; y < h; y++) {
      var row = 0.0;
      for (var x = 0; x < w; x++) {
        final p = src.getPixel(x, y);
        row += 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
        sum[(y + 1) * (w + 1) + x + 1] = sum[y * (w + 1) + x + 1] + row;
      }
    }
    return _Gray(w, h, sum);
  }

  double _at(double x, double y) {
    final xi = min(x.floor(), w - 1), yi = min(y.floor(), h - 1);
    final fx = x - xi, fy = y - yi, s = w + 1;
    final a = sum[yi * s + xi], b = sum[yi * s + xi + 1];
    final c = sum[(yi + 1) * s + xi], d = sum[(yi + 1) * s + xi + 1];
    return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy;
  }

  /// A [x0, y0]–[x1, y1] téglalap [tw] × [th] méretre átlagolva. A képen kívüli rész
  /// a legközelebbi szélső képpontok értékét kapja.
  Float32List area(double x0, double y0, double x1, double y1, int tw, int th) {
    final out = Float32List(tw * th);
    final sx = (x1 - x0) / tw, sy = (y1 - y0) / th;
    for (var j = 0; j < th; j++) {
      var a = (y0 + j * sy).clamp(0.0, h - 1.0), b = (y0 + (j + 1) * sy).clamp(0.0, h.toDouble());
      if (b - a < 0.01) b = a + 1;
      for (var i = 0; i < tw; i++) {
        var l = (x0 + i * sx).clamp(0.0, w - 1.0), r = (x0 + (i + 1) * sx).clamp(0.0, w.toDouble());
        if (r - l < 0.01) r = l + 1;
        out[j * tw + i] = (_at(r, b) - _at(l, b) - _at(r, a) + _at(l, a)) / ((r - l) * (b - a));
      }
    }
    return out;
  }
}

/// A megtalált számsor: dobozok balról jobbra, és a hozzájuk kivágott cellák.
class LcdRow {
  final List<LcdBox> boxes;
  final List<Uint8List> cells;
  const LcdRow(this.boxes, this.cells);
}

class LcdArgs {
  final Uint8List detector;
  final Uint8List weights;
  final Uint8List image;
  final int intDigits;
  final int decDigits;
  final Float32List? head;

  /// Elfogadható tartomány a tizedesvessző nélküli egész számként.
  final int? lo;
  final int? hi;

  const LcdArgs(this.detector, this.weights, this.image, this.intDigits, this.decDigits,
      {this.head, this.lo, this.hi});
}

class LcdReader {
  /// A kereséshez használt képszélességek: az első a kivágott kijelzőhöz, a második a
  /// teljes fotóhoz (ahol a számjegyek kicsik).
  static const List<int> _widths = [320, 640];
  static const double _seed = 0.3;
  static const double _extend = 0.22;

  static img.Image? _decode(Uint8List bytes) {
    var src = img.decodeImage(bytes);
    if (src == null) return null;
    src = img.bakeOrientation(src);
    if (src.width > 1600) src = img.copyResize(src, width: 1600, interpolation: img.Interpolation.average);
    return src;
  }

  /// A nagy számsor a kép [netWidth] szélességű kicsinyítésén keresve, vagy null.
  static List<LcdBox>? _findRow(LcdDetector det, _Gray g, int netWidth) {
    final scale = g.w / netWidth;
    final th = max(8, (g.h / scale).round());
    final small = g.area(0, 0, g.w.toDouble(), th * scale, netWidth, th);
    // nagyon sötét vagy fakó képen kontrasztnyújtás
    final sorted = Float32List.fromList(small)..sort();
    final lo = sorted[sorted.length ~/ 100], hi = sorted[sorted.length * 99 ~/ 100];
    final stretch = hi - lo < 120;
    final w = netWidth, h = (th + 3) & ~3;
    final input = Float32List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var v = small[min(y, th - 1) * netWidth + x].toDouble();
        if (stretch) v = 30 + (v - lo) * 190 / max(8, hi - lo);
        input[y * w + x] = v.clamp(0, 255) / 255 - 0.5;
      }
    }
    final all = [
      for (final b in det.detect(input, w, h)) LcdBox(b.x * scale, b.y * scale, b.w * scale, b.h * scale, b.p)
    ];
    return buildRow(all);
  }

  static double _median(List<double> v) {
    final s = [...v]..sort();
    return s.length.isOdd ? s[s.length ~/ 2] : (s[s.length ~/ 2 - 1] + s[s.length ~/ 2]) / 2;
  }

  /// A találatokból a legjelentősebb sor, az osztás szerinti hézagok pótlásával.
  static List<LcdBox>? buildRow(List<LcdBox> all) {
    final strong = [for (final b in all) if (b.p >= _seed) b]..sort((a, b) => b.p.compareTo(a.p));
    List<LcdBox>? best;
    var bestScore = 0.0;
    for (final s in strong) {
      final row = <LcdBox>[s];
      for (final q in strong) {
        if (identical(q, s)) continue;
        final r = q.h / s.h;
        if (r < 0.72 || r > 1.3) continue;
        if ((q.y - s.y).abs() > 0.2 * s.h + 0.17 * (q.x - s.x).abs()) continue;
        if (row.any((o) => (o.x - q.x).abs() < 0.6 * s.w)) continue; // ugyanaz a számjegy
        row.add(q);
      }
      final hm = _median([for (final b in row) b.h]);
      final score = row.fold<double>(0, (a, b) => a + b.p) * hm * hm;
      if (score > bestScore) {
        bestScore = score;
        best = row;
      }
    }
    if (best == null || best.length < 2) return null;
    best.sort((a, b) => a.x.compareTo(b.x));
    final wm = _median([for (final b in best) b.w]);
    final hm = _median([for (final b in best) b.h]);

    // osztásköz: a szomszédos távolságok alsó negyede
    final gaps = [for (var i = 1; i < best.length; i++) best[i].x - best[i - 1].x]..sort();
    final base = max(gaps[(gaps.length - 1) ~/ 4], 0.9 * wm);
    var sum = 0.0;
    var count = 0;
    for (final g in gaps) {
      final k = max(1, (g / base).round());
      sum += g;
      count += k;
    }
    final pitch = sum / count;

    // egymástól túl távoli részek: a hosszabbik marad
    final parts = <List<LcdBox>>[
      [best.first]
    ];
    for (var i = 1; i < best.length; i++) {
      final a = parts.last.last, b = best[i];
      final k = max(1, ((b.x - a.x) / pitch).round());
      final between = <LcdBox>[];
      var unseen = 0;
      for (var j = 1; j < k && k <= 3; j++) {
        final t = j / k;
        final gx = a.x + (b.x - a.x) * t, gy = a.y + (b.y - a.y) * t;
        final q = _weakNear(all, gx, gy, pitch, hm);
        if (q == null) unseen++;
        between.add(q ?? LcdBox(gx, gy, wm, hm, 0));
      }
      // egy kimaradt jegy pótolható; nagyobb, üres hézag után nem ugyanaz a sor folytatódik
      if (k > 3 || (k > 2 && unseen > 0)) {
        parts.add([b]);
        continue;
      }
      parts.last
        ..addAll(between)
        ..add(b);
    }
    final row = parts.reduce((a, b) => b.length > a.length ? b : a);

    // a sor végein a gyenge találatok (pl. csillanásban lévő számjegy)
    final slope = row.length > 1 ? (row.last.y - row.first.y) / (row.last.x - row.first.x) : 0.0;
    for (final dir in const [-1, 1]) {
      for (var i = 0; i < 4; i++) {
        final end = dir < 0 ? row.first : row.last;
        final q = _weakNear(all, end.x + dir * pitch, end.y + dir * pitch * slope, pitch, hm);
        // a sor végén szigorúbb: a kijelző kerete ne számítson számjegynek
        if (q == null || q.p < _extend) break;
        dir < 0 ? row.insert(0, q) : row.add(q);
      }
    }
    return row;
  }

  static LcdBox? _weakNear(List<LcdBox> all, double x, double y, double pitch, double hm) {
    LcdBox? best;
    for (final q in all) {
      if ((q.x - x).abs() > 0.3 * pitch || (q.y - y).abs() > 0.2 * hm) continue;
      if (q.h / hm < 0.72 || q.h / hm > 1.3) continue;
      if (best == null || q.p > best.p) best = q;
    }
    return best;
  }

  /// A számjegy 20 × 30 pontos cellája (a tools/lcdnet/gen_cell.py párja).
  static Uint8List _cell(_Gray g, LcdBox b, double w, double h) {
    final a = g.area(b.x - 0.62 * w, b.y - 0.6 * h, b.x + 0.62 * w, b.y + 0.6 * h, DigitMatcher.cw, DigitMatcher.ch);
    final v = [for (final x in a) x.round().clamp(0, 255).toInt()];
    final sorted = [...v]..sort();
    final n = v.length;
    final lo = sorted[(n * 0.02).floor()], hi = sorted[min(n - 1, (n * 0.98).floor())];
    final span = max(1, hi - lo);
    return Uint8List.fromList([for (final x in v) ((x - lo) * 255 / span).round().clamp(0, 255).toInt()]);
  }

  static LcdRow _cut(_Gray g, List<LcdBox> row) {
    final wm = _median([for (final b in row) if (b.p > 0) b.w]);
    final hm = _median([for (final b in row) if (b.p > 0) b.h]);
    return LcdRow(row, [
      for (final b in row)
        // a sor mérete megbízhatóbb az egyedinél, kivéve a láthatóan kisebb (tizedes) jegyeket
        _cell(g, b, (b.w / wm - 1).abs() < 0.12 ? wm : b.w, (b.h / hm - 1).abs() < 0.1 ? hm : b.h)
    ]);
  }

  /// A számsor cellái, vagy null, ha nem található legalább három számjegy.
  static LcdRow? cells(Uint8List detector, Uint8List image) {
    final src = _decode(image);
    if (src == null || src.width < 40 || src.height < 16) return null;
    final g = _Gray.of(src);
    final det = LcdDetector.parse(detector);
    List<LcdBox>? row;
    for (final w in _widths) {
      final r = _findRow(det, g, w);
      if (r != null && (row == null || r.length > row.length)) row = r;
      if (row != null && row.length >= 4) break;
    }
    if (row == null || row.length < 3) return null;
    return _cut(g, row);
  }

  static NetReading? readSync(LcdArgs a) {
    final row = cells(a.detector, a.image);
    if (row == null) return null;
    final net = DigitNet.parse(a.weights);
    return fromProbs([for (final c in row.cells) net.probabilities(c, a.head)], [for (final b in row.boxes) b.p],
        a.intDigits, a.decDigits,
        lo: a.lo, hi: a.hi);
  }

  /// A cellák valószínűségeiből a mérőállás. A kijelző kevesebb jegyet is mutathat a
  /// beállítottnál (ilyenkor a vezető helyek nullák), és elhagyhatja a tizedeseket is:
  /// mindkét elrendezést megnézi, és a tartományba illőt választja.
  static NetReading? fromProbs(List<Float64List> probs, List<double> found, int intDigits, int decDigits,
      {int? lo, int? hi}) {
    final total = intDigits + decDigits;
    var p = probs;
    var f = found;
    final raw = decodeDigits(p);
    if (raw == null) return null;
    // több számjegy a beállítottnál: a fölös vezető nullák elhagyhatók
    var extra = 0;
    while (p.length - extra > total && raw[extra] == '0') {
      extra++;
    }
    if (p.length - extra > total) return null;
    p = p.sublist(extra);
    f = f.sublist(extra);
    final seen = raw.substring(extra);

    String? best;
    List<double> chosen = const [];
    var bestScore = -double.maxFinite;
    final shifts = [0, if (decDigits > 0 && p.length <= intDigits) decDigits];
    for (final shift in shifts) {
      var unit = 1;
      for (var i = 0; i < shift; i++) {
        unit *= 10;
      }
      final d = decodeDigits(p,
          lo: lo == null ? null : (lo / unit).ceil(), hi: hi == null ? null : (hi / unit).floor());
      if (d == null) continue;
      final c = [for (var i = 0; i < d.length; i++) p[i][int.parse(d[i])]];
      final score = c.fold<double>(0, (s, x) => s + log(x + 1e-12));
      if (score > bestScore) {
        bestScore = score;
        chosen = c;
        best = (d + '0' * shift).padLeft(total, '0');
      }
    }
    if (best == null) return null;
    // pótolt hely (a keresőháló ott nem látott számjegyet): az olvasat kevésbé biztos
    if (f.any((x) => x == 0)) chosen = [for (final c in chosen) c * 0.8];
    return NetReading(best, chosen, seen);
  }

  /// Tanításhoz: a cellák és a jóváhagyott értékből a hozzájuk tartozó számjegyek. Null,
  /// ha a háló szerint a számjegyeknek több mint fele nem egyezik (rossz minta lenne).
  static (List<Uint8List>, String)? verified(Uint8List detector, Uint8List weights, Uint8List image, String digits,
      int decDigits) {
    final row = cells(detector, image);
    if (row == null) return null;
    final net = DigitNet.parse(weights);
    final probs = [for (final c in row.cells) net.probabilities(c)];
    final n = row.cells.length;
    final options = <String>[
      if (n >= digits.length) digits.padLeft(n, '0'),
      if (n < digits.length) digits.substring(digits.length - n),
      if (decDigits > 0 && n <= digits.length - decDigits)
        digits.substring(digits.length - decDigits - n, digits.length - decDigits),
    ];
    String? labels;
    var bestHits = 0;
    for (final o in options) {
      var hits = 0;
      for (var i = 0; i < n; i++) {
        var top = 0;
        for (var d = 1; d < 10; d++) {
          if (probs[i][d] > probs[i][top]) top = d;
        }
        if (top == int.parse(o[i])) hits++;
      }
      if (hits > bestHits) {
        bestHits = hits;
        labels = o;
      }
    }
    if (labels == null || bestHits * 2 <= n) return null;
    return (row.cells, labels);
  }

  /// A tanító képernyőhöz: cellák előnézeti képpel.
  static CellExtract? extract(Uint8List detector, Uint8List image, {bool preview = false}) {
    final row = cells(detector, image);
    final src = row == null ? null : _decode(image);
    if (row == null || src == null) return null;
    final previews = <Uint8List>[];
    if (preview) {
      for (final b in row.boxes) {
        final x = (b.x - 0.62 * b.w).round().clamp(0, src.width - 2).toInt();
        final y = (b.y - 0.6 * b.h).round().clamp(0, src.height - 2).toInt();
        final crop = img.copyCrop(src,
            x: x,
            y: y,
            width: max(2, min((1.24 * b.w).round(), src.width - x)),
            height: max(2, min((1.2 * b.h).round(), src.height - y)));
        previews.add(Uint8List.fromList(
            img.encodePng(img.copyResize(crop, width: 40, height: 60, interpolation: img.Interpolation.average))));
      }
    }
    final f = row.boxes.first, l = row.boxes.last;
    final band = [
      (f.x - f.w / 2).round(),
      (f.y - f.h / 2).round(),
      (l.x + l.w / 2).round(),
      (l.y + l.h / 2).round()
    ];
    return CellExtract(row.cells, previews, band, src.width, src.height, located: true);
  }
}

NetReading? readLcdSync(LcdArgs a) => LcdReader.readSync(a);

class LcdVerifyArgs {
  final Uint8List detector;
  final Uint8List weights;
  final Uint8List image;

  /// A jóváhagyott érték számjegyei (egész + tizedes).
  final String digits;
  final int decDigits;
  const LcdVerifyArgs(this.detector, this.weights, this.image, this.digits, this.decDigits);
}

(List<Uint8List>, String)? verifiedLcdSync(LcdVerifyArgs a) =>
    LcdReader.verified(a.detector, a.weights, a.image, a.digits, a.decDigits);

class LcdCellArgs {
  final Uint8List detector;
  final Uint8List image;
  final bool preview;
  const LcdCellArgs(this.detector, this.image, {this.preview = false});
}

CellExtract? extractLcdSync(LcdCellArgs a) => LcdReader.extract(a.detector, a.image, preview: a.preview);
