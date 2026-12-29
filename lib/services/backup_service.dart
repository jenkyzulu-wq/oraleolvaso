import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../build_info.dart';
import '../db.dart';

class BackupException implements Exception {
  final String message;
  const BackupException(this.message);
  @override
  String toString() => message;
}

/// A mentésfájl fejléce (a visszaállítás előtt megmutatjuk a felhasználónak).
class BackupInfo {
  final int formatVersion;
  final int schemaVersion;
  final String appVersion;
  final DateTime exportedAt;
  final bool withImages;
  final int meters;
  final int readings;
  final int refs;
  final int bytes;
  const BackupInfo({
    required this.formatVersion,
    required this.schemaVersion,
    required this.appVersion,
    required this.exportedAt,
    required this.withImages,
    required this.meters,
    required this.readings,
    required this.refs,
    required this.bytes,
  });
}

class _DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// Mentés és visszaállítás egyetlen JSON fájlba. A fájl fejlécében formátum- és
/// sémaverzió van, a végén SHA-256 ellenőrző összeg; a képek base64-ként benne vannak.
/// A beállítások (köztük az AI kulcsa) szándékosan nem kerülnek bele.
class BackupService {
  static const String format = 'oraleolvaso-backup';
  static const int formatVersion = 1;
  static const String _tail = ',\n"sha256":"';

