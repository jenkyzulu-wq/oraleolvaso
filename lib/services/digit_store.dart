import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../db.dart';
import '../models.dart';
import 'digit_matcher.dart';
import 'digit_net_store.dart';

/// Egy tárolt számjegy-minta.
class DigitSample {
  final int id;
  final int digit;
  final Uint8List data;
  const DigitSample(this.id, this.digit, this.data);
}

/// A tanult számjegy-minták tára (órónként), memória-gyorsítótárral.
class DigitStore {
  static final Map<int, List<DigitSample>> _cache = {};

  /// A minta formátumának jele. A jel nélküli (a régi cellavágással készült) minták
  /// félrevezetnék az illesztést, ezért betöltéskor törlődnek.
  static const String _tag = '2:';

  static Future<List<DigitSample>> samples(int meterId) async {
    final c = _cache[meterId];
    if (c != null) return c;
    final rows = await Db.instance.digitSamples(meterId);
    final out = <DigitSample>[];
    for (final r in rows) {
      try {
        final text = r['data'] as String;
        if (!text.startsWith(_tag)) {
          await Db.instance.deleteDigitSample(r['id'] as int);
          continue;
        }
        final data = base64Decode(text.substring(_tag.length));
        if (data.length == DigitMatcher.cw * DigitMatcher.ch) {
          out.add(DigitSample(r['id'] as int, (r['digit'] as num).toInt(), Uint8List.fromList(data)));
        }
      } catch (_) {}
    }
    return _cache[meterId] = out;
  }

  static void invalidate([int? meterId]) {
    if (meterId == null) {
      _cache.clear();
    } else {
      _cache.remove(meterId);
    }
  }

  /// Számjegyenkénti darabszám (0–9).
  static List<int> counts(List<DigitSample> s) {
    final c = List<int>.filled(10, 0);
    for (final x in s) {
      if (x.digit >= 0 && x.digit <= 9) c[x.digit]++;
    }
    return c;
  }

  /// A cellák ujjlenyomatainak betanítása a megadott számjegyekkel. Csak az új kinézetű
  /// cellák kerülnek a tárba. Visszaadja, hány minta készült.
  static Future<int> learn(int meterId, List<Uint8List> prints, String labels) async {
    if (prints.isEmpty || prints.length != labels.length) return 0;
    final cur = await samples(meterId);
    final idx = await compute(
      learnCellsSync,
      LearnArgs(prints, labels, [for (final s in cur) s.digit], [for (final s in cur) s.data]),
    );
    if (idx.isEmpty) return 0;
    for (final i in idx) {
      final d = int.tryParse(labels[i]);
      if (d == null) continue;
      await Db.instance.insertDigitSample(meterId, d, '$_tag${base64Encode(prints[i])}');
    }
    invalidate(meterId);
    await _trim(meterId);
    return idx.length;
  }

  /// Számjegyenként legfeljebb [DigitMatcher.maxPerDigit] minta marad, a legrégebbiek törlődnek.
  static Future<void> _trim(int meterId) async {
    final cur = await samples(meterId);
    final byDigit = <int, List<DigitSample>>{};
    for (final s in cur) {
      byDigit.putIfAbsent(s.digit, () => []).add(s);
    }
    var changed = false;
    for (final l in byDigit.values) {
      if (l.length <= DigitMatcher.maxPerDigit) continue;
      l.sort((a, b) => a.id.compareTo(b.id));
      for (final s in l.take(l.length - DigitMatcher.maxPerDigit)) {
        await Db.instance.deleteDigitSample(s.id);
        changed = true;
      }
    }
    if (changed) invalidate(meterId);
  }

  static Future<void> delete(int meterId, int id) async {
    await Db.instance.deleteDigitSample(id);
    invalidate(meterId);
  }

  static Future<void> clear(int meterId) async {
    await Db.instance.clearDigitSamples(meterId);
    invalidate(meterId);
  }

  /// A kivágott számsor cellákra vágása (izolátumban).
  /// LCD kijelzőnél a cellák száma a kijelzőn látott számjegyeké.
  static Future<CellExtract?> cells(Uint8List bytes, Meter meter, {bool preview = false}) => meter.isLcd
      ? DigitNetStore.lcdCells(bytes, preview: preview)
      : compute(extractCellsSync, CellArgs(bytes, meter.intDigits + meter.decDigits, preview: preview));

  /// A cellák illesztése a tanult mintákkal. Sok cellánál és mintánál a cellákat több
  /// izolátumra (szálra) osztja, majd összefűzi az eredményt a cellák eredeti sorrendjében.
  static Future<List<CellMatch>> match(List<Uint8List> prints, List<DigitSample> s, {int threads = 4}) async {
    final digits = [for (final x in s) x.digit];
    final data = [for (final x in s) x.data];
    final parts = (prints.length < 3 || prints.length * s.length < 400) ? 1 : min(threads, prints.length);
    if (parts <= 1) return compute(matchCellsSync, MatchArgs(prints, digits, data));
    final per = (prints.length / parts).ceil();
    final jobs = <Future<List<CellMatch>>>[];
    for (var i = 0; i < prints.length; i += per) {
      jobs.add(compute(matchCellsSync, MatchArgs(prints.sublist(i, min(prints.length, i + per)), digits, data)));
    }
    return [for (final r in await Future.wait(jobs)) ...r];
  }
}
