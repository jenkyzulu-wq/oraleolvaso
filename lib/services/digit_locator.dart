import 'dart:math';
import 'dart:typed_data';

/// A számjegyek helyének megkeresése a kivágott számsoron.
///
/// Nem a számlap széleit keresi, hanem magukat a számjegyeket: helyi küszöböléssel
/// számjegy-szerű foltokat gyűjt, kiválasztja az egy sorban álló, egyforma magasakat,
/// és egyenletes osztású rácsot illeszt rájuk. A rácsból adódik mind a [cells] cella,
/// akkor is, ha néhány dob (pl. a félig átforduló) nem adott ép foltot.
class DigitGrid {
  /// Az első (bal oldali) számjegy közepe, a számjegyek osztása, a sor közepe és a
  /// számjegymagasság, képpontban.
  final double x0, pitch, cy, height;

  /// A sor dőlése (képpont függőleges / képpont vízszintes).
  final double slope;

  /// Hány rácshelyen talált ténylegesen foltot.
  final int matched;
  const DigitGrid(this.x0, this.pitch, this.cy, this.height, this.slope, this.matched);

  /// Az [i]. cella: bal, felső, szélesség, magasság. A cella a számjegymagassághoz mért
  /// (0,9 × 1,35), hogy a számjegy mindig ugyanakkorának látsszon benne.
  (double, double, double, double) cell(int i) {
    final cx = x0 + i * pitch;
    final y = cy + slope * (cx - x0);
    final w = height * 0.9, h = height * 1.35;
    return (cx - w / 2, y - h / 2, w, h);
  }
}

class _Blob {
  final int x0, y0, x1, y1;
  const _Blob(this.x0, this.y0, this.x1, this.y1);
  int get w => x1 - x0 + 1;
  int get h => y1 - y0 + 1;
  double get cx => (x0 + x1 + 1) / 2;
  double get cy => (y0 + y1 + 1) / 2;
}

/// [g] a szürke kép soronként ([w] × [h]). Világos-sötéten és fordítva is keres,
/// és a jobb rácsot adja; null, ha egyik sem meggyőző.
DigitGrid? locateDigits(Uint8List g, int w, int h, int cells) {
  if (cells < 2 || w < cells * 8 || h < 16) return null;
  final integral = Int32List((w + 1) * (h + 1));
  for (var y = 0; y < h; y++) {
    var row = 0;
    for (var x = 0; x < w; x++) {
      row += g[y * w + x];
      integral[(y + 1) * (w + 1) + x + 1] = integral[y * (w + 1) + x + 1] + row;
    }
  }
  DigitGrid? best;
  var bestScore = 0.0;
  for (final light in [true, false]) {
    for (final c in const [28, 16]) {
      final r = _search(_blobs(g, integral, w, h, light, c), w, h, cells);
      if (r != null && r.$2 > bestScore) {
        best = r.$1;
        bestScore = r.$2;
      }
    }
  }
  return best;
}

/// Összefüggő foltok a helyi átlagnál [c]-vel világosabb (vagy sötétebb) pontokból.
List<_Blob> _blobs(Uint8List g, Int32List integral, int w, int h, bool light, int c) {
  final r = max(8, h ~/ 6);
  final mask = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    final ya = max(0, y - r), yb = min(h, y + r + 1);
    for (var x = 0; x < w; x++) {
      final xa = max(0, x - r), xb = min(w, x + r + 1);
      final sum = integral[yb * (w + 1) + xb] -
          integral[ya * (w + 1) + xb] -
          integral[yb * (w + 1) + xa] +
          integral[ya * (w + 1) + xa];
      final diff = g[y * w + x] - sum / ((xb - xa) * (yb - ya));
      if (light ? diff > c : -diff > c) mask[y * w + x] = 1;
    }
  }
  final out = <_Blob>[];
  final stack = <int>[];
  for (var start = 0; start < mask.length; start++) {
    if (mask[start] != 1) continue;
    mask[start] = 2;
    stack.add(start);
    var x0 = w, y0 = h, x1 = 0, y1 = 0, n = 0;
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      final x = i % w, y = i ~/ w;
      n++;
      x0 = min(x0, x);
      x1 = max(x1, x);
      y0 = min(y0, y);
      y1 = max(y1, y);
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final nx = x + dx, ny = y + dy;
          if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
          final j = ny * w + nx;
          if (mask[j] == 1) {
            mask[j] = 2;
            stack.add(j);
          }
        }
      }
    }
    final b = _Blob(x0, y0, x1, y1);
    final aspect = b.w / b.h;
    final fill = n / (b.w * b.h);
    if (b.h >= max(10, h * 0.12) && b.h <= h * 0.85 && aspect >= 0.12 && aspect <= 0.95 && fill >= 0.18 && fill <= 0.92) {
      out.add(b);
    }
  }
  out.sort((a, b) => b.h.compareTo(a.h));
  return out.length > 80 ? out.sublist(0, 80) : out;
}

