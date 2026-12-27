import 'dart:math';
import 'dart:typed_data';

/// Betanított számjegyfelismerő neurális háló, tiszta Dartban (külső könyvtár nélkül).
///
/// Bemenet: egy 20 × 30 pontos számjegy-cella (lásd [DigitGrid.cell] a digit_locator.dartban).
/// Felépítés: három 3×3-as konvolúció (16, 32, 64 csatorna) ReLU-val és 2×2-es
/// összevonással, 96 elemű rejtett réteg, 10 kimenet. A súlyokat a tools/digitnet
/// szkriptjei tanítják és exportálják (assets/models/digit_net.bin).
///
/// Az utolsó réteg ([head]) az óra saját, elfogadott leolvasásaiból a telefonon is
/// tovább tanítható ([adaptHead]).
class DigitNet {
  static const int cw = 20, ch = 30;
  static const int hidden = 96;
  static const int _magic = 0x54454e44; // 'DNET'

  final Float32List c1w, c1b, c2w, c2b, c3w, c3b, f1w, f1b;

  /// Az utolsó réteg: 10 × [hidden] súly, utána 10 eltolás.
  final Float32List head;

  DigitNet._(this.c1w, this.c1b, this.c2w, this.c2b, this.c3w, this.c3b, this.f1w, this.f1b, this.head);

  factory DigitNet.parse(Uint8List bytes) {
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

    return DigitNet._(take(16 * 9), take(16), take(32 * 16 * 9), take(32), take(64 * 32 * 9), take(64),
        take(hidden * 768), take(hidden), take(10 * hidden + 10));
  }

  /// 3×3-as konvolúció (1 képpontos kerettel), ReLU, majd 2×2-es maximum (felfelé kerekítve).
  static Float32List _block(Float32List x, int ic, int h, int w, Float32List wt, Float32List bias) {
    final oc = bias.length;
    final conv = Float32List(oc * h * w);
    for (var o = 0; o < oc; o++) {
      final base = o * h * w;
      conv.fillRange(base, base + h * w, bias[o]);
      for (var i = 0; i < ic; i++) {
        for (var k = 0; k < 9; k++) {
          final v = wt[(o * ic + i) * 9 + k];
          final dy = k ~/ 3 - 1, dx = k % 3 - 1;
          final y0 = max(0, -dy), y1 = min(h, h - dy);
          final x0 = max(0, -dx), x1 = min(w, w - dx);
          for (var y = y0; y < y1; y++) {
            final out = base + y * w;
            final src = i * h * w + (y + dy) * w + dx;
            for (var xx = x0; xx < x1; xx++) {
              conv[out + xx] += v * x[src + xx];
            }
          }
        }
      }
    }
    final ph = (h + 1) ~/ 2, pw = (w + 1) ~/ 2;
    final pooled = Float32List(oc * ph * pw);
    for (var o = 0; o < oc; o++) {
      for (var y = 0; y < ph; y++) {
        for (var xx = 0; xx < pw; xx++) {
          var m = 0.0; // a ReLU miatt 0 az alsó határ
          for (var yy = 2 * y; yy < min(h, 2 * y + 2); yy++) {
            for (var x2 = 2 * xx; x2 < min(w, 2 * xx + 2); x2++) {
              final v = conv[o * h * w + yy * w + x2];
              if (v > m) m = v;
            }
          }
          pooled[o * ph * pw + y * pw + xx] = m;
        }
      }
    }
    return pooled;
  }

  /// A cella jellemzővektora (a rejtett réteg kimenete).
  Float32List features(Uint8List cell) {
    final x = Float32List(cw * ch);
    for (var i = 0; i < x.length; i++) {
      x[i] = cell[i] / 255 - 0.5;
    }
    final a = _block(x, 1, 30, 20, c1w, c1b); // 16 × 15 × 10
    final b = _block(a, 16, 15, 10, c2w, c2b); // 32 × 8 × 5
    final c = _block(b, 32, 8, 5, c3w, c3b); // 64 × 4 × 3
    final f = Float32List(hidden);
    for (var j = 0; j < hidden; j++) {
      var s = f1b[j];
      final row = j * c.length;
      for (var i = 0; i < c.length; i++) {
        s += f1w[row + i] * c[i];
      }
      f[j] = s > 0 ? s : 0;
    }
    return f;
  }

