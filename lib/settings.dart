import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'services/ocr_tuning.dart';

const String defaultSystemPrompt =
    'You are a precise utility meter reading assistant. '
    'You answer with a single JSON object and nothing else.';

/// Elérhető helyettesítők: {{meter_name}}, {{meter_type}}, {{unit}},
/// {{int_digits}}, {{dec_digits}}, {{last_value}}
const String defaultUserPrompt = r'''
Read the counter of the attached photo of a {{meter_type}} meter called "{{meter_name}}".
The counter is a mechanical drum (odometer-style) counter with {{int_digits}} integer digits (usually black on white) followed by {{dec_digits}} decimal digits (usually red or on a different background). Unit: {{unit}}.

Rules:
- Read each drum from left to right.
- If a drum is between two digits (rolling), use the right-hand neighbour drum as reference: if that drum shows 0 or 1, the left drum has just advanced, so take the higher digit; if it shows 8 or 9, take the lower digit.
- For the rightmost drum that is mid-roll, take the lower digit.
- Ignore serial numbers, barcodes and any other printed numbers on the meter.
- The previous confirmed reading was {{last_value}}. Readings only increase. Use it only as a sanity check, never copy it.

Answer ONLY with this JSON:
{"integer_digits":"<exactly {{int_digits}} digits, use ? for an unreadable digit>","decimal_digits":"<exactly {{dec_digits}} digits, use ? for an unreadable digit>","confidence":<number between 0 and 1>,"note":"<short remark, empty if none>"}
''';

/// LCD / hétszegmenses kijelzős órákhoz (villanyóra, digitális vízóra) használt prompt.
/// Elérhető helyettesítők ugyanazok, plusz {{register}}.
const String defaultUserPromptLcd = r'''
Read the value shown on the LCD / seven-segment display of the attached photo of a {{meter_type}} meter called "{{meter_name}}".
The display shows {{int_digits}} integer digits and {{dec_digits}} decimal digits (a decimal point separates them). Unit: {{unit}}.
Register to read: {{register}}.

Rules:
- Read the main large number on the display. If the display cycles through registers, use the one labelled with the register above (e.g. 1.8.0 = total active energy imported); if no register is specified, use the total import value.
- Ignore the small register code (like 1.8.0, 1.8.1, 2.8.0), tariff markers (T1, T2), the unit text, the serial number, barcodes and any other printed numbers.
- Leading zeros are part of the value. Seven-segment digits are easy to confuse: 1/7, 3/8, 5/6, 0/8.
- The previous confirmed reading was {{last_value}}. Readings only increase. Use it only as a sanity check, never copy it.

Answer ONLY with this JSON:
{"integer_digits":"<exactly {{int_digits}} digits, use ? for an unreadable digit>","decimal_digits":"<exactly {{dec_digits}} digits, use ? for an unreadable digit>","confidence":<number between 0 and 1>,"note":"<short remark, empty if none>"}
''';

class AiProfile {
  String id;
  String name;
  String baseUrl; // OpenAI-kompatibilis, pl. http://192.168.1.10:11434/v1
  String apiKey;
  String model;
  bool jsonMode; // response_format: json_object

  AiProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.apiKey = '',
    required this.model,
    this.jsonMode = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'apiKey': apiKey,
        'model': model,
        'jsonMode': jsonMode,
      };

  factory AiProfile.fromJson(Map<String, dynamic> j) => AiProfile(
        id: j['id'] as String,
        name: j['name'] as String,
        baseUrl: j['baseUrl'] as String,
        apiKey: (j['apiKey'] as String?) ?? '',
        model: j['model'] as String,
        jsonMode: (j['jsonMode'] as bool?) ?? false,
      );
}