/// A legjobb egyenletes rács a foltokra, a pontszámával.
(DigitGrid, double)? _search(List<_Blob> blobs, int w, int h, int cells) {
  (DigitGrid, double)? best;
  final need = max(3, (cells * 0.5).ceil());
  for (final seed in blobs) {
    final row = [
      for (final b in blobs)
        if ((b.h - seed.h).abs() <= seed.h * 0.18 && (b.cy - seed.cy).abs() <= seed.h * 0.45) b
    ];
    if (row.length < need) continue;
    final hs = [for (final b in row) b.h]..sort();
    final dh = hs[hs.length ~/ 2].toDouble();
    // az osztás jelöltjei a foltpárok távolságaiból
    final pitches = <double>{};
    for (final a in row) {
      final d = (a.cx - seed.cx).abs();
      for (var m = 1; m < cells; m++) {
        final p = d / m;
        if (p >= dh * 0.62 && p <= dh * 2.6 && p * (cells - 1) < w) pitches.add((p * 2).round() / 2);
      }
    }
    for (final p in pitches) {
      // foltok rácsindexe a kiinduló folthoz képest
      final at = <int, _Blob>{};
      final err = <int, double>{};
      for (final b in row) {
        final k = ((b.cx - seed.cx) / p).round();
        final e = (b.cx - seed.cx - k * p).abs() / p;
        if (e > 0.22) continue;
        if (!err.containsKey(k) || e < err[k]!) {
          at[k] = b;
          err[k] = e;
        }
      }
      if (at.length < need) continue;
      for (var first = -(cells - 1); first <= 0; first++) {
        final ks = [
          for (final k in at.keys)
            if (k >= first && k < first + cells) k
        ];
        if (ks.length < need) continue;
        // a rács két széle ne lógjon ki a képből
        final left = seed.cx + first * p, right = seed.cx + (first + cells - 1) * p;
        if (left < dh * 0.2 || right > w - dh * 0.2) continue;
        // legkisebb négyzetes illesztés: közép = x0 + i * osztás
        var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0, scy = 0.0;
        for (final k in ks) {
          final i = (k - first).toDouble(), x = at[k]!.cx;
          sx += i;
          sy += x;
          sxx += i * i;
          sxy += i * x;
          scy += at[k]!.cy;
        }
        final n = ks.length.toDouble();
        final den = n * sxx - sx * sx;
        if (den.abs() < 1e-9) continue;
        final pitch = (n * sxy - sx * sy) / den;
        final x0 = (sy - pitch * sx) / n;
        var res = 0.0;
        for (final k in ks) {
          res += (at[k]!.cx - x0 - (k - first) * pitch).abs() / pitch;
        }
        res /= n;
        // dőlés: a foltközepek függőleges illesztése
        var vx = 0.0, vy = 0.0, vxx = 0.0, vxy = 0.0;
        for (final k in ks) {
          final x = at[k]!.cx - x0, y = at[k]!.cy;
          vx += x;
          vy += y;
          vxx += x * x;
          vxy += x * y;
        }
        final vden = n * vxx - vx * vx;
        final slope = vden.abs() < 1e-9 ? 0.0 : ((n * vxy - vx * vy) / vden).clamp(-0.08, 0.08).toDouble();
        final cy = (scy - slope * vx) / n;
        // több találat, nagyobb számjegy, pontosabb rács, a kép közepéhez közelebb
        final centred = 1 - ((x0 + pitch * (cells - 1) / 2) / w - 0.5).abs();
        final score = n * n * dh * (1 - 2 * res) * centred;
        if (best == null || score > best.$2) {
          best = (DigitGrid(x0, pitch, cy, dh, slope, ks.length), score);
        }
      }
    }
  }
  return best;
}
