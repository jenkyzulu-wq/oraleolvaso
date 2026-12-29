import 'dart:math';
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart' show IconData, Icons;

class Meter {
  int? id;
  String name;
  String type; // 'gas' | 'water' | 'electric'
  String display; // 'drum' (gördülő számjegyek) | 'lcd' (LCD / hétszegmenses kijelző)
  String? register; // LCD-n megjelenő regiszter, pl. 1.8.0 (villanyóra)
  String unit;
  String? barcode;
  int intDigits; // fekete (egész) számjegyek száma
  int decDigits; // piros (tizedes) számjegyek száma
  String? serialNumber; // gyári szám
  String? location; // hol van az óra
  String? provider; // szolgáltató
  DateTime? installedAt; // üzembe helyezés
  DateTime? calibrationDue; // hitelesítés lejárata
  String? notes;

  // Elszámolás
  double? unitPrice; // egységár (Ft / mértékegység)
  double? monthlyFlat; // havi átalány (Ft / hó)
  DateTime? billingDate; // fordulónap: egy elszámolási időszak kezdete
  int periodMonths; // az elszámolási időszak hossza hónapban (12 = éves)
  double? billingStartValue; // mérőállás a fordulónapon (opcionális)

  // P1 mérő (helyi hálózat): a fogyasztás fényképezés nélkül, IP címről olvasható
  String? p1Host; // IP cím vagy gépnév (pl. 192.168.1.50)
  String p1Path; // végpont, HomeWizard P1: /api/v1/data
  String p1Field; // a JSON mező, ami a mérőállás (pl. total_power_import_kwh)
  bool p1Auto; // naponta egyszer automatikus lekérés

  // Villamos csatlakozás (villanyórához): fázisok száma és névleges áram fázisonként
  int phases; // 1 vagy 3
  double maxCurrentA; // a fázisonkénti biztosíték / főkapcsoló névleges árama (A)

  // Home Assistant: a segéd változó neve, és a hozzá talált / létrehozott entitás
  String? haName;
  String? haEntity;

  Meter({
    this.id,
    required this.name,
    this.type = 'gas',
    this.display = 'drum',
    this.register,
    this.unit = 'm³',
    this.barcode,
    this.intDigits = 5,
    this.decDigits = 3,
    this.serialNumber,
    this.location,
    this.provider,
    this.installedAt,
    this.calibrationDue,
    this.notes,
    this.unitPrice,
    this.monthlyFlat,
    this.billingDate,
    this.periodMonths = 12,
    this.billingStartValue,
    this.p1Host,
    this.p1Path = '/api/v1/data',
    this.p1Field = 'total_power_import_kwh',
    this.p1Auto = false,
    this.phases = 3,
    this.maxCurrentA = 16,
    this.haName,
    this.haEntity,
  });

  /// P1 csak a villany- és a gázóránál van (a vízóra értéke nem jön a P1 portról).
  bool get hasP1 => type != 'water' && (p1Host ?? '').trim().isNotEmpty;

  bool get isLcd => display == 'lcd';

  String get typeLabel => typeLabelOf(type);

  IconData get typeIcon => typeIconOf(type);

  static String typeLabelOf(String type) => switch (type) {
        'gas' => 'Gáz',
        'electric' => 'Villany',
        _ => 'Víz',
      };

  static IconData typeIconOf(String type) => switch (type) {
        'gas' => Icons.local_fire_department,
        'electric' => Icons.bolt,
        _ => Icons.water_drop,
      };

  /// Az angol név az AI promptnak.
  String get typeEnglish => switch (type) {
        'gas' => 'gas',
        'electric' => 'electricity',
        _ => 'water',
      };

  /// Alapértelmezett mértékegység egy típushoz.
  /// A P1 mérő alapértelmezett mérőállás-mezője az óra típusához.
  static String defaultP1Field(String type) =>
      type == 'gas' ? 'total_gas_m3' : 'total_power_import_kwh';

  static String defaultUnit(String type) => type == 'electric' ? 'kWh' : 'm³';

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'type': type,
        'display': display,
        'register': register,
        'unit': unit,
        'barcode': barcode,
        'int_digits': intDigits,
        'dec_digits': decDigits,
        'serial_number': serialNumber,
        'location': location,
        'provider': provider,
        'installed_at': installedAt?.millisecondsSinceEpoch,
        'calibration_due': calibrationDue?.millisecondsSinceEpoch,
        'notes': notes,
        'unit_price': unitPrice,
        'p1_host': p1Host,
        'p1_path': p1Path,
        'p1_field': p1Field,
        'p1_auto': p1Auto ? 1 : 0,
        'phases': phases,
        'max_current_a': maxCurrentA,
        'monthly_flat': monthlyFlat,
        'billing_date': billingDate?.millisecondsSinceEpoch,
        'period_months': periodMonths,
        'billing_start_value': billingStartValue,
        'ha_name': haName,
        'ha_entity': haEntity,
      };

  factory Meter.fromMap(Map<String, Object?> m) => Meter(
        id: m['id'] as int?,
        name: m['name'] as String,
        type: m['type'] as String,
        display: (m['display'] as String?) ?? 'drum',
        register: m['register'] as String?,
        unit: m['unit'] as String,
        barcode: m['barcode'] as String?,
        intDigits: m['int_digits'] as int,
        decDigits: m['dec_digits'] as int,
        serialNumber: m['serial_number'] as String?,
        location: m['location'] as String?,
        provider: m['provider'] as String?,
        installedAt: _dt(m['installed_at']),
        calibrationDue: _dt(m['calibration_due']),
        notes: m['notes'] as String?,
        unitPrice: (m['unit_price'] as num?)?.toDouble(),
        p1Host: m['p1_host'] as String?,
        p1Path: (m['p1_path'] as String?) ?? '/api/v1/data',
        p1Field: (m['p1_field'] as String?) ?? 'total_power_import_kwh',
        p1Auto: ((m['p1_auto'] as int?) ?? 0) == 1,
        phases: (m['phases'] as int?) ?? 3,
        maxCurrentA: (m['max_current_a'] as num?)?.toDouble() ?? 16,
        monthlyFlat: (m['monthly_flat'] as num?)?.toDouble(),
        billingDate: _dt(m['billing_date']),
        periodMonths: (m['period_months'] as int?) ?? 12,
        billingStartValue: (m['billing_start_value'] as num?)?.toDouble(),
        haName: m['ha_name'] as String?,
        haEntity: m['ha_entity'] as String?,
      );

  /// Az érték szétbontása egész és tizedes számjegyekre (fix hosszal).
  ({String integer, String decimal}) splitDigits(double v) {
    final s = v.toStringAsFixed(decDigits);
    final parts = s.split('.');
    final i = parts[0].padLeft(intDigits, '0');
    final d = parts.length > 1 ? parts[1] : '';
    return (integer: i, decimal: d);
  }

  /// Számjegyekből érték.
  double fromDigits(String integer, String decimal) {
    final i = int.parse(integer);
    if (decimal.isEmpty) return i.toDouble();
    return i + int.parse(decimal) / pow(10, decimal.length);
  }

  String format(double v) => v.toStringAsFixed(decDigits).replaceAll('.', ',');
}

