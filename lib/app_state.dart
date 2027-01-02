import 'dart:async';
import 'dart:convert';
import 'dart:collection';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'db.dart';
import 'models.dart';
import 'build_info.dart';
import 'services/ha_service.dart';
import 'services/p1_service.dart';
import 'services/update_service.dart';
import 'services/ai_service.dart';
import 'services/backup_service.dart';
import 'services/digit_learning.dart';
import 'services/digit_net_store.dart';
import 'services/digit_store.dart';
import 'services/image_prep.dart';
import 'services/local_ocr.dart';
import 'services/meter_matcher.dart';
import 'settings.dart';

/// Egy élő mintavétel eredménye (az azonosított óra és az olvasott érték).
class LiveSample {
  final int? meterId;
  final double? value;
  final String raw;
  final double? sharpness;
  final double? brightness;

  /// Az élesség-ellenőrzés elutasította a mintát (nem történt felismerés).
  final bool blurry;

  /// A tanult sablonok biztos olvasata (az ML Kit megvárása nélkül).
  final bool fast;

  /// Az ML Kit háttérben futó kontrollolvasása (az érték, vagy null), ha a gyors út olvasott.
  final Future<double?>? control;

  /// A fekete / piros határ helye (a kivágás szélességének aránya), ha szétválasztva olvasott.
  final double? split;

  /// LCD-nél a háló nem biztos az olvasatban (pl. tükröződés takar egy számjegyet).
  final bool unsure;
  const LiveSample(this.meterId, this.value, this.raw,
      {this.sharpness,
      this.brightness,
      this.blurry = false,
      this.split,
      this.fast = false,
      this.control,
      this.unsure = false});
}

class AppState extends ChangeNotifier with WidgetsBindingObserver {
  /// LCD élő olvasásánál ennyi háló-bizonyosság kell egy szavazathoz.
  static const double lcdLiveSure = 0.9;

  Settings settings = Settings.defaults();

  /// Az újabb kiadás címkéje, ha van (a kezdőlapon jelzi a Névjegy ikon).
  String? updateTag;

  /// Csendes frissítés-keresés indításkor; hiba esetén nem csinál semmit.
  Future<void> checkUpdateQuietly() async {
    try {
      final repo = UpdateService.normalizeRepo(
          settings.githubRepo.isEmpty ? kGithubRepo : settings.githubRepo);
      if (repo == null) return;
      final info = await UpdateService.latest(repo).timeout(const Duration(seconds: 10));
      if (UpdateService.isNewer(info.tag, kAppVersion)) {
        updateTag = info.tag;
        notifyListeners();
      }
    } catch (_) {}
  }
  List<Meter> meters = [];
  List<Reading> readings = []; // taken_at szerint csökkenő
  List<MeterRef> refs = [];
  bool processing = false;
  Timer? _timer;

  static const int maxAiAttempts = 5;