class Settings {
  List<AiProfile> profiles;
  String? activeId;
  String systemPrompt;
  String userPrompt;
  String userPromptLcd;
  int timeoutSec;
  bool autoProcess;
  double matchThreshold;
  bool liveScan; // a kamera folyamatosan mintát vesz, fotó nélkül
  bool feedbackVibrate; // rezgés sikeres beolvasáskor
  bool feedbackBeep; // pityegés sikeres beolvasáskor
  double? weatherLat; // az időjárási adatok helye (fűtési napfok)
  double? weatherLon;
  String weatherPlace;
  String githubRepo; // 'tulajdonos/repo' a frissítés kereséséhez
  int lastBackupMs; // az utolsó mentés ideje (0 = még nem volt)
  bool sharpOnly; // élő mintavételnél csak éles képet fogad el
  int sharpMin; // az élesség alsó határa (lásd ImagePrep.measureSharpness)
  String torchMode; // off | auto | on
  double exposureEv; // expozíció-korrekció (EV), negatív = gyorsabb zársebesség
  String camResolution; // medium | high | veryHigh | ultraHigh | max
  int storeMaxSide; // a mentett kép hosszabb oldala (képpont)
  bool learnDigits; // tanulás a kézi javításokból
  bool maxJumpOn; // felső korlát az olvasatra (ésszerű növekedés)
  double maxJumpFactor; // a napi átlag hányszorosa lehet legfeljebb a növekedés
  double maxJumpFixed; // fix legnagyobb növekedés (0 = automatikus)
  bool digitNet; // betanított neurális háló a számjegyekhez
  bool digitMatcher; // tanult számjegy-sablonok (sablonillesztés) az ML Kit mellett
  int p1IntervalSec; // a P1 pillanatnyi értékek frissítési ideje
  int liveIntervalMs; // szünet két élő mintavétel között
  bool enhanceOcr; // képjavított, többváltozatos offline felismerés
  OcrTuning ocrTuning; // a képjavítás hangolt paraméterei
  List<OcrTuning> ocrTemplates; // mentett felismerési sablonok
  bool liveTolerant; // élő olvasás: az utolsó számjegy ingadozását eltűri
  bool showSummary; // statisztikai összefoglaló ablak sikeres mentés után
  int chartReadDays; // a mérőállás diagram időszaka
  int chartBarDays; // a fogyasztás diagram időszaka
  int statDays; // a statisztikák és diagramok időszaka napokban (2..365)
  int liveAgree; // ennyi egyező olvasat kell az automatikus elfogadáshoz
  bool aiUseCrop; // az AI-nak a kivágott számsort küldjük (nem a teljes képet)

  // Megjelenés
  String themeMode; // system | light | dark
  int themeVer; // téma-migráció: 1 = a Mérőóra színvilág és az Agyag stílus az alap
  String themeId; // a theme.dart kThemes egyik azonosítója
  String styleId; // a ControlStyle neve; üres: a téma saját formája

  // Home Assistant: cím (pl. http://192.168.1.10:8123) és hosszú élettartamú token
  String haUrl;
  String haToken;
  bool amoled;
  bool effects; // látványos effektek és animációk

  // A kameranézet keretének utolsó helyzete (a nézet méretéhez viszonyított törtek)
  double frameCx;
  double frameCy;
  double frameW;

  Settings({
    required this.profiles,
    this.activeId,
    this.systemPrompt = defaultSystemPrompt,
    this.userPrompt = defaultUserPrompt,
    this.userPromptLcd = defaultUserPromptLcd,
    this.timeoutSec = 120,
    this.autoProcess = false,
    this.matchThreshold = 0.78,
    this.aiUseCrop = true,
    this.liveScan = true,
    this.liveAgree = 3,
    this.statDays = 30,
    this.chartReadDays = 30,
    this.chartBarDays = 30,
    this.showSummary = true,
    this.liveIntervalMs = 300,
    this.p1IntervalSec = 5,
    this.learnDigits = true,
    this.digitNet = true,
    this.digitMatcher = true,
    this.maxJumpOn = true,
    this.maxJumpFactor = 4,
    this.maxJumpFixed = 0,
    this.exposureEv = 0,
    this.camResolution = 'ultraHigh',
    this.storeMaxSide = 1200,
    this.sharpOnly = true,
    this.sharpMin = 150,
    this.torchMode = 'off',
    this.lastBackupMs = 0,
    this.githubRepo = '',
    this.weatherLat,
    this.weatherLon,
    this.weatherPlace = '',
    this.enhanceOcr = true,
    this.ocrTuning = const OcrTuning(),
    this.ocrTemplates = const [],
    this.liveTolerant = true,
    this.feedbackVibrate = true,
    this.feedbackBeep = true,
    this.themeMode = 'system',
    this.themeVer = 1,
    this.themeId = 'meter',
    this.styleId = '',
    this.haUrl = '',
    this.haToken = '',
    this.amoled = false,
    this.effects = true,
    this.frameCx = 0.5,
    this.frameCy = 0.5,
    this.frameW = 0.88,
  });

