import 'dart:typed_data';

import 'digit_matcher.dart';
import 'digit_net.dart';

/// A neurális háló olvasata a kivágott számsorról.
class NetReading {
  /// A tartományban legvalószínűbb számjegyek (egész + tizedes).
  final String digits;

  /// A választott számjegy valószínűsége dobonként.
  final List<double> probs;

  /// Dobonként a legvalószínűbb számjegy, a tartománytól függetlenül.
  final String raw;

  const NetReading(this.digits, this.probs, this.raw);

  /// A leggyengébb dob valószínűsége: ennyire biztos az egész olvasat.
  double get confidence => probs.fold(1.0, (a, b) => b < a ? b : a);
}

class NetArgs {
  final Uint8List weights;
  final Uint8List image;
  final int cells;

  /// Az óra saját mintáin továbbtanított utolsó réteg, ha van.
  final Float32List? head;

  /// Elfogadható tartomány a tizedesvessző nélküli egész számként.
  final int? lo;
  final int? hi;

  const NetArgs(this.weights, this.image, this.cells, {this.head, this.lo, this.hi});
}

/// Ez alatti biztosságnál a rácsot egy dobbal arrébb is megpróbálja.
const double _retryBelow = 0.75;

/// Megkeresi a számjegyeket, és cellánként a hálóval felismeri. Null, ha a számjegyek
/// helye nem található, vagy a tartományba semmi nem eshet.
NetReading? readDigitsSync(NetArgs a) {
  final net = DigitNet.parse(a.weights);

  (bool, NetReading?) attempt(int shift) {
    final ex = extractCellsSync(CellArgs(a.image, a.cells, shift: shift));
    // a tartalék (egyenletes) vágásra a háló nem megbízható
    if (ex == null || !ex.located) return (false, null);
    final probs = [for (final c in ex.prints) net.probabilities(c, a.head)];
    final digits = decodeDigits(probs, lo: a.lo, hi: a.hi);
    final raw = decodeDigits(probs);
    if (digits == null || raw == null) return (true, null);
    final chosen = [for (var i = 0; i < digits.length; i++) probs[i][int.parse(digits[i])]];
    return (true, NetReading(digits, chosen, raw));
  }

  final (located, first) = attempt(0);
  if (!located) return null;
  var best = first;
  if (first == null || first.confidence < _retryBelow) {
    // sötét vagy zavaros képen a rács egy hellyel elcsúszhat: ott jóval biztosabb az olvasat
    final base = first?.confidence ?? 0;
    for (final shift in const [1, -1]) {
      final alt = attempt(shift).$2;
      if (alt != null &&
          alt.confidence >= 0.6 &&
          alt.confidence > base + 0.3 &&
          alt.confidence > (best?.confidence ?? 0)) {
        best = alt;
      }
    }
  }
  return best;
}

class VerifyArgs {
  final Uint8List weights;
  final Uint8List image;

  /// A jóváhagyott számjegyek.
  final List<int> digits;
  const VerifyArgs(this.weights, this.image, this.digits);
}

/// Tanításhoz: a jóváhagyott értékhez illő cellák. Null, ha egyik rácshelyzetben sem egyezik
/// a háló szerint a számjegyek több mint fele, mert akkor hibás mintákat tárolnánk.
List<Uint8List>? verifiedCellsSync(VerifyArgs a) {
  final net = DigitNet.parse(a.weights);
  List<Uint8List>? best;
  var bestScore = 0.0;
  for (final shift in const [0, 1, -1]) {
    final ex = extractCellsSync(CellArgs(a.image, a.digits.length, shift: shift));
    if (ex == null || !ex.located) return null;
    var hits = 0;
    var score = 0.0;
    for (var i = 0; i < a.digits.length; i++) {
      final p = net.probabilities(ex.prints[i]);
      var top = 0;
      for (var d = 1; d < 10; d++) {
        if (p[d] > p[top]) top = d;
      }
      if (top == a.digits[i]) hits++;
      score += p[a.digits[i]];
    }
    if (hits * 2 > a.digits.length && score > bestScore) {
      best = ex.prints;
      bestScore = score;
    }
    // ha elsőre minden egyezik, nincs mit tovább keresni
    if (shift == 0 && hits == a.digits.length) break;
  }
  return best;
}

class AdaptArgs {
  final Uint8List weights;
  final List<Uint8List> cells;
  final List<int> digits;
  const AdaptArgs(this.weights, this.cells, this.digits);
}

Float32List adaptSync(AdaptArgs a) => DigitNet.parse(a.weights).adaptHead(a.cells, a.digits);
