
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../models.dart';
import 'digit_net_reader.dart';
import 'digit_store.dart';

/// A neurális háló betöltése és futtatása (külön szálon).
class DigitNetStore {
  static const String asset = 'assets/models/digit_net.bin';

  /// Ennyi saját minta alatt az alap (gyárilag betanított) háló olvas.
  static const int minAdaptSamples = 5;

  static Uint8List? _weights;
  static final Map<int, (String, Float32List)> _heads = {};

  static Future<Uint8List> _load() async =>
      _weights ??= (await rootBundle.load(asset)).buffer.asUint8List();

  /// Az óra saját mintáin továbbtanított utolsó réteg; csak a minták változásakor számolja újra.
  static Future<Float32List?> _head(int? meterId, Uint8List weights) async {
    if (meterId == null) return null;
    final s = await DigitStore.samples(meterId);
    if (s.length < minAdaptSamples) return null;
    final key = '${s.length}:${s.fold<int>(0, (m, x) => x.id > m ? x.id : m)}';
    final cached = _heads[meterId];
    if (cached != null && cached.$1 == key) return cached.$2;
    final head = await compute(
        adaptSync, AdaptArgs(weights, [for (final x in s) x.data], [for (final x in s) x.digit]));
    _heads[meterId] = (key, head);
    return head;
  }

  /// A jóváhagyott értékhez tartozó, ellenőrzött cellák (null: nem szabad tanulni belőle).
  static Future<List<Uint8List>?> verifiedCells(Uint8List image, List<int> digits) async =>
      compute(verifiedCellsSync, VerifyArgs(await _load(), image, digits));

  /// A kivágott számsor olvasása a [lo]..[hi] mérőállás-tartományon belül.
  static Future<NetReading?> read(Uint8List image, Meter meter, {double? lo, double? hi}) async {
    final weights = await _load();
    var scale = 1;
    for (var i = 0; i < meter.decDigits; i++) {
      scale *= 10;
    }
    return compute(
        readDigitsSync,
        NetArgs(
          weights,
          image,
          meter.intDigits + meter.decDigits,
          head: await _head(meter.id, weights),
          lo: lo == null ? null : (lo * scale - 1e-4).ceil(),
          hi: hi == null ? null : (hi * scale + 1e-4).floor(),
        ));
  }
}