  AiProfile? get active {
    for (final p in profiles) {
      if (p.id == activeId) return p;
    }
    return profiles.isEmpty ? null : profiles.first;
  }

  static Settings defaults() => Settings(
        profiles: [
          AiProfile(
            id: 'local',
            name: 'Helyi Ollama',
            baseUrl: 'http://192.168.1.10:11434/v1',
            model: 'qwen2.5vl:7b',
          ),
        ],
        activeId: 'local',
      );

  Map<String, dynamic> toJson() => {
        'profiles': profiles.map((p) => p.toJson()).toList(),
        'activeId': activeId,
        'systemPrompt': systemPrompt,
        'userPrompt': userPrompt,
        'userPromptLcd': userPromptLcd,
        'timeoutSec': timeoutSec,
        'autoAiVerify': autoProcess,
        'matchThreshold': matchThreshold,
        'aiUseCrop': aiUseCrop,
        'liveScan': liveScan,
        'liveAgree': liveAgree,
        'statDays': statDays,
        'chartReadDays': chartReadDays,
        'chartBarDays': chartBarDays,
        'showSummary': showSummary,
        'liveIntervalMs': liveIntervalMs,
        'p1IntervalSec': p1IntervalSec,
        'learnDigits': learnDigits,
        'digitNet': digitNet,
        'digitMatcher': digitMatcher,
        'maxJumpOn': maxJumpOn,
        'maxJumpFactor': maxJumpFactor,
        'maxJumpFixed': maxJumpFixed,
        'camResolution': camResolution,
        'exposureEv': exposureEv,
        'storeMaxSide': storeMaxSide,
        'sharpOnly': sharpOnly,
        'sharpMin': sharpMin,
        'torchMode': torchMode,
        'lastBackupMs': lastBackupMs,
        'githubRepo': githubRepo,
        'weatherLat': weatherLat,
        'weatherLon': weatherLon,
        'weatherPlace': weatherPlace,
        'enhanceOcr': enhanceOcr,
        'ocrTuning': ocrTuning.toJson(),
        'ocrTemplates': [for (final t in ocrTemplates) t.toJson()],
        'liveTolerant': liveTolerant,
        'feedbackVibrate': feedbackVibrate,
        'feedbackBeep': feedbackBeep,
        'themeMode': themeMode,
        'themeVer': themeVer,
        'themeId': themeId,
        'styleId': styleId,
        'haUrl': haUrl,
        'haToken': haToken,
        'amoled': amoled,
        'effects': effects,
        'frameCx': frameCx,
        'frameCy': frameCy,
        'frameW': frameW,
      };