  /// A tíz számjegy valószínűsége a jellemzőkből.
  static Float64List classify(Float32List f, Float32List head) {
    final z = Float64List(10);
    var top = -double.maxFinite;
    for (var d = 0; d < 10; d++) {
      var s = head[10 * hidden + d].toDouble();
      for (var j = 0; j < hidden; j++) {
        s += head[d * hidden + j] * f[j];
      }
      z[d] = s;
      if (s > top) top = s;
    }
    var sum = 0.0;
    for (var d = 0; d < 10; d++) {
      z[d] = exp(z[d] - top);
      sum += z[d];
    }
    for (var d = 0; d < 10; d++) {
      z[d] /= sum;
    }
    return z;
  }

  Float64List probabilities(Uint8List cell, [Float32List? adapted]) => classify(features(cell), adapted ?? head);

  /// Az utolsó réteg továbbtanítása az óra saját mintáin. Az eredeti súlyoktól csak
  /// annyira távolodik el, amennyire a minták indokolják.
  Float32List adaptHead(List<Uint8List> cells, List<int> digits, {int steps = 120}) {
    final feats = [for (final c in cells) features(c)];
    final w = Float32List.fromList(head);
    if (feats.isEmpty) return w;
    const rate = 0.04, pull = 0.02;
    final grad = Float64List(w.length);
    for (var it = 0; it < steps; it++) {
      grad.fillRange(0, grad.length, 0);
      for (var s = 0; s < feats.length; s++) {
        final p = classify(feats[s], w);
        for (var d = 0; d < 10; d++) {
          final e = p[d] - (digits[s] == d ? 1 : 0);
          if (e.abs() < 1e-4) continue;
          final f = feats[s];
          for (var j = 0; j < hidden; j++) {
            grad[d * hidden + j] += e * f[j];
          }
          grad[10 * hidden + d] += e;
        }
      }
      for (var i = 0; i < w.length; i++) {
        w[i] -= rate * (grad[i] / feats.length + pull * (w[i] - head[i]));
      }
    }
    return w;
  }
}

/// A legvalószínűbb számjegysor, amelynek értéke a [lo]..[hi] tartományba esik (mindkettő
/// a tizedesvessző nélküli egész szám). Null, ha a tartomány üres.
///
/// Balról jobbra halad, és csak azokat az ágakat járja be, amelyek még beleeshetnek a
/// tartományba és jobbak lehetnek az eddigi legjobbnál.
String? decodeDigits(List<Float64List> probs, {int? lo, int? hi}) {
  final n = probs.length;
  if (n == 0 || n > 15) return null;
  final logp = [
    for (final p in probs) [for (var d = 0; d < 10; d++) log(p[d] + 1e-12)]
  ];
  final order = [
    for (final l in logp) List<int>.generate(10, (d) => d)..sort((a, b) => l[b].compareTo(l[a]))
  ];
  // a hátralévő helyeken elérhető legjobb pontszám
  final rest = Float64List(n + 1);
  final size = List<int>.filled(n + 1, 1);
  for (var i = n - 1; i >= 0; i--) {
    rest[i] = rest[i + 1] + logp[i][order[i][0]];
    size[i] = size[i + 1] * 10;
  }
  final low = lo ?? 0, high = hi ?? size[0] - 1;
  if (low > high) return null;
  var best = -double.maxFinite;
  String? out;
  final cur = List<int>.filled(n, 0);
  void walk(int i, int prefix, double score) {
    if (i == n) {
      if (score > best) {
        best = score;
        out = cur.join();
      }
      return;
    }
    for (final d in order[i]) {
      final s = score + logp[i][d];
      if (s + rest[i + 1] <= best) break; // a többi számjegy még rosszabb
      final from = (prefix * 10 + d) * size[i + 1];
      if (from > high || from + size[i + 1] - 1 < low) continue;
      cur[i] = d;
      walk(i + 1, prefix * 10 + d, s);
    }
  }

  walk(0, 0, 0);
  return out;
}
