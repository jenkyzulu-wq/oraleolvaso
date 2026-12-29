import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

class Db {
  Db._();
  static const int schemaVersion = 11;
  static final Db instance = Db._();

  Database? _db;

  Future<Database> get db async => _db ??= await _open();

  Future<Database> _open() async {
    final dir = await getDatabasesPath();
    return openDatabase(
      p.join(dir, 'meter_reader.db'),
      version: schemaVersion,
      onCreate: (d, v) async {
        await d.execute('''
          CREATE TABLE meters(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            type TEXT NOT NULL,
            display TEXT NOT NULL DEFAULT 'drum',
            register TEXT,
            unit TEXT NOT NULL,
            barcode TEXT,
            int_digits INTEGER NOT NULL,
            dec_digits INTEGER NOT NULL,
            serial_number TEXT,
            location TEXT,
            provider TEXT,
            installed_at INTEGER,
            calibration_due INTEGER,
            notes TEXT,
            unit_price REAL,
            monthly_flat REAL,
            billing_date INTEGER,
            period_months INTEGER NOT NULL DEFAULT 12,
            billing_start_value REAL,
            p1_host TEXT,
            p1_path TEXT NOT NULL DEFAULT '/api/v1/data',
            p1_field TEXT NOT NULL DEFAULT 'total_power_import_kwh',
            p1_auto INTEGER NOT NULL DEFAULT 0,
            phases INTEGER NOT NULL DEFAULT 3,
            max_current_a REAL NOT NULL DEFAULT 16,
            ha_name TEXT,
            ha_entity TEXT
          )''');
        await d.execute('''
          CREATE TABLE meter_refs(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            meter_id INTEGER NOT NULL,
            hash TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            path TEXT
          )''');
        await d.execute('''
          CREATE TABLE readings(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            meter_id INTEGER,
            image_path TEXT NOT NULL,
            taken_at INTEGER NOT NULL,
            local_value REAL,
            local_raw TEXT,
            ai_value REAL,
            ai_raw TEXT,
            ai_status TEXT NOT NULL,
            ai_error TEXT,
            ai_attempts INTEGER NOT NULL DEFAULT 0,
            confirmed INTEGER NOT NULL DEFAULT 0,
            value REAL,
            barcode TEXT,
            match_method TEXT,
            match_score REAL,
            img_hash TEXT,
            note TEXT,
            crop_path TEXT,
            ocr_text TEXT,
            image BLOB,
            image_is_crop INTEGER NOT NULL DEFAULT 0,
            learned INTEGER NOT NULL DEFAULT 0,
            local_fix TEXT
          )''');
        await _createDigitStats(d);
        await _createDailyTemps(d);
        await _createDigitSamples(d);
        await d.execute('CREATE INDEX idx_readings_meter ON readings(meter_id, taken_at)');
      },
      onUpgrade: (d, oldV, newV) async {
        // v1 -> v2: óra adatlap mezők + látható referencia fotók
        if (oldV < 2) {
          for (final c in [
            'serial_number TEXT',
            'location TEXT',
            'provider TEXT',
            'installed_at INTEGER',
            'calibration_due INTEGER',
            'notes TEXT',
          ]) {
            await d.execute('ALTER TABLE meters ADD COLUMN $c');
          }
          await d.execute('ALTER TABLE meter_refs ADD COLUMN path TEXT');
        }
        // v2 -> v3: kivágott számsor és OCR szöveg a leolvasásokhoz
        if (oldV < 3) {
          await d.execute('ALTER TABLE readings ADD COLUMN crop_path TEXT');
          await d.execute('ALTER TABLE readings ADD COLUMN ocr_text TEXT');
        }
        // v3 -> v4: elszámolási időszak, egységár, havi átalány
        if (oldV < 4) {
          for (final c in [
            'unit_price REAL',
            'monthly_flat REAL',
            'billing_date INTEGER',
            'period_months INTEGER NOT NULL DEFAULT 12',
            'billing_start_value REAL',
          ]) {
            await d.execute('ALTER TABLE meters ADD COLUMN $c');
          }
        }
        // v4 -> v5: kijelző típusa (gördülő / LCD) és a leolvasandó regiszter
        if (oldV < 5) {
          await d.execute("ALTER TABLE meters ADD COLUMN display TEXT NOT NULL DEFAULT 'drum'");
          await d.execute('ALTER TABLE meters ADD COLUMN register TEXT');
        }
        // v5 -> v6: P1 mérő (helyi hálózati leolvasás)
        if (oldV < 6) {
          await d.execute('ALTER TABLE meters ADD COLUMN p1_host TEXT');
          await d.execute("ALTER TABLE meters ADD COLUMN p1_path TEXT NOT NULL DEFAULT '/api/v1/data'");
          await d.execute("ALTER TABLE meters ADD COLUMN p1_field TEXT NOT NULL DEFAULT 'total_power_import_kwh'");
          await d.execute('ALTER TABLE meters ADD COLUMN p1_auto INTEGER NOT NULL DEFAULT 0');
        }
        // v6 -> v7: fázisok száma és névleges áram
        if (oldV < 7) {
          await d.execute('ALTER TABLE meters ADD COLUMN phases INTEGER NOT NULL DEFAULT 3');
          await d.execute('ALTER TABLE meters ADD COLUMN max_current_a REAL NOT NULL DEFAULT 16');
        }
        // v7 -> v8: egyetlen kép leolvasásonként, az adatbázisban; tanulás a javításokból
        if (oldV < 8) {
          await d.execute('ALTER TABLE readings ADD COLUMN image BLOB');
          await d.execute('ALTER TABLE readings ADD COLUMN image_is_crop INTEGER NOT NULL DEFAULT 0');
          await d.execute('ALTER TABLE readings ADD COLUMN learned INTEGER NOT NULL DEFAULT 0');
          await d.execute('ALTER TABLE readings ADD COLUMN local_fix TEXT');
          await _createDigitStats(d);
          await _moveImagesIntoDb(d);
        }
        // v8 -> v9: napi középhőmérséklet gyorsítótár (fűtési napfok)
        if (oldV < 9) {
          await _createDailyTemps(d);
        }
        // v9 -> v10: tanult számjegy-minták (sablonillesztő)
        if (oldV < 10) {
          await _createDigitSamples(d);
        }
        // v10 -> v11: Home Assistant segéd változó
        if (oldV < 11) {
          await d.execute('ALTER TABLE meters ADD COLUMN ha_name TEXT');
          await d.execute('ALTER TABLE meters ADD COLUMN ha_entity TEXT');
        }
      },
    );
  }