  // ------------------------------------------------------------------ mentés
  static Future<File> create(Directory dir, {required bool withImages}) async {
    final now = DateTime.now();
    final stamp = '${now.year}${_two(now.month)}${_two(now.day)}-${_two(now.hour)}${_two(now.minute)}';
    final file = File(p.join(dir.path, 'oraleolvaso-mentes-$stamp.json'));
    final sink = file.openWrite();
    final digestSink = _DigestSink();
    final hasher = sha256.startChunkedConversion(digestSink);
    void w(String s) {
      final b = utf8.encode(s);
      sink.add(b);
      hasher.add(b);
    }

    final d = Db.instance;
    final meters = await d.tableRows('meters');
    final refIds = await d.rowIds('meter_refs');
    final readingIds = await d.rowIds('readings');
    final stats = await d.tableRows('digit_stats');
    final samples = await d.tableRows('digit_samples');

    try {
      w('{\n"format":${jsonEncode(format)},\n"formatVersion":$formatVersion,\n'
          '"schemaVersion":${Db.schemaVersion},\n"appVersion":${jsonEncode(kAppVersion)},\n'
          '"exportedAt":${jsonEncode(now.toUtc().toIso8601String())},\n'
          '"withImages":$withImages,\n'
          '"counts":{"meters":${meters.length},"readings":${readingIds.length},"refs":${refIds.length}},\n');

      w('"meters":[\n${meters.map(jsonEncode).join(',\n')}\n],\n');

      w('"meter_refs":[\n');
      var first = true;
      for (final id in refIds) {
        final rows = await d.tableRows('meter_refs', rowids: [id]);
        for (final row in rows) {
          final m = Map<String, Object?>.of(row);
          final path = m['path'] as String?;
          if (withImages && path != null) {
            try {
              final f = File(path);
              if (f.existsSync()) m['file_b64'] = base64Encode(await f.readAsBytes());
            } catch (_) {}
          }
          w('${first ? '' : ',\n'}${jsonEncode(m)}');
          first = false;
        }
      }
      w('\n],\n');

      w('"readings":[\n');
      first = true;
      for (final id in readingIds) {
        final rows = await d.tableRows('readings', rowids: [id]);
        for (final row in rows) {
          final m = Map<String, Object?>.of(row);
          final img = m.remove('image');
          if (withImages && img != null) {
            final bytes = img is Uint8List ? img : Uint8List.fromList(img as List<int>);
            m['image_b64'] = base64Encode(bytes);
          }
          w('${first ? '' : ',\n'}${jsonEncode(m)}');
          first = false;
        }
      }
      w('\n],\n');

      w('"digit_stats":[\n${stats.map(jsonEncode).join(',\n')}\n],\n');
      w('"digit_samples":[\n${samples.map(jsonEncode).join(',\n')}\n]');
      hasher.close();
      sink.write('$_tail${digestSink.value}"\n}\n');
      await sink.flush();
      await sink.close();
    } catch (e) {
      try {
        await sink.close();
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
      rethrow;
    }
    return file;
  }

  // ----------------------------------------------------- ellenőrzés, beolvasás
  /// Beolvassa és ellenőrzi a fájlt (formátum, verzió, ellenőrző összeg, hivatkozások).
  static Future<({BackupInfo info, Map<String, dynamic> data})> read(File file) async {
    String content;
    try {
      content = await file.readAsString();
    } catch (_) {
      throw const BackupException('A fájl nem olvasható.');
    }
    final idx = content.lastIndexOf(_tail);
    if (idx < 0) throw const BackupException('Ez nem Óraleolvasó mentésfájl, vagy sérült (hiányzik az ellenőrző összeg).');
    final body = content.substring(0, idx);
    final m = RegExp(r'"sha256":"([0-9a-f]{64})"').firstMatch(content.substring(idx));
    if (m == null) throw const BackupException('Az ellenőrző összeg hibás.');
    if (sha256.convert(utf8.encode(body)).toString() != m.group(1)) {
      throw const BackupException('A fájl sérült vagy módosították, az ellenőrző összeg nem egyezik.');
    }
    Object? j;
    try {
      j = jsonDecode(content);
    } catch (_) {
      throw const BackupException('A fájl tartalma nem érvényes JSON.');
    }
    if (j is! Map<String, dynamic> || j['format'] != format) {
      throw const BackupException('Ez nem Óraleolvasó mentésfájl.');
    }
    final fv = (j['formatVersion'] as num?)?.toInt() ?? 0;
    final sv = (j['schemaVersion'] as num?)?.toInt() ?? 0;
    if (fv > formatVersion || sv > Db.schemaVersion) {
      throw const BackupException(
          'A mentést az alkalmazás újabb verziója készítette. Frissítsd az appot (Névjegy > Frissítés keresése), majd próbáld újra.');
    }
    List<Map<String, dynamic>> list(String k) {
      final v = (j as Map<String, dynamic>)[k];
      if (v is! List) throw BackupException('Hiányzó vagy hibás szakasz: $k.');
      return [for (final e in v) if (e is Map<String, dynamic>) e];
    }

    final meters = list('meters');
    final readings = list('readings');
    final refs = list('meter_refs');
    list('digit_stats');
    final meterIds = {for (final x in meters) x['id']};
    for (final r in readings) {
      final mid = r['meter_id'];
      if (mid != null && !meterIds.contains(mid)) {
        throw const BackupException('A mentés hibás: egy mérés nem létező órára hivatkozik.');
      }
    }
    final info = BackupInfo(
      formatVersion: fv,
      schemaVersion: sv,
      appVersion: (j['appVersion'] as String?) ?? '?',
      exportedAt: DateTime.tryParse((j['exportedAt'] as String?) ?? '')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
      withImages: j['withImages'] == true,
      meters: meters.length,
      readings: readings.length,
      refs: refs.length,
      bytes: content.length,
    );
    return (info: info, data: j);
  }

  // ----------------------------------------------------------- visszaállítás
  /// A teljes adatbázis cseréje a mentés tartalmára. Az új referencia-fotókat előbb
  /// fájlba írja, az adatbázist egyetlen tranzakcióban cseréli, és csak sikeres csere
  /// után törli a régi fotókat.
  static Future<void> restore(Map<String, dynamic> data, Directory imageDir) async {
    final written = <String>[];
    try {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      var n = 0;
      final refs = <Map<String, Object?>>[];
      for (final r in (data['meter_refs'] as List).cast<Map<String, dynamic>>()) {
        final row = Map<String, Object?>.of(r);
        final b64 = row.remove('file_b64') as String?;
        if (b64 != null) {
          final f = File(p.join(imageDir.path, 'ref_${row['meter_id']}_${stamp}_${n++}.jpg'));
          await f.writeAsBytes(base64Decode(b64), flush: true);
          written.add(f.path);
          row['path'] = f.path;
        } else {
          row['path'] = null; // a fotó nincs a mentésben
        }
        refs.add(row);
      }
      final readings = <Map<String, Object?>>[];
      for (final r in (data['readings'] as List).cast<Map<String, dynamic>>()) {
        final row = Map<String, Object?>.of(r);
        final b64 = row.remove('image_b64') as String?;
        if (b64 != null) row['image'] = base64Decode(b64);
        row.putIfAbsent('image_path', () => '');
        readings.add(row);
      }

      final oldRefs = await Db.instance.refs();
      await Db.instance.replaceAll({
        'meters': (data['meters'] as List).cast<Map<String, Object?>>(),
        'meter_refs': refs,
        'readings': readings,
        'digit_stats': (data['digit_stats'] as List).cast<Map<String, Object?>>(),
        'digit_samples': ((data['digit_samples'] as List?) ?? const []).cast<Map<String, Object?>>(),
      });
      for (final o in oldRefs) {
        final path = o.path;
        if (path == null) continue;
        try {
          final f = File(path);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    } catch (e) {
      for (final path in written) {
        try {
          File(path).deleteSync();
        } catch (_) {}
      }
      if (e is BackupException) rethrow;
      throw BackupException('A visszaállítás nem sikerült, az eredeti adatok megmaradtak ($e).');
    }
  }

  static String _two(int v) => v.toString().padLeft(2, '0');
}
