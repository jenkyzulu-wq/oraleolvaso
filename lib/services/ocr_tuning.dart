/// Egy lépés a felismerés előtti képfeldolgozási láncban.
class OcrStep {
  /// gray | stretch | contrast | brightness | gamma | invert | threshold | otsu | blur | scale | pad
  final String type;

  /// A lépés fő paramétere (típusfüggő, lásd [meta]).
  final double a;

  /// Szöveges paraméter: gray = lum|red|green|blue, pad = auto|white|black.
  final String s;
  const OcrStep(this.type, {this.a = 0, this.s = ''});

  static const meta = <String, StepMeta>{
    'gray': StepMeta('Szürkeárnyalat', null, null, null, 'lum'),
    'stretch': StepMeta('Automatikus kontrasztnyújtás', 0, 20, 1, ''),
    'contrast': StepMeta('Kontraszt', 0.5, 3.0, 1.4, ''),
    'brightness': StepMeta('Fényerő', -100, 100, 0, ''),
    'gamma': StepMeta('Gamma', 0.4, 2.5, 1.0, ''),
    'invert': StepMeta('Inverz', null, null, null, ''),
    'threshold': StepMeta('Fekete-fehér küszöb', 1, 254, 128, ''),
    'otsu': StepMeta('Automatikus küszöb (Otsu)', null, null, null, ''),
    'blur': StepMeta('Simítás', 1, 4, 1, ''),
    'scale': StepMeta('Átméretezés magasságra (px)', 24, 200, 80, ''),
    'pad': StepMeta('Keret hozzáadása (px)', 0, 60, 24, 'auto'),
  };

  static const channelLabels = {'lum': 'szürke', 'red': 'piros', 'green': 'zöld', 'blue': 'kék'};

  factory OcrStep.fresh(String type) {
    final m = meta[type]!;
    return OcrStep(type, a: m.def ?? 0, s: m.defS);
  }

  OcrStep copyWith({double? a, String? s}) => OcrStep(type, a: a ?? this.a, s: s ?? this.s);

  String get label {
    final m = meta[type];
    final base = m?.label ?? type;
    return switch (type) {
      'gray' => '$base (${channelLabels[s] ?? s})',
      'stretch' => '$base (${a.round()}%)',
      'contrast' || 'gamma' => '$base ${a.toStringAsFixed(2)}',
      'brightness' || 'threshold' || 'scale' || 'pad' || 'blur' =>
        '$base ${a.round()}${type == 'pad' ? ' ($s)' : ''}',
      _ => base,
    };
  }

  Map<String, dynamic> toJson() => {'t': type, if (a != 0) 'a': a, if (s.isNotEmpty) 's': s};

  static OcrStep? fromJson(Object? j) {
    if (j is! Map) return null;
    final t = j['t'];
    if (t is! String || !meta.containsKey(t)) return null;
    return OcrStep(t, a: (j['a'] as num?)?.toDouble() ?? 0, s: (j['s'] as String?) ?? '');
  }
}

class StepMeta {
  final String label;
  final double? min;
  final double? max;
  final double? def;
  final String defS;
  const StepMeta(this.label, this.min, this.max, this.def, this.defS);
  bool get hasValue => min != null;
}

/// A felismerés teljes beállítása: képfeldolgozási lépések, szétválasztás a fekete
/// egész és a piros tizedes számjegyek között, felismerő motor és paraméterei.
///
/// Ha nincs egyetlen lépés sem és a szétválasztás ki van kapcsolva, a korábbi
/// viselkedés marad: az eredeti mellett négy automatikus képváltozat szavaztatása.
class OcrTuning {
  /// Sablon neve (üres = névtelen).
  final String name;

  /// Lépések az egész képre, vagy szétválasztáskor az egész (fekete) számjegyekre.
  final List<OcrStep> steps;

  /// Lépések a tizedes (piros) számjegyekre; üresen a [steps] érvényes.
  final List<OcrStep> decSteps;

  /// off | auto | manual
  final String splitMode;

  /// A határ helye a kivágás szélességének arányában (kézi módban).
  final double splitFrac;

  /// Felismerő motor: 'mlkit' | 'tesseract' | 'both'.
  final String engine;

  /// Tesseract nyelvi adat: 'eng' | 'ssd' | 'letsgodigital'.
  final String tessLang;

  /// Tesseract oldalszegmentálási mód (7 = egy sor, 8 = egy szó, 13 = nyers sor).
  final int psm;

  /// Tesseract karakter-fehérlista.
  final String whitelist;