  /// A korábbi, külön választható színvilág és stílus megfeleltetése az új témáknak.
  static String _oldTheme(Map<String, dynamic> j) {
    if (((j['themeVer'] as int?) ?? 0) < 1) return 'meter';
    if (j['controlStyle'] == 'steampunk') return 'steampunk';
    if (j['controlStyle'] == 'retro') return 'brutal';
    return switch (j['paletteIndex']) {
      0 || 7 => 'forest',
      1 || 2 => 'ocean',
      3 || 4 => 'aurora',
      _ => 'meter',
    };
  }

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
        profiles: ((j['profiles'] as List?) ?? [])
            .map((e) => AiProfile.fromJson(e as Map<String, dynamic>))
            .toList(),
        activeId: j['activeId'] as String?,
        systemPrompt: (j['systemPrompt'] as String?) ?? defaultSystemPrompt,
        userPrompt: (j['userPrompt'] as String?) ?? defaultUserPrompt,
        userPromptLcd: (j['userPromptLcd'] as String?) ?? defaultUserPromptLcd,
        timeoutSec: (j['timeoutSec'] as int?) ?? 120,
        // Új kulcs: a korábbi, alapból bekapcsolt automatikus feldolgozás értékét nem örökli.
        autoProcess: (j['autoAiVerify'] as bool?) ?? false,
        matchThreshold: (j['matchThreshold'] as num?)?.toDouble() ?? 0.78,
        aiUseCrop: (j['aiUseCrop'] as bool?) ?? true,
        liveScan: (j['liveScan'] as bool?) ?? true,
        feedbackVibrate: (j['feedbackVibrate'] as bool?) ?? true,
        feedbackBeep: (j['feedbackBeep'] as bool?) ?? true,
        lastBackupMs: (j['lastBackupMs'] as num?)?.toInt() ?? 0,
        sharpOnly: (j['sharpOnly'] as bool?) ?? true,
        sharpMin: ((j['sharpMin'] as num?)?.toInt() ?? 150).clamp(0, 1000).toInt(),
        torchMode: ['off', 'auto', 'on'].contains(j['torchMode']) ? j['torchMode'] as String : 'off',
        exposureEv: ((j['exposureEv'] as num?)?.toDouble() ?? 0).clamp(-4.0, 4.0).toDouble(),
        camResolution: ['medium', 'high', 'veryHigh', 'ultraHigh', 'max'].contains(j['camResolution'])
            ? j['camResolution'] as String
            : 'ultraHigh',
        storeMaxSide: ((j['storeMaxSide'] as num?)?.toInt() ?? 1200).clamp(400, 3000).toInt(),
        learnDigits: (j['learnDigits'] as bool?) ?? true,
        digitNet: (j['digitNet'] as bool?) ?? true,
        digitMatcher: (j['digitMatcher'] as bool?) ?? true,
        maxJumpOn: (j['maxJumpOn'] as bool?) ?? true,
        maxJumpFactor: ((j['maxJumpFactor'] as num?) ?? 4).toDouble(),
        maxJumpFixed: ((j['maxJumpFixed'] as num?) ?? 0).toDouble(),
        githubRepo: (j['githubRepo'] as String?) ?? '',
        weatherLat: (j['weatherLat'] as num?)?.toDouble(),
        weatherLon: (j['weatherLon'] as num?)?.toDouble(),
        weatherPlace: (j['weatherPlace'] as String?) ?? '',
        p1IntervalSec: ((j['p1IntervalSec'] as num?)?.toInt() ?? 5).clamp(1, 60).toInt(),
        liveIntervalMs: ((j['liveIntervalMs'] as num?)?.toInt() ?? 300).clamp(0, 5000).toInt(),
        enhanceOcr: (j['enhanceOcr'] as bool?) ?? true,
        ocrTuning: OcrTuning.fromJson(j['ocrTuning']),
        ocrTemplates: j['ocrTemplates'] is List
            ? [for (final e in j['ocrTemplates'] as List) OcrTuning.fromJson(e)]
            : <OcrTuning>[],
        liveTolerant: (j['liveTolerant'] as bool?) ?? true,
        showSummary: (j['showSummary'] as bool?) ?? true,
        chartReadDays: ((j['chartReadDays'] as num?)?.toInt() ?? 30).clamp(1, 36500).toInt(),
        chartBarDays: ((j['chartBarDays'] as num?)?.toInt() ?? 30).clamp(1, 36500).toInt(),
        statDays: ((j['statDays'] as num?)?.toInt() ?? 30).clamp(1, 36500).toInt(),
        liveAgree: ((j['liveAgree'] as num?)?.toInt() ?? 3).clamp(2, 6).toInt(),
        themeMode: (j['themeMode'] as String?) ?? 'system',
        themeVer: 1,
        themeId: (j['themeId'] as String?) ?? _oldTheme(j),
        styleId: (j['styleId'] as String?) ?? '',
        haUrl: (j['haUrl'] as String?) ?? '',
        haToken: (j['haToken'] as String?) ?? '',
        amoled: (j['amoled'] as bool?) ?? false,
        effects: (j['effects'] as bool?) ?? true,
        frameCx: (j['frameCx'] as num?)?.toDouble() ?? 0.5,
        frameCy: (j['frameCy'] as num?)?.toDouble() ?? 0.5,
        frameW: (j['frameW'] as num?)?.toDouble() ?? 0.88,
      );

  static Future<Settings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final s = prefs.getString('settings');
    if (s == null) return Settings.defaults();
    try {
      return Settings.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return Settings.defaults();
    }
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('settings', jsonEncode(toJson()));
  }
}
