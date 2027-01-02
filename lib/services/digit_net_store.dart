
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../models.dart';
import 'digit_matcher.dart';
import 'digit_net_reader.dart';
import 'digit_store.dart';
import 'lcd_reader.dart';

/// A neurális háló betöltése és futtatása (külön szálon).
class DigitNetStore {
  static const String asset = 'assets/models/digit_net.bin';

  /// LCD kijelző: hétszegmenses számjegyeken tanított felismerő és számjegykereső háló.
  static const String lcdAsset = 'assets/models/lcd_net.bin';
  static const String lcdDetectorAsset = 'assets/models/lcd_det.bin';

  /// Ennyi saját minta alatt az alap (gyárilag betanított) háló olvas.
  static const int minAdaptSamples = 5;

  static final Map<String, Uint8List> _files = {};
  static final Map<int, (String, Float32List)> _heads = {};

  static Future<Uint8List> _load(String name) async =>
      _files[name] ??= (await rootBundle.load(name)).buffer.asUint8List();

  /// Az óra saját mintáin továbbtanított utolsó réteg; csak a minták változásakor számolja újra.
  static Future<Float32List?> _head(int? meterId, Uint8List weights) async {
    if (meterId == null) return null;
    final s = await DigitStore.samples(meterId);
    if (s.length < minAdaptSamples) return null;
    // a súlyfájl és a minták együtt: kijelzőtípus-váltáskor is újraszámol
    final key = '${identityHashCode(weights)}:${s.length}:${s.fold<int>(0, (m, x) => x.id > m ? x.id : m)}';
    final cached = _heads[meterId];
    if (cached != null && cached.$1 == key) return cached.$2;
    final head = await compute(
        adaptSync, AdaptArgs(weights, [for (final x in s) x.data], [for (final x in s) x.digit]));
    _heads[meterId] = (key, head);
    return head;
  }

  /// A jóváhagyott értékhez tartozó, ellenőrzött cellák (null: nem szabad tanulni belőle).
  static Future<List<Uint8List>?> verifiedCells(Uint8List image, List<int> digits) async =>
      compute(verifiedCellsSync, VerifyArgs(await _load(asset), image, digits));

  /// LCD kijelzőnél a tanításra alkalmas cellák és számjegyeik.
  static Future<(List<Uint8List>, String)?> verifiedLcd(Uint8List image, String digits, int decDigits) async =>
      compute(verifiedLcdSync,
          LcdVerifyArgs(await _load(lcdDetectorAsset), await _load(lcdAsset), image, digits, decDigits));

  /// LCD kijelző számjegycellái (a tanító képernyőhöz és a sablonillesztéshez).
  static Future<CellExtract?> lcdCells(Uint8List image, {bool preview = false}) async =>
      compute(extractLcdSync, LcdCellArgs(await _load(lcdDetectorAsset), image, preview: preview));

  /// A kivágott számsor (LCD-nél akár a teljes fotó) olvasása a [lo]..[hi] mérőállás-tartományon belül.
  static Future<NetReading?> read(Uint8List image, Meter meter, {double? lo, double? hi}) async {
    final weights = await _load(meter.isLcd ? lcdAsset : asset);
    var scale = 1;
    for (var i = 0; i < meter.decDigits; i++) {
      scale *= 10;
    }
    final low = lo == null ? null : (lo * scale - 1e-4).ceil();
    final high = hi == null ? null : (hi * scale + 1e-4).floor();
    if (meter.isLcd) {
      return compute(
          readLcdSync,
          LcdArgs(await _load(lcdDetectorAsset), weights, image, meter.intDigits, meter.decDigits,
              head: await _head(meter.id, weights), lo: low, hi: high));
    }
    return compute(
        readDigitsSync,
        NetArgs(
          weights,
          image,
          meter.intDigits + meter.decDigits,
          head: await _head(meter.id, weights),
          lo: low,
          hi: high,
        ));
  }
}