  /// Az eredeti (javítatlan) kivágás is részt vesz a szavazásban.
  final bool useOriginal;

  const OcrTuning({
    this.name = '',
    this.steps = const [],
    this.decSteps = const [],
    this.splitMode = 'off',
    this.splitFrac = 0.7,
    this.engine = 'mlkit',
    this.tessLang = 'eng',
    this.psm = 7,
    this.whitelist = '0123456789.,',
    this.useOriginal = true,
  });

  bool get usesPipeline => steps.isNotEmpty || decSteps.isNotEmpty || splitMode != 'off';
  bool get splitOn => splitMode != 'off';

  bool get isDefault =>
      !usesPipeline && engine == 'mlkit' && tessLang == 'eng' && psm == 7 && useOriginal;

  OcrTuning copyWith({
    String? name,
    List<OcrStep>? steps,
    List<OcrStep>? decSteps,
    String? splitMode,
    double? splitFrac,
    String? engine,
    String? tessLang,
    int? psm,
    String? whitelist,
    bool? useOriginal,
  }) =>
      OcrTuning(
        name: name ?? this.name,
        steps: steps ?? this.steps,
        decSteps: decSteps ?? this.decSteps,
        splitMode: splitMode ?? this.splitMode,
        splitFrac: splitFrac ?? this.splitFrac,
        engine: engine ?? this.engine,
        tessLang: tessLang ?? this.tessLang,
        psm: psm ?? this.psm,
        whitelist: whitelist ?? this.whitelist,
        useOriginal: useOriginal ?? this.useOriginal,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'steps': [for (final s in steps) s.toJson()],
        'decSteps': [for (final s in decSteps) s.toJson()],
        'splitMode': splitMode,
        'splitFrac': splitFrac,
        'engine': engine,
        'tessLang': tessLang,
        'psm': psm,
        'whitelist': whitelist,
        'useOriginal': useOriginal,
      };

  static List<OcrStep> _steps(Object? j) {
    if (j is! List) return const [];
    return j.map(OcrStep.fromJson).whereType<OcrStep>().toList();
  }

  factory OcrTuning.fromJson(Object? j) {
    if (j is! Map) return const OcrTuning();
    final sm = j['splitMode'];
    return OcrTuning(
      name: (j['name'] as String?) ?? '',
      steps: _steps(j['steps']),
      decSteps: _steps(j['decSteps']),
      splitMode: const ['off', 'auto', 'manual'].contains(sm) ? sm as String : 'off',
      splitFrac: ((j['splitFrac'] as num?)?.toDouble() ?? 0.7).clamp(0.05, 0.95).toDouble(),
      engine: const ['mlkit', 'tesseract', 'both'].contains(j['engine']) ? j['engine'] as String : 'mlkit',
      tessLang: const ['eng', 'ssd', 'letsgodigital'].contains(j['tessLang']) ? j['tessLang'] as String : 'eng',
      psm: ((j['psm'] as num?)?.toInt() ?? 7).clamp(3, 13).toInt(),
      whitelist: (j['whitelist'] as String?) ?? '0123456789.,',
      useOriginal: (j['useOriginal'] as bool?) ?? true,
    );
  }

  /// Beépített kiinduló sablonok.
  static List<OcrTuning> get builtIns => [
        const OcrTuning(name: 'Alap (régi, többváltozatos)'),
        OcrTuning(
          name: 'Szürke, nagyítás, keret',
          engine: 'mlkit',
          useOriginal: false,
          steps: [
            OcrStep.fresh('gray'),
            OcrStep.fresh('stretch'),
            OcrStep.fresh('scale'),
            OcrStep.fresh('pad'),
          ],
        ),
        OcrTuning(
          name: 'Fekete alapon fehér számok',
          engine: 'mlkit',
          useOriginal: false,
          steps: [
            OcrStep.fresh('gray'),
            OcrStep.fresh('stretch'),
            OcrStep.fresh('invert'),
            OcrStep.fresh('scale'),
            OcrStep.fresh('pad'),
          ],
        ),
        OcrTuning(
          name: 'Fekete egész + piros tizedes (szétválasztva)',
          engine: 'mlkit',
          useOriginal: false,
          splitMode: 'auto',
          steps: [
            OcrStep.fresh('gray'),
            OcrStep.fresh('stretch'),
            OcrStep.fresh('scale'),
            OcrStep.fresh('pad'),
          ],
          decSteps: [
            const OcrStep('gray', s: 'green'),
            OcrStep.fresh('stretch'),
            OcrStep.fresh('scale'),
            OcrStep.fresh('pad'),
          ],
        ),
      ];
}