  Future<void> init() async {
    settings = await Settings.load();
    await reload();
    WidgetsBinding.instance.addObserver(this);
    // Offline → online átmenet: percenként újrapróbáljuk a várakozó képeket.
    _timer = Timer.periodic(const Duration(seconds: 60), (_) {
      unawaited(processPending());
      unawaited(autoP1());
      unawaited(syncHa());
    });
    unawaited(processPending());
    unawaited(autoP1());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(processPending());
      unawaited(autoP1());
      unawaited(syncHa());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> reload() async {
    meters = await Db.instance.meters();
    readings = await Db.instance.readings();
    refs = await Db.instance.refs();
    notifyListeners();
    // új vagy módosult mérőállás: mehet a Home Assistantnak
    unawaited(syncHa());
  }

  // ---- Leolvasás-képek (az adatbázisban), kis gyorsítótárral ----
  final LinkedHashMap<int, Uint8List> _imgCache = LinkedHashMap();
  static const int _imgCacheMax = 40;

  void _cachePut(int id, Uint8List b) {
    _imgCache.remove(id);
    _imgCache[id] = b;
    while (_imgCache.length > _imgCacheMax) {
      _imgCache.remove(_imgCache.keys.first);
    }
  }

  /// A leolvasás képe (a kivágott számsor, vagy ha nem volt kivágás, a teljes kép).
  Future<Uint8List?> imageBytes(Reading r) async {
    final id = r.id;
    if (id == null || !r.hasImage) return null;
    final c = _imgCache[id];
    if (c != null) {
      _cachePut(id, c);
      return c;
    }
    final b = await Db.instance.readingImage(id);
    if (b != null) _cachePut(id, b);
    return b;
  }

  /// A kép ideiglenes fájlként (az OCR-nek és az AI-nak fájl kell).
  Future<File?> imageFile(Reading r) async {
    final b = await imageBytes(r);
    if (b == null) return null;
    final tmp = await getTemporaryDirectory();
    final f = File(p.join(tmp.path, 'rd_${r.id}.jpg'));
    await f.writeAsBytes(b, flush: true);
    return f;
  }

  /// Az óra bélyegképe: a legutóbbi felhasználói referencia fotó, ennek hiányában a
  /// legutóbbi leolvasás képe.
  Future<Uint8List?> thumbnailBytes(int meterId) async {
    final manual = manualRefsFor(meterId);
    if (manual.isNotEmpty) {
      try {
        final f = File(manual.last.path!);
        if (f.existsSync()) return await f.readAsBytes();
      } catch (_) {}
    }
    for (final r in readings) {
      if (r.meterId == meterId && r.hasImage) return imageBytes(r);
    }
    return null;
  }

  // ---- Mentés és visszaállítás ----
  /// Elkészíti a mentésfájlt (ideiglenes mappában), és megjegyzi az idejét.
  Future<File> createBackup({required bool withImages}) async {
    final tmp = await getTemporaryDirectory();
    final f = await BackupService.create(tmp, withImages: withImages);
    settings.lastBackupMs = DateTime.now().millisecondsSinceEpoch;
    await settings.save();
    notifyListeners();
    return f;
  }

  Future<void> shareBackup(File f) => SharePlus.instance.share(ShareParams(
        files: [XFile(f.path, mimeType: 'application/json')],
        subject: 'Óraleolvasó mentés',
        text: 'Óraleolvasó mentés (${p.basename(f.path)})',
      ));

  Future<BackupInfo> inspectBackup(File f) async => (await BackupService.read(f)).info;

  /// A mentésből visszaállítja az összes órát, mérést, képet és tanult adatot.
  Future<void> restoreBackup(File f) async {
    final parsed = await BackupService.read(f);
    await BackupService.restore(parsed.data, await _imageDir());
    _imgCache.clear();
    _digitStats.clear();
    DigitStore.invalidate();
    await reload();
  }

  // ---- Tanulás a javításokból ----
  final Map<int, Map<String, int>> _digitStats = {};

  Future<Map<String, int>> _statsFor(int meterId) async =>
      _digitStats[meterId] ??= await Db.instance.digitStats(meterId);

  /// A helyi felismerés értékének javítása a tanult számjegy-összekeverések alapján.
  Future<({double? value, String? fix})> _applyLearned(Meter? meter, double? value,
      {String source = 'mlkit'}) async {
    // a tanult összekeverések az ML Kit hibái, a háló olvasatát nem írják át
    if (meter == null || meter.id == null || value == null || !settings.learnDigits || source == 'halo') {
      return (value: value, fix: null);
    }
    final res = DigitLearning.apply(meter, value, await _statsFor(meter.id!));
    return (value: res.value, fix: DigitLearning.encode(res.fixes));
  }

  Future<void> _learnFrom(Reading r, double finalValue) async {
    final meter = meterById(r.meterId);
    if (!settings.learnDigits ||
        r.learned ||
        meter == null ||
        meter.id == null ||
        r.matchMethod == 'p1' ||
        r.localValue == null) {
      return;
    }
    final read = DigitLearning.originalDigits(meter, r.localValue, r.localFix);
    final fin = DigitLearning.digitsOf(meter, finalValue);
    final pairs = DigitLearning.pairs(read, fin);
    if (pairs == null) return;
    for (final (a, b) in pairs) {
      await Db.instance.bumpDigitStat(meter.id!, a, b);
    }
    _digitStats.remove(meter.id);
    r.learned = true;
  }

  Future<void> clearLearning() async {
    for (final m in meters) {
      if (m.id != null) await Db.instance.clearDigitStats(m.id!);
    }
    _digitStats.clear();
    notifyListeners();
  }

  // ---- Tanult számjegy-minták (sablonillesztés) ----

  /// A jóváhagyott érték számjegyeivel betanítja az óra mintatárát a leolvasás képéből.
  /// Csak kivágott számsor képéből tanul. Visszaadja az új minták számát.
  Future<int> learnTemplates(Reading r, double value) async {
    final meter = meterById(r.meterId);
    if (!(settings.digitMatcher || settings.digitNet) ||
        meter == null ||
        meter.id == null ||
        (meter.isLcd && !settings.digitNet) ||
        !r.imageIsCrop ||
        r.matchMethod == 'p1') {
      return 0;
    }
    final digits = DigitLearning.digitsOf(meter, value);
    if (digits == null) return 0;
    final bytes = await imageBytes(r);
    if (bytes == null) return 0;
    // csak akkor tanul, ha a számjegyeket egyenként megtalálta, és a cellák illenek a
    // jóváhagyott értékhez (különben rossz mintát tárolna)
    List<Uint8List>? prints;
    var labels = digits;
    if (meter.isLcd) {
      // a kijelző kevesebb jegyet is mutathat a beállítottnál: a címkék ehhez igazodnak
      final v = await DigitNetStore.verifiedLcd(bytes, digits, meter.decDigits);
      prints = v?.$1;
      labels = v?.$2 ?? digits;
    } else {
      prints = await DigitNetStore.verifiedCells(bytes, [for (final c in digits.split('')) int.parse(c)]);
    }
    if (prints == null) return 0;
    final n = await DigitStore.learn(meter.id!, prints, labels);
    if (n > 0) notifyListeners();
    return n;
  }

  /// Az óra összes jóváhagyott, képes leolvasásából betanít. Visszaadja az új minták számát.
  Future<int> trainFromHistory(Meter m) async {
    var total = 0;
    for (final r in confirmedFor(m.id!)) {
      if (!r.imageIsCrop || r.matchMethod == 'p1') continue;
      total += await learnTemplates(r, r.value!);
    }
    return total;
  }

  Future<void> clearTemplates(Meter m) async {
    await DigitStore.clear(m.id!);
    notifyListeners();
  }

  Future<Directory> _imageDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'images'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  // ---- Lekérdezések ----
  Meter? meterById(int? id) {
    if (id == null) return null;
    for (final m in meters) {
      if (m.id == id) return m;
    }
    return null;
  }

  Reading? readingById(int id) {
    for (final r in readings) {
      if (r.id == id) return r;
    }
    return null;
  }

  List<Reading> confirmedFor(int meterId) =>
      readings.where((r) => r.meterId == meterId && r.confirmed && r.value != null).toList();

  List<Reading> readingsFor(int meterId) =>
      readings.where((r) => r.meterId == meterId).toList();

  List<Reading> get unconfirmed => readings.where((r) => !r.confirmed).toList();

  int get pendingAiCount => readings.where((r) => r.aiStatus == 'pending').length;

  Reading? lastConfirmed(int? meterId, {DateTime? before, int? excludeId}) {
    if (meterId == null) return null;
    Reading? best;
    for (final r in readings) {
      if (r.meterId != meterId || !r.confirmed || r.value == null) continue;
      if (r.id == excludeId) continue;
      if (before != null && !r.takenAt.isBefore(before)) continue;
      if (best == null || r.takenAt.isAfter(best.takenAt)) best = r;
    }
    return best;
  }

  /// Az elfogadható legnagyobb érték az óránál: az utolsó elfogadott érték + ésszerű növekedés.
  /// Fix érték esetén a beállított növekedés, különben az utolsó leolvasások napi átlagának
  /// [Settings.maxJumpFactor]-szorosa az eltelt napokra (legalább 1 egység). Ha nincs elég
  /// előzmény az átlaghoz, durva korlát: az utolsó érték + 10^(egész számjegyek − 2).
  double? maxPlausibleValue(Meter? m, {DateTime? before, int? excludeId}) {
    if (m == null || m.id == null || !settings.maxJumpOn) return null;
    final last = lastConfirmed(m.id, before: before, excludeId: excludeId);
    if (last == null) return null;
    if (settings.maxJumpFixed > 0) return last.value! + settings.maxJumpFixed;
    final hist = <Reading>[
      for (final r in readings)
        if (r.meterId == m.id &&
            r.confirmed &&
            r.value != null &&
            r.id != excludeId &&
            (before == null || r.takenAt.isBefore(before)))
          r
    ]..sort((a, b) => a.takenAt.compareTo(b.takenAt));
    // kevés előzmény: nincs napi átlag, ezért durva felső korlát (a legmagasabb két
    // egész számjegy rögzítve), hogy az első számjegybe ne kerülhessen értelmetlen érték
    final coarse = last.value! + pow(10, max(1, m.intDigits - 2)).toDouble();
    if (hist.length < 2) return coarse;
    final recent = hist.length > 10 ? hist.sublist(hist.length - 10) : hist;
    final days = recent.last.takenAt.difference(recent.first.takenAt).inMinutes / 1440.0;
    if (days < 0.5) return coarse;
    final perDay = max(0.0, (recent.last.value! - recent.first.value!) / days);
    final elapsed = max(1.0, (before ?? DateTime.now()).difference(last.takenAt).inMinutes / 1440.0);
    return last.value! + max(1.0, perDay * settings.maxJumpFactor * elapsed);
  }

  /// A feltételezett számlap az olvasás előtt: ha van ésszerű tartomány, a fix (nem változó)
  /// kezdő számjegyek és `–` a bizonytalan farok; különben az utolsó elfogadott érték számjegyei
  /// (`exact` = false: csak tipp); ha még nincs elfogadott érték, csupa `–`.
  ({String digits, bool exact}) assumedDial(Meter m) {
    final total = m.intDigits + m.decDigits;
    final last = m.id == null ? null : lastConfirmed(m.id);
    final lastDigits = last == null ? null : DigitLearning.digitsOf(m, last.value);
    if (lastDigits == null) return (digits: '–' * total, exact: false);
    final c = LocalOcr.changing(m, last!.value, maxPlausibleValue(m));
    if (c == null) return (digits: lastDigits, exact: false);
    return (digits: c.prefix + '–' * c.k, exact: true);
  }

  // ---- Home Assistant ----
  /// Az utolsó küldés hibája óránként (üres, ha minden rendben).
  final Map<int, String> haErrors = {};
  final Map<int, DateTime> _haRetryAfter = {};
  Future<void> _haQueue = Future.value();

  /// A HA-ba küldendő órák utolsó jóváhagyott állását elküldi; a hiányzó segéd változót
  /// létrehozza. Ha nincs kapcsolat, később (percenként ellenőrizve) újrapróbálja.
  /// [force]: a már elküldött értéket is újraküldi, és nem vár hiba után.
  Future<void> syncHa({bool force = false, int? onlyMeter}) {
    return _haQueue = _haQueue
        .then((_) => _syncHa(force, onlyMeter))
        .catchError((Object _) {});
  }

  Future<void> _syncHa(bool force, int? onlyMeter) async {
    if (settings.haUrl.trim().isEmpty || settings.haToken.trim().isEmpty) return;
    final wanted = [
      for (final m in meters)
        if (m.id != null && (m.haName ?? '').trim().isNotEmpty)
          if (onlyMeter == null || m.id == onlyMeter) m
    ];
    if (wanted.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    var sent = <String, dynamic>{};
    try {
      sent = jsonDecode(prefs.getString('ha_sent') ?? '{}') as Map<String, dynamic>;
    } catch (_) {}

    var changed = false;
    for (final m in wanted) {
      final id = m.id!;
      final value = lastConfirmed(id)?.value;
      var entity = m.haEntity ?? HaService.entityIdFor(m.haName!);
      final key = '${settings.haUrl.trim()}|$entity|$value';
      final done = m.haEntity != null && (value == null || sent['$id'] == key);
      final wait = _haRetryAfter[id];
      if (!force && (done || (wait != null && DateTime.now().isBefore(wait)))) continue;
      try {
        final ha = HaService(settings.haUrl, settings.haToken);
        var state = await ha.state(entity);
        if (state == null) {
          var step = 1.0;
          for (var d = 0; d < m.decDigits; d++) {
            step /= 10;
          }
          var max = 1.0;
          for (var d = 0; d < m.intDigits; d++) {
            max *= 10;
          }
          entity = await ha.createNumber(
            name: m.haName!.trim().replaceFirst('input_number.', ''),
            max: max,
            step: step,
            unit: m.unit,
            icon: switch (m.type) {
              'gas' => 'mdi:meter-gas',
              'electric' => 'mdi:meter-electric',
              _ => 'mdi:water',
            },
          );
        }
        if (entity != m.haEntity) {
          await Db.instance.setHaEntity(id, m.haName!, entity);
          m.haEntity = entity;
        }
        if (value != null) {
          final attributes = state?['attributes'];
          final limit = attributes is Map ? attributes['max'] : null;
          if (limit is num && value > limit) {
            throw HaException(
                'A(z) $entity legnagyobb értéke ($limit) kisebb a mérőállásnál. Növeld meg a HA-ban.');
          }
          await ha.setValue(entity, value);
          sent['$id'] = '${settings.haUrl.trim()}|$entity|$value';
          await prefs.setString('ha_sent', jsonEncode(sent));
        }
        _haRetryAfter.remove(id);
        haErrors.remove(id);
        changed = true;
      } catch (e) {
        _haRetryAfter[id] = DateTime.now().add(const Duration(minutes: 5));
        haErrors[id] = e is HaException ? e.message : '$e';
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  // ---- Beállítások ----
  Future<void> saveSettings() async {
    await settings.save();
    notifyListeners();
    unawaited(processPending());
  }

  // ---- Órák ----
  Future<int> saveMeter(Meter m) async {
    int id;
    if (m.id == null) {
      id = await Db.instance.insertMeter(m);
    } else {
      await Db.instance.updateMeter(m);
      id = m.id!;
    }
    await reload();
    return id;
  }

  Future<void> deleteMeter(int id) async {
    for (final r in readingsFor(id)) {
      _imgCache.remove(r.id);
    }
    _digitStats.remove(id);
    DigitStore.invalidate(id);
    for (final r in manualRefsFor(id)) {
      _deleteFile(r.path);
    }
    await Db.instance.deleteMeter(id);
    await reload();
  }

  Future<void> assignBarcodeToMeter(Meter m, String barcode) async {
    m.barcode = barcode;
    await Db.instance.updateMeter(m);
    await reload();
  }

  Future<void> assignSerialToMeter(Meter m, String serial) async {
    m.serialNumber = serial;
    await Db.instance.updateMeter(m);
    await reload();
  }

  /// Felhasználói referencia fotó: az app saját mappájába másoljuk, és a
  /// hash-ével együtt mentjük, hogy az óra képi azonosításához használható legyen.
  Future<void> addReferencePhoto(int meterId, String srcPath) async {
    final dir = await _imageDir();
    final dest = p.join(dir.path, 'ref_${meterId}_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await File(srcPath).copy(dest);
    final h = await MeterMatcher.hashOf(dest);
    if (h == null) {
      _deleteFile(dest);
      return;
    }
    await Db.instance.addRef(meterId, h, path: dest);
    await reload();
  }

  Future<void> deleteReference(MeterRef r) async {
    _deleteFile(r.path);
    await Db.instance.deleteRef(r.id);
    await reload();
  }

  List<MeterRef> manualRefsFor(int meterId) =>
      refs.where((r) => r.meterId == meterId && r.path != null).toList();

  int learnedRefCount(int meterId) =>
      refs.where((r) => r.meterId == meterId && r.path == null).length;

  // ---- Új fénykép feldolgozása ----

  /// `crop`: a kameranézet keretének helyzete a képen. Ha meg van adva, a
  /// mérőállást csak a kivágott részből olvassuk, a teljes kép OCR szövegét
  /// pedig a gyári szám alapú azonosításra és javaslatra használjuk.
  Future<Reading> addPhoto(String srcPath,
      {CropFraction? crop,
      double? agreedValue,
      int? agreedMeterId,
      OcrCancel? cancel,
      ValueNotifier<String>? progress}) async {
    void say(String t) {
      if (progress != null) progress.value = t;
    }

    say('Kép előkészítése…');
    final tmp = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final fullFile = File(p.join(tmp.path, 'm_$stamp.jpg'));
    File? cropFile;
    Uint8List stored;

    final prep = await ImagePrep.prepare(srcPath, crop: crop, storeSide: settings.storeMaxSide);
    if (prep == null) {
      await File(srcPath).copy(fullFile.path);
      stored = await fullFile.readAsBytes();
    } else {
      await fullFile.writeAsBytes(prep.full);
      stored = prep.stored ?? prep.full;
      if (prep.crop != null) {
        cropFile = File(p.join(tmp.path, 'm_${stamp}_crop.jpg'));
        await cropFile.writeAsBytes(prep.crop!);
        // leolvasásonként egy, lekicsinyített kép kerül az adatbázisba (a számsor)
      }
    }

    try {
      say('Óra azonosítása…');
      final fullText = await LocalOcr.recognize(fullFile.path);
      final match = await MeterMatcher.identify(
        fullFile.path,
        meters,
        refs,
        settings.matchThreshold,
        ocrText: fullText.text,
      );
      // az élő olvasásban már egyeztetett érték és óra az irányadó
      final meter = meterById(agreedMeterId ?? match.meterId);
      final useAgreed = agreedValue != null && meter != null;
      final stopped = cancel != null && cancel.cancelled;
      say('Számjegyek olvasása…');
      final local = stopped
          ? LocalOcrResult(null, '')
          : useAgreed
              ? LocalOcrResult(agreedValue, 'live')
              : cropFile != null
                  ? await LocalOcr.readThorough(cropFile.path, meter,
                      enhance: settings.enhanceOcr,
                      tuning: settings.ocrTuning,
                      learned: settings.digitMatcher,
                      net: settings.digitNet,
                      minValue: meter == null ? null : lastConfirmed(meter.id)?.value,
                      maxValue: maxPlausibleValue(meter),
                      cancel: cancel,
                      onProgress: (stage, done, all, best) {
                        final b = best?.value == null
                            ? 'még nincs érték'
                            : 'eddigi érték: ${best!.value!.toStringAsFixed(meter?.decDigits ?? 3)}';
                        say('Módszer: $stage ($done/$all kész)\n$b');
                      })
                  : LocalOcr.digitsFrom(fullText, meter);
      final wasStopped = cancel != null && cancel.cancelled;
      final fixed = (useAgreed || wasStopped)
          ? (value: local.value, fix: null as String?)
          : await _applyLearned(meter, local.value, source: local.source);
      final switched = meter != null && meter.id != match.meterId;

      final r = Reading(
        meterId: meter?.id ?? match.meterId,
        hasImage: true,
        imageIsCrop: cropFile != null,
        imageBytes: stored,
        ocrText: fullText.text,
        takenAt: DateTime.now(),
        localValue: fixed.value,
        localRaw: local.raw,
        localFix: fixed.fix,
        aiStatus: (!wasStopped && settings.autoProcess && settings.active != null) ? 'pending' : 'none',
        barcode: match.barcode,
        matchMethod: switched ? 'live' : match.method,
        matchScore: (switched || match.method == null) ? null : match.score,
        imgHash: match.hash,
      );
      r.id = await Db.instance.insertReading(r);
      r.imageBytes = null;
      _cachePut(r.id!, stored);
      await reload();
      unawaited(processPending());
      return r;
    } finally {
      _deleteFile(fullFile.path);
      _deleteFile(cropFile?.path);
    }
  }

  // ---- P1 mérő (helyi hálózat) ----
  bool _p1Busy = false;
  final Map<int, DateTime> _p1RetryAfter = {};

  /// A P1 mérőtől kapott érték mentése jóváhagyott mérésként (kép nélkül).
  Future<Reading> saveP1Reading(Meter m, double value, {String? note}) async {
    final r = Reading(
      meterId: m.id,
      takenAt: DateTime.now(),
      localValue: value,
      localRaw: 'p1',
      confirmed: true,
      value: value,
      matchMethod: 'p1',
      note: note ?? 'P1: ${m.p1Field}',
    );
    r.id = await Db.instance.insertReading(r);
    await reload();
    return r;
  }

  /// Naponta egyszer, csendben lekéri az automatikus P1-es órák értékét. A
  /// lekérés az app megnyitásakor és előtérbe kerülésekor, illetve nyitott appnál
  /// percenként ellenőrizve fut (háttérszolgáltatás nélkül), sikertelenség esetén
  /// fél óra múlva próbálja újra.
  Future<void> autoP1() async {
    if (_p1Busy) return;
    _p1Busy = true;
    try {
      final now = DateTime.now();
      for (final m in List<Meter>.of(meters)) {
        if (!m.p1Auto || !m.hasP1 || m.id == null) continue;
        final wait = _p1RetryAfter[m.id!];
        if (wait != null && now.isBefore(wait)) continue;
        final today = readings.any((r) =>
            r.meterId == m.id &&
            r.matchMethod == 'p1' &&
            r.takenAt.year == now.year &&
            r.takenAt.month == now.month &&
            r.takenAt.day == now.day);
        if (today) continue;
        try {
          final (_, v) = await P1Service.readValue(m);
          await saveP1Reading(m, v, note: 'P1 (automatikus): ${m.p1Field}');
          _p1RetryAfter.remove(m.id!);
        } catch (_) {
          _p1RetryAfter[m.id!] = now.add(const Duration(minutes: 30));
        }
      }
    } finally {
      _p1Busy = false;
    }
  }

  /// Egy élő mintavétel: a keret tartalmából olvas számot. Amíg nincs rögzített óra,
  /// a teljes képről azonosítja (vonalkód, gyári szám, kép); ha csak egy óra van, azt használja.
  int _liveSeq = 0;

  Future<LiveSample> sampleFrame(String srcPath, CropFraction crop, {int? lockedMeterId}) async {
    final locked = meterById(lockedMeterId) ?? (meters.length == 1 ? meters.first : null);
    final prep =
        await ImagePrep.prepare(srcPath, crop: crop, cropOnly: locked != null, measure: true);
    if (prep == null || prep.crop == null) return const LiveSample(null, null, '');
    final sharp = prep.sharpness, bright = prep.brightness;
    if (settings.sharpOnly && sharp != null && sharp < settings.sharpMin) {
      // életlen kép: nem is próbálunk olvasni belőle
      return LiveSample(locked?.id, null, '', sharpness: sharp, brightness: bright, blurry: true);
    }
    final tmp = await getTemporaryDirectory();
    // egyedi fájlnevek: a képkockák feldolgozása átfedhet (a következő felvétel közben még olvasunk)
    final seq = _liveSeq++;
    final cropFile = File(p.join(tmp.path, 'live_crop_$seq.jpg'));
    await cropFile.writeAsBytes(prep.crop!);
    var keepCrop = false;
    try {

    var meter = locked;
    if (meter == null) {
      final fullFile = File(p.join(tmp.path, 'live_full_$seq.jpg'));
      await fullFile.writeAsBytes(prep.full);
      try {
        final text = await LocalOcr.recognize(fullFile.path);
        final match = await MeterMatcher.identify(
          fullFile.path,
          meters,
          refs,
          settings.matchThreshold,
          ocrText: text.text,
        );
        meter = meterById(match.meterId);
      } finally {
        try {
          fullFile.deleteSync();
        } catch (_) {}
      }
    }
    if (meter == null) return LiveSample(null, null, '', sharpness: sharp, brightness: bright);
    final local = await LocalOcr.read(cropFile.path, meter,
        enhance: settings.enhanceOcr,
        tuning: settings.ocrTuning,
        learned: settings.digitMatcher,
        net: settings.digitNet,
        minValue: lastConfirmed(meter.id)?.value,
        maxValue: maxPlausibleValue(meter));
    // LCD-nél az élő (magától elfogadó) olvasás csak a háló biztos olvasatára hagyatkozik:
    // a takart vagy tükröződő számjegy különben észrevétlenül rossz értéket adhatna
    if (meter.isLcd && settings.digitNet && (local.source != 'halo' || (local.confidence ?? 0) < lcdLiveSure)) {
      return LiveSample(meter.id, null, local.raw, sharpness: sharp, brightness: bright, unsure: true);
    }
    final fixed = await _applyLearned(meter, local.value, source: local.source);
    final fast = fixed.value != null &&
        (local.source == 'tanult-gyors' || (local.source == 'halo' && (local.confidence ?? 0) >= 0.95));
    Future<double?>? control;
    // LCD-n az ML Kit nem alkalmas kontrollnak: a hétszegmenses számjegyeket rosszul olvassa
    if (fast && !meter.isLcd) {
      // az ML Kit csak kontroll: háttérben fut, a kivágást ő törli, ha végzett
      keepCrop = true;
      control = LocalOcr.mlControl(cropFile.path, meter).whenComplete(() {
        try {
          cropFile.deleteSync();
        } catch (_) {}
      });
    }
    return LiveSample(meter.id, fixed.value, local.raw,
        sharpness: sharp, brightness: bright, split: local.split, fast: fast, control: control);
    } finally {
      if (!keepCrop) {
        try {
          cropFile.deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<void> assignMeter(Reading r, int? meterId) async {
    r.meterId = meterId;
    r.matchMethod = meterId == null ? null : 'manual';
    r.matchScore = null;
    final meter = meterById(meterId);
    if (meter != null) {
      final img = await imageFile(r);
      if (img != null) {
        final local =
            await LocalOcr.read(img.path, meter,
                enhance: settings.enhanceOcr && r.imageIsCrop,
                tuning: settings.ocrTuning,
                learned: settings.digitMatcher,
                net: settings.digitNet,
                cropped: r.imageIsCrop,
                minValue: lastConfirmed(meter.id, before: r.takenAt, excludeId: r.id)?.value,
                maxValue: maxPlausibleValue(meter, before: r.takenAt, excludeId: r.id));
        final fixed = await _applyLearned(meter, local.value, source: local.source);
        r.localValue = fixed.value;
        r.localRaw = local.raw;
        r.localFix = fixed.fix;
        _deleteFile(img.path);
      }
      if (r.aiStatus == 'none' && settings.autoProcess && settings.active != null) {
        r.aiStatus = 'pending';
      }
    }
    await Db.instance.updateReading(r);
    notifyListeners();
    unawaited(processPending());
  }

  /// Kézi AI ellenőrzés: egyetlen próbálkozás, hibánál "error" lesz (nem ismétli
  /// magától, a felhasználó nyomhatja újra).
  Future<void> requestAi(Reading r) async {
    r.aiStatus = 'pending';
    r.aiAttempts = maxAiAttempts - 1;
    r.aiError = null;
    await Db.instance.updateReading(r);
    notifyListeners();
    unawaited(processPending());
  }

  Future<void> confirm(Reading r, double value) async {
    r.value = value;
    r.confirmed = true;
    await _learnFrom(r, value);
    await Db.instance.updateReading(r);
    unawaited(learnTemplates(r, value).then<void>((_) {}, onError: (Object _) {}));
    if (r.meterId != null && r.imgHash != null) {
      await Db.instance.addRef(r.meterId!, r.imgHash!);
    }
    await reload();
  }

  Future<void> unconfirm(Reading r) async {
    r.confirmed = false;
    await Db.instance.updateReading(r);
    notifyListeners();
    unawaited(syncHa());
  }

  Future<void> deleteReading(Reading r) async {
    _imgCache.remove(r.id);
    await Db.instance.deleteReading(r.id!);
    await reload();
  }

  void _deleteFile(String? path) {
    if (path == null) return;
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  // ---- AI feldolgozási sor ----
  Future<void> processPending() async {
    if (processing) return;
    final profile = settings.active;
    if (profile == null) return;
    final todo = readings
        .where((r) => r.aiStatus == 'pending' && r.meterId != null)
        .toList();
    if (todo.isEmpty) return;

    processing = true;
    notifyListeners();
    try {
      for (final r in todo) {
        final meter = meterById(r.meterId);
        final last = lastConfirmed(r.meterId, before: r.takenAt, excludeId: r.id)?.value;
        final imageFile0 = await imageFile(r);
        if (imageFile0 == null) {
          r.aiStatus = 'error';
          r.aiError = 'Nincs kép a leolvasáshoz.';
          await Db.instance.updateReading(r);
          continue;
        }
        try {
          final res = await AiService.read(
            profile: profile,
            settings: settings,
            image: imageFile0,
            meter: meter,
            lastValue: last,
          );
          r.aiValue = res.value;
          r.aiRaw = res.raw;
          r.aiError = res.note;
          r.aiStatus = 'done';
        } catch (e) {
          r.aiAttempts += 1;
          r.aiError = '$e';
          if (r.aiAttempts >= maxAiAttempts) r.aiStatus = 'error';
          await Db.instance.updateReading(r);
          notifyListeners();
          // Hálózati hiba → a többit nem erőltetjük, majd a következő körben.
          if (e is SocketException || e is TimeoutException || e is http.ClientException) {
            break;
          }
          continue;
        }
        await Db.instance.updateReading(r);
        notifyListeners();
      }
    } finally {
      processing = false;
      notifyListeners();
    }
  }

  // ---- Betanító adathalmaz exportja (finomhangoláshoz) ----
  Future<void> exportDataset() async {
    final rows = readings
        .where((r) => r.confirmed && r.value != null && r.meterId != null)
        .toList()
        .reversed
        .toList();
    if (rows.isEmpty) return;
    final lines = <String>[];
    final files = <XFile>[];
    for (final r in rows) {
      final m = meterById(r.meterId);
      if (m == null || !r.hasImage) continue;
      final b = await imageBytes(r);
      if (b == null) continue;
      final tmpDir = await getTemporaryDirectory();
      final imgFile = File(p.join(tmpDir.path, 'r${r.id}.jpg'));
      await imgFile.writeAsBytes(b, flush: true);
      final d = m.splitDigits(r.value!);
      lines.add(jsonEncode({
        'image': p.basename(imgFile.path),
        'cropped': r.imageIsCrop,
        'meter_type': m.type,
        'display': m.display,
        'unit': m.unit,
        'int_digits': m.intDigits,
        'dec_digits': m.decDigits,
        'integer_digits': d.integer,
        'decimal_digits': d.decimal,
        'value': r.value,
        'taken_at': r.takenAt.toIso8601String(),
      }));
      files.add(XFile(imgFile.path));
    }
    final tmp = await getTemporaryDirectory();
    final f = File(p.join(tmp.path, 'dataset.jsonl'));
    await f.writeAsString(lines.join('\n'));
    await SharePlus.instance
        .share(ShareParams(files: [XFile(f.path), ...files], text: 'Óraleolvasó adathalmaz'));
  }
}