  /// Az óra Home Assistant entitásának megjegyzése.
  Future<void> setHaEntity(int meterId, String haName, String entityId) async {
    // a név is feltétel: közben átírt névhez nem tartozhat a régi entitás
    await (await db).update('meters', {'ha_entity': entityId},
        where: 'id = ? AND ha_name = ?', whereArgs: [meterId, haName]);
  }

  static Future<void> _createDailyTemps(Database d) async {
    await d.execute('CREATE TABLE IF NOT EXISTS daily_temps(day TEXT PRIMARY KEY, t REAL NOT NULL)');
  }

  static Future<void> _createDigitSamples(Database d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS digit_samples(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        meter_id INTEGER NOT NULL,
        digit INTEGER NOT NULL,
        data TEXT NOT NULL,
        created INTEGER NOT NULL
      )''');
  }

  static Future<void> _createDigitStats(Database d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS digit_stats(
        meter_id INTEGER NOT NULL,
        read_digit TEXT NOT NULL,
        final_digit TEXT NOT NULL,
        n INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY(meter_id, read_digit, final_digit)
      )''');
  }

  /// A régi, fájlban tárolt képekből leolvasásonként egyet (a kivágott számsort, ennek
  /// hiányában a teljes képet) az adatbázisba tesz, a fájlokat pedig törli.
  static Future<void> _moveImagesIntoDb(Database d) async {
    final rows = await d.query('readings', columns: ['id', 'image_path', 'crop_path']);
    for (final r in rows) {
      final crop = r['crop_path'] as String?;
      final full = r['image_path'] as String?;
      Uint8List? bytes;
      var isCrop = false;
      try {
        if (crop != null && crop.isNotEmpty && File(crop).existsSync()) {
          bytes = await File(crop).readAsBytes();
          isCrop = true;
        } else if (full != null && full.isNotEmpty && File(full).existsSync()) {
          bytes = await File(full).readAsBytes();
        }
      } catch (_) {}
      await d.update(
        'readings',
        {'image': bytes, 'image_is_crop': isCrop ? 1 : 0, 'image_path': '', 'crop_path': null},
        where: 'id = ?',
        whereArgs: [r['id']],
      );
      for (final f in [crop, full]) {
        if (f == null || f.isEmpty) continue;
        try {
          final file = File(f);
          if (file.existsSync()) file.deleteSync();
        } catch (_) {}
      }
    }
  }

  // ---- Órák ----
  Future<List<Meter>> meters() async {
    final d = await db;
    final rows = await d.query('meters', orderBy: 'name COLLATE NOCASE');
    return rows.map(Meter.fromMap).toList();
  }

  Future<int> insertMeter(Meter m) async {
    final d = await db;
    final map = m.toMap()..remove('id');
    return d.insert('meters', map);
  }

  Future<void> updateMeter(Meter m) async {
    final d = await db;
    await d.update('meters', m.toMap(), where: 'id = ?', whereArgs: [m.id]);
  }

  Future<void> deleteMeter(int id) async {
    final d = await db;
    await d.delete('readings', where: 'meter_id = ?', whereArgs: [id]);
    await d.delete('digit_stats', where: 'meter_id = ?', whereArgs: [id]);
    await d.delete('digit_samples', where: 'meter_id = ?', whereArgs: [id]);
    await d.delete('meter_refs', where: 'meter_id = ?', whereArgs: [id]);
    await d.delete('meters', where: 'id = ?', whereArgs: [id]);
  }

  // ---- Referenciák (képi azonosításhoz) ----
  Future<List<MeterRef>> refs() async {
    final d = await db;
    final rows = await d.query('meter_refs', orderBy: 'id ASC');
    return rows
        .map((r) => MeterRef(
              id: r['id'] as int,
              meterId: r['meter_id'] as int,
              hash: r['hash'] as String,
              path: r['path'] as String?,
            ))
        .toList();
  }

  /// `path` megadásával felhasználói referencia fotó, nélküle automatikusan tanult.
  /// Az automatikusan tanultakból csak a legutóbbi `keep` marad meg; a
  /// felhasználói referenciákat soha nem törli magától.
  Future<void> addRef(int meterId, String hash, {String? path, int keep = 12}) async {
    final d = await db;
    await d.insert('meter_refs', {
      'meter_id': meterId,
      'hash': hash,
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'path': path,
    });
    await d.execute('''
      DELETE FROM meter_refs WHERE meter_id = ? AND path IS NULL AND id NOT IN (
        SELECT id FROM meter_refs WHERE meter_id = ? AND path IS NULL ORDER BY id DESC LIMIT ?
      )''', [meterId, meterId, keep]);
  }

  Future<void> deleteRef(int id) async {
    final d = await db;
    await d.delete('meter_refs', where: 'id = ?', whereArgs: [id]);
  }

  // ---- Leolvasások ----
  /// A leolvasások a képek nélkül (azok nagyok); a kép külön kérhető: [readingImage].
  Future<List<Reading>> readings() async {
    final d = await db;
    final rows = await d.query(
      'readings',
      columns: [
        'id', 'meter_id', 'taken_at', 'local_value', 'local_raw', 'ai_value', 'ai_raw',
        'ai_status', 'ai_error', 'ai_attempts', 'confirmed', 'value', 'barcode',
        'match_method', 'match_score', 'img_hash', 'note', 'ocr_text', 'image_is_crop',
        'learned', 'local_fix',
        '(image IS NOT NULL) AS has_image',
      ],
      orderBy: 'taken_at DESC',
    );
    return rows.map(Reading.fromMap).toList();
  }

  Future<Uint8List?> readingImage(int id) async {
    final d = await db;
    final rows = await d.query('readings', columns: ['image'], where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    final v = rows.first['image'];
    return v is Uint8List ? v : (v is List<int> ? Uint8List.fromList(v) : null);
  }

  // ---- Időjárás (gyorsítótár) ----
  static String _dk(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<Map<String, double>> tempsBetween(DateTime from, DateTime to) async {
    final d = await db;
    final rows = await d.query('daily_temps',
        where: 'day >= ? AND day <= ?', whereArgs: [_dk(from), _dk(to)]);
    return {for (final r in rows) r['day'] as String: (r['t'] as num).toDouble()};
  }

  Future<void> upsertTemps(Map<String, double> temps) async {
    final d = await db;
    final b = d.batch();
    temps.forEach((day, t) => b.insert('daily_temps', {'day': day, 't': t},
        conflictAlgorithm: ConflictAlgorithm.replace));
    await b.commit(noResult: true);
  }

  Future<void> clearTemps() async {
    final d = await db;
    await d.delete('daily_temps');
  }

  // ---- Mentés / visszaállítás ----
  static const List<String> backupTables = ['meters', 'readings', 'meter_refs', 'digit_stats', 'digit_samples'];

  /// Egy tábla azonosítói (a képek soronkénti beolvasásához).
  Future<List<int>> rowIds(String table) async {
    final d = await db;
    final rows = await d.query(table, columns: ['rowid AS rid'], orderBy: 'rowid');
    return [for (final r in rows) r['rid'] as int];
  }

  Future<List<Map<String, Object?>>> tableRows(String table, {List<int>? rowids}) async {
    final d = await db;
    if (rowids == null) return d.query(table);
    return d.query(table, where: 'rowid IN (${rowids.join(',')})');
  }

  /// A teljes tartalom cseréje egyetlen tranzakcióban: vagy minden megtörténik, vagy semmi.
  Future<void> replaceAll(Map<String, List<Map<String, Object?>>> data) async {
    final d = await db;
    await d.transaction((txn) async {
      for (final t in ['readings', 'meter_refs', 'digit_stats', 'digit_samples', 'meters']) {
        await txn.delete(t);
      }
      for (final t in ['meters', 'meter_refs', 'readings', 'digit_stats', 'digit_samples']) {
        for (final row in data[t] ?? const <Map<String, Object?>>[]) {
          await txn.insert(t, row);
        }
      }
    });
  }

  // ---- Tanulás a javításokból ----
  /// `"olvasott>végleges"` -> darabszám az adott órához.
  Future<Map<String, int>> digitStats(int meterId) async {
    final d = await db;
    final rows = await d.query('digit_stats', where: 'meter_id = ?', whereArgs: [meterId]);
    return {for (final r in rows) '${r['read_digit']}>${r['final_digit']}': r['n'] as int};
  }

  Future<void> bumpDigitStat(int meterId, String read, String fin) async {
    final d = await db;
    final n = await d.rawUpdate(
        'UPDATE digit_stats SET n = n + 1 WHERE meter_id = ? AND read_digit = ? AND final_digit = ?',
        [meterId, read, fin]);
    if (n == 0) {
      await d.insert('digit_stats', {'meter_id': meterId, 'read_digit': read, 'final_digit': fin, 'n': 1});
    }
  }

  Future<void> clearDigitStats(int meterId) async {
    final d = await db;
    await d.delete('digit_stats', where: 'meter_id = ?', whereArgs: [meterId]);
  }

  // ---- Tanult számjegy-minták ----
  Future<List<Map<String, Object?>>> digitSamples(int meterId) async {
    final d = await db;
    return d.query('digit_samples', where: 'meter_id = ?', whereArgs: [meterId], orderBy: 'id');
  }

  Future<int> insertDigitSample(int meterId, int digit, String data) async {
    final d = await db;
    return d.insert('digit_samples',
        {'meter_id': meterId, 'digit': digit, 'data': data, 'created': DateTime.now().millisecondsSinceEpoch});
  }

  Future<void> deleteDigitSample(int id) async {
    final d = await db;
    await d.delete('digit_samples', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearDigitSamples(int meterId) async {
    final d = await db;
    await d.delete('digit_samples', where: 'meter_id = ?', whereArgs: [meterId]);
  }

  Future<int> insertReading(Reading r) async {
    final d = await db;
    final map = r.toMap()..remove('id');
    return d.insert('readings', map);
  }

  Future<void> updateReading(Reading r) async {
    final d = await db;
    await d.update('readings', r.toMap(), where: 'id = ?', whereArgs: [r.id]);
  }

  Future<void> deleteReading(int id) async {
    final d = await db;
    await d.delete('readings', where: 'id = ?', whereArgs: [id]);
  }
}