DateTime? _dt(Object? v) =>
    v == null ? null : DateTime.fromMillisecondsSinceEpoch(v as int);

/// Képi azonosításhoz használt referencia. Ha `path` meg van adva, a felhasználó
/// által felvett (látható, törölhető) referencia fotó; ha null, a jóváhagyott
/// mérésekből automatikusan tanult ujjlenyomat.
class MeterRef {
  final int id;
  final int meterId;
  final String hash;
  final String? path;
  MeterRef({required this.id, required this.meterId, required this.hash, this.path});
}

class Reading {
  int? id;
  int? meterId;
  DateTime takenAt;

  // Helyi (gyors, offline) felismerés
  double? localValue;
  String? localRaw;

  // AI felismerés
  double? aiValue;
  String? aiRaw;
  String aiStatus; // none | pending | done | error
  String? aiError;
  int aiAttempts;

  // Jóváhagyott érték
  bool confirmed;
  double? value;

  // Azonosítás
  String? barcode;
  String? matchMethod; // barcode | image | manual
  double? matchScore;
  String? imgHash;
  String? note;

  // A leolvasáshoz egyetlen kép tartozik, az adatbázisban (BLOB) tárolva: a kivágott
  // számsor, ha volt kivágás, különben a teljes kép. A listákba a kép nem töltődik be.
  bool hasImage;
  bool imageIsCrop;
  Uint8List? imageBytes; // csak mentéskor használt, átmeneti
  String? ocrText;

  // Tanulás a javításokból
  bool learned; // a jóváhagyott érték már bekerült a számjegy-statisztikába
  String? localFix; // a tanult javítás leírása, ha a helyi felismerést módosította

  Reading({
    this.id,
    this.meterId,
    required this.takenAt,
    this.localValue,
    this.localRaw,
    this.aiValue,
    this.aiRaw,
    this.aiStatus = 'none',
    this.aiError,
    this.aiAttempts = 0,
    this.confirmed = false,
    this.value,
    this.barcode,
    this.matchMethod,
    this.matchScore,
    this.imgHash,
    this.note,
    this.hasImage = false,
    this.imageIsCrop = false,
    this.imageBytes,
    this.ocrText,
    this.learned = false,
    this.localFix,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'meter_id': meterId,
        'image_path': '',
        'taken_at': takenAt.millisecondsSinceEpoch,
        'local_value': localValue,
        'local_raw': localRaw,
        'ai_value': aiValue,
        'ai_raw': aiRaw,
        'ai_status': aiStatus,
        'ai_error': aiError,
        'ai_attempts': aiAttempts,
        'confirmed': confirmed ? 1 : 0,
        'value': value,
        'barcode': barcode,
        'match_method': matchMethod,
        'match_score': matchScore,
        'img_hash': imgHash,
        'note': note,
        'crop_path': null,
        'ocr_text': ocrText,
        'image_is_crop': imageIsCrop ? 1 : 0,
        'learned': learned ? 1 : 0,
        'local_fix': localFix,
        if (imageBytes != null) 'image': imageBytes,
      };

  factory Reading.fromMap(Map<String, Object?> m) => Reading(
        id: m['id'] as int?,
        meterId: m['meter_id'] as int?,
        takenAt: DateTime.fromMillisecondsSinceEpoch(m['taken_at'] as int),
        localValue: (m['local_value'] as num?)?.toDouble(),
        localRaw: m['local_raw'] as String?,
        aiValue: (m['ai_value'] as num?)?.toDouble(),
        aiRaw: m['ai_raw'] as String?,
        aiStatus: m['ai_status'] as String,
        aiError: m['ai_error'] as String?,
        aiAttempts: m['ai_attempts'] as int,
        confirmed: (m['confirmed'] as int) == 1,
        value: (m['value'] as num?)?.toDouble(),
        barcode: m['barcode'] as String?,
        matchMethod: m['match_method'] as String?,
        matchScore: (m['match_score'] as num?)?.toDouble(),
        imgHash: m['img_hash'] as String?,
        note: m['note'] as String?,
        hasImage: (m['has_image'] as int?) == 1,
        imageIsCrop: (m['image_is_crop'] as int?) == 1,
        ocrText: m['ocr_text'] as String?,
        learned: (m['learned'] as int?) == 1,
        localFix: m['local_fix'] as String?,
      );
}
