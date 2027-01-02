import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../services/ha_service.dart';
import '../services/ai_service.dart';
import '../build_info.dart';
import 'about_screen.dart';
import 'style_picker_screen.dart';
import 'backup_screen.dart';
import 'digit_train_screen.dart';
import 'ocr_tune_screen.dart';
import '../services/scan_feedback.dart';
import '../settings.dart';
import '../theme.dart';
import '../control_style.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _system;
  late final TextEditingController _user;
  late final TextEditingController _userLcd;
  late final TextEditingController _timeout;
  late final TextEditingController _haUrl;
  late final TextEditingController _haToken;
  String? _haResult;
  bool _haBusy = false;
  bool _haShowToken = false;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>().settings;
    _system = TextEditingController(text: s.systemPrompt);
    _user = TextEditingController(text: s.userPrompt);
    _userLcd = TextEditingController(text: s.userPromptLcd);
    _timeout = TextEditingController(text: '${s.timeoutSec}');
    _haUrl = TextEditingController(text: s.haUrl);
    _haToken = TextEditingController(text: s.haToken);
  }

  @override
  void dispose() {
    _system.dispose();
    _user.dispose();
    _userLcd.dispose();
    _timeout.dispose();
    _haUrl.dispose();
    _haToken.dispose();
    super.dispose();
  }

  Future<void> _save(AppState app) async {
    app.settings.systemPrompt = _system.text;
    app.settings.userPrompt = _user.text;
    app.settings.userPromptLcd = _userLcd.text;
    app.settings.timeoutSec = (int.tryParse(_timeout.text) ?? 120).clamp(5, 900).toInt();
    await app.saveSettings();
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Beállítások mentve')));
    }
  }

  Future<void> _editProfile(AppState app, AiProfile? existing) async {
    final p = existing ??
        AiProfile(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          name: '',
          baseUrl: 'http://',
          model: '',
        );
    final name = TextEditingController(text: p.name);
    final url = TextEditingController(text: p.baseUrl);
    final key = TextEditingController(text: p.apiKey);
    final model = TextEditingController(text: p.model);
    var jsonMode = p.jsonMode;
    String? testResult;
    var testing = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Új AI végpont' : 'AI végpont szerkesztése'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Név')),
                TextField(
                  controller: url,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Alap URL (OpenAI-kompatibilis)',
                    helperText: 'pl. http://192.168.1.10:11434/v1',
                    helperMaxLines: 2,
                  ),
                ),
                TextField(
                    controller: key,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'API kulcs (opcionális)')),
                TextField(
                  controller: model,
                  decoration: const InputDecoration(
                      labelText: 'Modell', helperText: 'pl. qwen2.5vl:7b, gpt-4o-mini'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('JSON mód (response_format)'),
                  value: jsonMode,
                  onChanged: (v) => setD(() => jsonMode = v),
                ),
                if (testing) const LinearProgressIndicator(),
                if (testResult != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(testResult!),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final tmp = AiProfile(
                    id: p.id,
                    name: name.text,
                    baseUrl: url.text,
                    apiKey: key.text,
                    model: model.text);
                setD(() {
                  testing = true;
                  testResult = null;
                });
                try {
                  final r = await AiService.test(tmp);
                  setD(() => testResult = r);
                } catch (e) {
                  setD(() => testResult = 'Hiba: $e');
                } finally {
                  setD(() => testing = false);
                }
              },
              child: const Text('Teszt'),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Mégsem')),
            FilledButton(
              onPressed: () async {
                p.name = name.text.trim().isEmpty ? 'Végpont' : name.text.trim();
                p.baseUrl = url.text.trim();
                p.apiKey = key.text.trim();
                p.model = model.text.trim();
                p.jsonMode = jsonMode;
                if (existing == null) {
                  app.settings.profiles.add(p);
                  app.settings.activeId ??= p.id;
                }
                await app.saveSettings();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Mentés'),
            ),
          ],
        ),
      ),
    );
  }

  /// A HA mezők azonnal mentődnek, hogy a próba és a küldés a beírt értékkel menjen.
  void _storeHa(AppState app) {
    app.settings.haUrl = _haUrl.text.trim();
    app.settings.haToken = _haToken.text.trim();
    unawaited(app.settings.save());
  }

  Future<void> _haRun(Future<String> Function() action) async {
    setState(() {
      _haBusy = true;
      _haResult = null;
    });
    String result;
    try {
      result = await action();
    } catch (e) {
      result = e is HaException ? e.message : '$e';
    }
    if (mounted) {
      setState(() {
        _haBusy = false;
        _haResult = result;
      });
    }
  }

  Future<String> _haTest(AppState app) async {
    final user = await HaService(app.settings.haUrl, app.settings.haToken).currentUser();
    return user.admin
        ? 'Sikeres kapcsolat (${user.name}, adminisztrátor).'
        : 'A kapcsolat működik, de ${user.name} nem adminisztrátor: a segéd változót nem tudja létrehozni.';
  }

  Future<String> _haSend(AppState app) async {
    final meters = [
      for (final m in app.meters)
        if ((m.haName ?? '').trim().isNotEmpty) m
    ];
    if (meters.isEmpty) {
      return 'Még egy óránál sincs bekapcsolva a küldés (óra szerkesztése > Home Assistant).';
    }
    // hiányzó cím / token esetén érthető hibát ad
    HaService(app.settings.haUrl, app.settings.haToken);
    await app.syncHa(force: true);
    return [
      for (final m in meters)
        '${m.name}: ${app.haErrors[m.id] ?? 'rendben (${app.meterById(m.id)?.haEntity ?? '-'})'}'
    ].join('\n');
  }

  Widget _group(IconData icon, String title, String subtitle, List<Widget> children,
      {bool initiallyExpanded = false}) {
    return StyledCard(
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        leading: Icon(icon),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
        shape: const Border(),
        collapsedShape: const Border(),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.settings;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Beállítások'),
        actions: [
          TextButton(onPressed: () => _save(app), child: const Text('Mentés')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _group(Icons.palette_outlined, 'Megjelenés', 'Téma, világos/sötét mód, effektek', [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                  value: 'system', label: Text('Rendszer'), icon: Icon(Icons.brightness_auto)),
              ButtonSegment(
                  value: 'light', label: Text('Világos'), icon: Icon(Icons.light_mode)),
              ButtonSegment(value: 'dark', label: Text('Sötét'), icon: Icon(Icons.dark_mode)),
            ],
            selected: {s.themeMode},
            onSelectionChanged: (v) {
              s.themeMode = v.first;
              app.saveSettings();
            },
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: themeById(s.themeId).id,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Téma'),
            items: [
              for (final t in kThemes)
                DropdownMenuItem(value: t.id, child: _ThemeItem(t)),
            ],
            onChanged: (v) {
              if (v == null) return;
              s.themeId = v;
              app.saveSettings();
            },
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.widgets_outlined),
            title: const Text('Forma (kártyák, gombok)'),
            subtitle: Text(s.styleId.isEmpty
                ? 'A téma szerint (${styleFor(s).label})'
                : styleFor(s).label),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const StylePickerScreen())),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Valódi fekete (AMOLED) sötét módban'),
            value: s.amoled,
            onChanged: (v) {
              s.amoled = v;
              app.saveSettings();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Látványos effektek és animációk'),
            subtitle: const Text('Pörgő számdobok, élő háttér, átmenetek. Kikapcsolva kíméli az akkut.'),
            value: s.effects,
            onChanged: (v) {
              s.effects = v;
              app.saveSettings();
            },
          ),
          ], initiallyExpanded: true),
          _group(Icons.photo_camera_outlined, 'Kamera és mentett kép', 'Felbontás, mentett kép mérete', [
          DropdownButtonFormField<String>(
            initialValue: s.camResolution,
            decoration: const InputDecoration(labelText: 'Kamera felbontása'),
            items: const [
              DropdownMenuItem(value: 'medium', child: Text('Közepes (480p, nagyon gyors)')),
              DropdownMenuItem(value: 'high', child: Text('Magas (720p)')),
              DropdownMenuItem(value: 'veryHigh', child: Text('Nagyon magas (1080p)')),
              DropdownMenuItem(value: 'ultraHigh', child: Text('Ultra (4K, ajánlott)')),
              DropdownMenuItem(value: 'max', child: Text('Maximum (lassú)')),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() => s.camResolution = v);
              app.saveSettings();
            },
          ),
          const Padding(
            padding: EdgeInsets.only(top: 4, bottom: 8),
            child: Text(
                'Nagyobb felbontásnál a számjegyek több képpontból állnak, ez pontosabb felismerést ad, '
                'de egy mintavétel tovább tart. A felismerés a kivágott számsort az eredeti felbontásban kapja. '
                'A beállítás a kamera következő megnyitásakor lép életbe.'),
          ),
          Text('Expozíció-korrekció: ${s.exposureEv > 0 ? '+' : ''}${s.exposureEv.toStringAsFixed(1).replaceAll('.', ',')} EV'),
          Slider(
            min: -3,
            max: 3,
            divisions: 12,
            label: s.exposureEv.toStringAsFixed(1),
            value: s.exposureEv.clamp(-3.0, 3.0).toDouble(),
            onChanged: (v) => setState(() => s.exposureEv = v),
            onChangeEnd: (_) => app.saveSettings(),
          ),
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
                'Az ISO-t és a záridőt az Android kamera-API nem engedi közvetlenül állítani, ez az '
                'egyetlen közvetett szabályozás: a negatív érték sötétebb képet és rövidebb záridőt '
                'ad, így a mozgó számjegyek kevésbé mosódnak el (gyenge fényben viszont zajosabb lesz). '
                'A kamera következő megnyitásakor lép életbe.'),
          ),
          DropdownButtonFormField<int>(
            initialValue: [600, 800, 1200, 1600, 2000].contains(s.storeMaxSide) ? s.storeMaxSide : 1200,
            decoration: const InputDecoration(labelText: 'Mentett kép mérete'),
            items: const [
              DropdownMenuItem(value: 600, child: Text('Kicsi (600 képpont, legkisebb adatbázis)')),
              DropdownMenuItem(value: 800, child: Text('800 képpont')),
              DropdownMenuItem(value: 1200, child: Text('1200 képpont (ajánlott)')),
              DropdownMenuItem(value: 1600, child: Text('1600 képpont')),
              DropdownMenuItem(value: 2000, child: Text('Nagy (2000 képpont)')),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() => s.storeMaxSide = v);
              app.saveSettings();
            },
          ),
          const Padding(
            padding: EdgeInsets.only(top: 4, bottom: 8),
            child: Text(
                'Az adatbázisba csak a lekicsinyített számsor-kép kerül, a nagy felbontású csak a felismerésig él. '
                'Az AI és az utólagos felismerés is ezt a mentett képet használja, ezért ne legyen túl kicsi.'),
          ),
          ]),
          _group(Icons.sensors, 'Automatikus beolvasás', 'Egyező olvasatok, élesség, mintavétel', [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Automatikus beolvasás a kamerával'),
            subtitle: const Text(
                'A kamera nézet folyamatosan mintát vesz a keretből fotógomb nélkül; ha az '
                'olvasatok közül elég sok megegyezik, a beolvasás kész. A fotógomb továbbra is '
                'használható.'),
            value: s.liveScan,
            onChanged: (v) {
              setState(() => s.liveScan = v);
              app.saveSettings();
            },
          ),
          Text('Egyező olvasatok száma: ${s.liveAgree}'),
          Slider(
            min: 2,
            max: 6,
            divisions: 4,
            label: '${s.liveAgree}',
            value: s.liveAgree.clamp(2, 6).toDouble(),
            onChanged: (v) => setState(() => s.liveAgree = v.round()),
            onChangeEnd: (_) => app.saveSettings(),
          ),
          const Text('Több egyezés megbízhatóbb, de tovább tart. Amíg nincs elég azonos olvasat, a beolvasás folytatódik.'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Utolsó számjegy ingadozásának tűrése'),
            subtitle: const Text(
                'Gördülő utolsó számjegynél az olvasat +0,001 is egyezésnek számít, és ha az '
                'utolsó számjegy kivételével elég olvasat azonos, azt elfogadja, az utolsó '
                'számjegy a leggyakoribb lesz.'),
            value: s.liveTolerant,
            onChanged: (v) {
              setState(() => s.liveTolerant = v);
              app.saveSettings();
            },
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Csak éles képet használjon'),
            subtitle: const Text(
                'Élő beolvasásnál az életlen mintát eldobja, és újra élességet állít, '
                'így csak éles képből olvas.'),
            value: s.sharpOnly,
            onChanged: (v) {
              setState(() => s.sharpOnly = v);
              app.saveSettings();
            },
          ),
          if (s.sharpOnly) ...[
            Text('Élesség alsó határa: ${s.sharpMin}'),
            Slider(
              min: 0,
              max: 1000,
              divisions: 100,
              label: '${s.sharpMin}',
              value: s.sharpMin.clamp(0, 1000).toDouble(),
              onChanged: (v) => setState(() => s.sharpMin = v.round()),
              onChangeEnd: (_) => app.saveSettings(),
            ),
            const Text('Az életlen minták üzenetében látod a mért élességet; ha sok éles kép is '
                'elutasításra kerül, csökkentsd a határt, ha életlenből is olvas, növeld.'),
            const SizedBox(height: 8),
          ],
          Text('Szünet két mintavétel között: ${(s.liveIntervalMs / 1000).toStringAsFixed(1).replaceAll('.', ',')} mp'),
          Slider(
            min: 0,
            max: 3000,
            divisions: 30,
            label: '${(s.liveIntervalMs / 1000).toStringAsFixed(1).replaceAll('.', ',')} mp',
            value: s.liveIntervalMs.clamp(0, 3000).toDouble(),
            onChanged: (v) => setState(() => s.liveIntervalMs = v.round()),
            onChangeEnd: (_) => app.saveSettings(),
          ),
          const Text('Egy mintavétel maga is eltart egy darabig (kép készítése és felismerés), '
              'ehhez jön ez a szünet. 0-nál a lehető leggyakoribb a mintavétel, de a telefon '
              'jobban melegszik és gyorsabban fogy az akku.'),
          const SizedBox(height: 8),
          ]),
          _group(Icons.document_scanner_outlined, 'Felismerés (offline)', 'Képjavítás, hangolás, tanulás', [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Képjavítás az offline felismeréshez'),
            subtitle: const Text(
                'Kontrasztosabb, színcsatornánként szűrt képváltozatokat is felismer, és '
                'számjegyenként szavaztat. Segít a piros számjegyeknél, de mintavételenként '
                'lassabb.'),
            value: s.enhanceOcr,
            onChanged: (v) {
              setState(() => s.enhanceOcr = v);
              app.saveSettings();
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.tune),
            title: const Text('Kép- és OCR-hangolás'),
            subtitle: Text(s.ocrTuning.isDefault
                ? 'Mintakép, kézi és automatikus finomhangolás (most: alapértelmezett)'
                : 'Mintakép, kézi és automatikus finomhangolás (most: egyedi)'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const OcrTuneScreen())),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tanult számjegy-sablonok'),
            subtitle: const Text(
                'A számsort számjegyenként cellákra vágja, és az elfogadott leolvasásaidból tanult '
                'minták alapján ismeri fel. Ahol nem biztos, az ML Kit olvas (kontroll).'),
            value: s.digitMatcher,
            onChanged: (v) {
              setState(() => s.digitMatcher = v);
              app.saveSettings();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Neurális háló (gördülő és LCD számjegyek)'),
            subtitle: const Text(
                'A számjegyekre betanított, beépített háló offline olvas. Az elfogadott leolvasásaidból '
                'a telefonon tovább tanul. Ha nem biztos, a többi módszer dönt.'),
            value: s.digitNet,
            onChanged: (v) {
              setState(() => s.digitNet = v);
              app.saveSettings();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Ésszerű növekedés korlátja'),
            subtitle: const Text(
                'Az olvasat nem lehet kisebb az utolsó elfogadott értéknél, és nem lehet sokkal nagyobb sem: '
                'egy 1450,015 utáni 66666,444 tévedés. Ami kívül esik, azt eldobja.'),
            value: s.maxJumpOn,
            onChanged: (v) {
              setState(() => s.maxJumpOn = v);
              app.saveSettings();
            },
          ),
          if (s.maxJumpOn) ...[
            Text('Automatikus korlát: a napi átlag ${s.maxJumpFactor.toStringAsFixed(1).replaceAll('.', ',')}-szorosa az eltelt napokra'),
            Slider(
              min: 2,
              max: 10,
              divisions: 16,
              label: s.maxJumpFactor.toStringAsFixed(1),
              value: s.maxJumpFactor.clamp(2, 10).toDouble(),
              onChanged: (v) => setState(() => s.maxJumpFactor = v),
              onChangeEnd: (_) => app.saveSettings(),
            ),
            TextFormField(
              initialValue: s.maxJumpFixed > 0 ? '${s.maxJumpFixed}'.replaceAll('.', ',') : '',
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Fix legnagyobb növekedés (mértékegység, üres = automatikus)',
                helperText: 'Ha kitöltöd, az utolsó elfogadott érték + ez a legnagyobb elfogadott olvasat. '
                    'Az automatikus korlát legalább 1 egység, és csak 2 jóváhagyott leolvasás után működik.',
                helperMaxLines: 3,
              ),
              onChanged: (v) {
                final n = double.tryParse(v.trim().replaceAll(',', '.'));
                s.maxJumpFixed = (n != null && n > 0) ? n : 0;
              },
              onEditingComplete: () {
                app.saveSettings();
                FocusScope.of(context).unfocus();
              },
              onTapOutside: (_) => app.saveSettings(),
            ),
            const SizedBox(height: 8),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.school_outlined),
            title: const Text('Tanult számjegyek kezelése'),
            subtitle: const Text('Mintatár, tanítás a korábbi leolvasásokból, cellák javítása'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const DigitTrainScreen())),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tanulás a kézi javításokból'),
            subtitle: const Text(
                'Ha egy számjegyet rendszeresen ugyanarra javítasz (pl. a piros 6-ost 8-nak olvassa), '
                'az app a következő felismerésnél magától kijavítja. Az adatok óránként külön tárolódnak.'),
            value: s.learnDigits,
            onChanged: (v) {
              setState(() => s.learnDigits = v);
              app.saveSettings();
            },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                await app.clearLearning();
                messenger.showSnackBar(const SnackBar(content: Text('A tanult javítások törölve.')));
              },
              icon: const Icon(Icons.restart_alt),
              label: const Text('Tanult javítások törlése'),
            ),
          ),
          ]),
          _group(Icons.vibration, 'Visszajelzés és összefoglaló', 'Rezgés, hang, mentés utáni ablak', [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Összefoglaló ablak mentés után'),
            subtitle: const Text(
                'Minden jóváhagyott mérés után megmutatja, mi változott az előző méréshez '
                'képest, nőtt vagy csökkent-e a fogyasztás az utolsó napon, és hol tart az '
                'elszámolási időszak.'),
            value: s.showSummary,
            onChanged: (v) {
              setState(() => s.showSummary = v);
              app.saveSettings();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Rezgés sikeres beolvasáskor'),
            value: s.feedbackVibrate,
            onChanged: (v) {
              setState(() => s.feedbackVibrate = v);
              app.saveSettings();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Hang (pityegés) sikeres beolvasáskor'),
            subtitle: const Text('A média hangerővel szólal meg.'),
            value: s.feedbackBeep,
            onChanged: (v) {
              setState(() => s.feedbackBeep = v);
              app.saveSettings();
            },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.play_arrow),
              label: const Text('Kipróbálás'),
              onPressed: () => ScanFeedback.success(s),
            ),
          ),
          ]),
          _group(Icons.bolt_outlined, 'P1 mérő', 'Frissítési gyakoriság', [
          Text('P1 mérő frissítése: ${s.p1IntervalSec} mp'),
          Slider(
            min: 1,
            max: 60,
            divisions: 59,
            label: '${s.p1IntervalSec} mp',
            value: s.p1IntervalSec.clamp(1, 60).toDouble(),
            onChanged: (v) => setState(() => s.p1IntervalSec = v.round()),
            onChangeEnd: (_) => app.saveSettings(),
          ),
          const Text('Ilyen gyakran kérdezi le a pillanatnyi fogyasztást az óra adatlapján és a '
              'részletező ablakban. Koppintásra mindig azonnal frissül.'),
          ]),
          _group(Icons.home_outlined, 'Home Assistant', 'Mérőállások küldése a HA-ba', [
          TextField(
            controller: _haUrl,
            keyboardType: TextInputType.url,
            autocorrect: false,
            onChanged: (_) => _storeHa(app),
            decoration: const InputDecoration(
              labelText: 'Home Assistant címe',
              hintText: 'http://192.168.1.10:8123',
              prefixIcon: Icon(Icons.link),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _haToken,
            obscureText: !_haShowToken,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => _storeHa(app),
            decoration: InputDecoration(
              labelText: 'Hosszú élettartamú hozzáférési token',
              prefixIcon: const Icon(Icons.key),
              suffixIcon: IconButton(
                tooltip: _haShowToken ? 'Token elrejtése' : 'Token mutatása',
                icon: Icon(_haShowToken ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _haShowToken = !_haShowToken),
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text('Tokent a HA-ban a profilodnál készíthetsz: Biztonság > Hosszú élettartamú '
              'hozzáférési tokenek. Adminisztrátor felhasználóé legyen. Ezután az óra '
              'szerkesztésénél kapcsold be a küldést és adj nevet a változónak.'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                icon: const Icon(Icons.wifi_find),
                label: const Text('Kapcsolat kipróbálása'),
                onPressed: _haBusy ? null : () => _haRun(() => _haTest(app)),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.upload),
                label: const Text('Állások küldése most'),
                onPressed: _haBusy ? null : () => _haRun(() => _haSend(app)),
              ),
            ],
          ),
          if (_haBusy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
          if (_haResult != null)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(_haResult!)),
          ]),
          _group(Icons.smart_toy_outlined, 'AI és azonosítás', 'Végpontok, prompt, órafelismerés, finomhangolás', [
          const Text(
            'Bármilyen OpenAI-kompatibilis szerver használható (helyi Ollama, LM Studio, '
            'vLLM, vagy külső szolgáltató). A kiválasztott végpontot használja az app.',
          ),
          RadioGroup<String>(
            groupValue: s.activeId,
            onChanged: (v) {
              s.activeId = v;
              app.saveSettings();
            },
            child: Column(
              children: [
                for (final p in s.profiles)
                  RadioListTile<String>(
                    value: p.id,
                    title: Text(p.name),
                    subtitle: Text('${p.model} • ${p.baseUrl}'),
                    secondary: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                            icon: const Icon(Icons.edit),
                            onPressed: () => _editProfile(app, p)),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () {
                            s.profiles.remove(p);
                            if (s.activeId == p.id) {
                              s.activeId = s.profiles.isEmpty ? null : s.profiles.first.id;
                            }
                            app.saveSettings();
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Új végpont'),
              onPressed: () => _editProfile(app, null),
            ),
          ),
          const Divider(height: 24),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Automatikus AI ellenőrzés'),
            subtitle: const Text(
                'Alapból kikapcsolva: az AI-t a leolvasás képernyőn az AI gombbal hívhatod meg, '
                'csak ha kéred. Bekapcsolva minden új képet automatikusan ellenőriz.'),
            value: s.autoProcess,
            onChanged: (v) {
              s.autoProcess = v;
              app.saveSettings();
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _timeout,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
                labelText: 'AI időtúllépés (másodperc)', ),
          ),
          const SizedBox(height: 16),
          Text('Óra azonosítás – képi hasonlóság küszöbe: ${(s.matchThreshold * 100).round()}%'),
          Slider(
            min: 0.6,
            max: 0.95,
            divisions: 35,
            value: s.matchThreshold.clamp(0.6, 0.95).toDouble(),
            onChanged: (v) => setState(() => s.matchThreshold = v),
            onChangeEnd: (_) => app.saveSettings(),
          ),
          const Text(
            'Vonalkód esetén az azonosítás mindig pontos. Vonalkód nélkül a kép '
            'hasonlóságát hasonlítja a korábbi jóváhagyott fotókhoz; ha bizonytalan, '
            'megkérdezi.',
          ),
          const Divider(height: 24),
          const Text(
            'Helyettesítők: {{meter_name}}, {{meter_type}}, {{unit}}, {{int_digits}}, '
            '{{dec_digits}}, {{last_value}}, {{register}}. A válasznak JSON-nak kell lennie '
            '(integer_digits, decimal_digits, confidence, note).',
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _system,
            maxLines: 3,
            decoration: const InputDecoration(
                labelText: 'System prompt', ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _user,
            maxLines: 16,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
                labelText: 'Felhasználói prompt (gördülő számjegyes óra)', ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _userLcd,
            maxLines: 14,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
                labelText: 'Felhasználói prompt (LCD kijelzős óra)', ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() {
                _system.text = defaultSystemPrompt;
                _user.text = defaultUserPrompt;
                _userLcd.text = defaultUserPromptLcd;
              }),
              child: const Text('Alapértelmezett prompt visszaállítása'),
            ),
          ),
          const Divider(height: 24),
          const Text(
            'A jóváhagyott mérésekből (fotó + végleges érték) betanító adathalmazt '
            'exportálhatsz JSONL formátumban, amivel egy látó modell finomhangolható. '
            'A finomhangolt modellt utána csak add meg a végpontnál.',
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const Text('Adathalmaz exportálása'),
            onPressed: () => app.exportDataset(),
          ),
          ]),
          _group(Icons.storage_outlined, 'Adatok és névjegy', 'Mentés, visszaállítás, frissítés', [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.backup_outlined),
            title: const Text('Mentés és visszaállítás'),
            subtitle: const Text('JSON fájl a képekkel, egyből megosztható (e-mail, felhő)'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const BackupScreen())),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.info_outline),
            title: const Text('Névjegy'),
            subtitle: const Text('Óraleolvasó $kAppVersion · verzió, frissítés keresése'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const AboutScreen())),
          ),
          ]),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}


/// A témaválasztó egy sora: háttér-, fő- és kísérőszín mintája, mellette a név.
class _ThemeItem extends StatelessWidget {
  final AppTheme theme;
  const _ThemeItem(this.theme);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tones = scheme.brightness == Brightness.dark ? theme.dark : theme.light;
    return Row(
      children: [
        ExcludeSemantics(
          child: Container(
            width: 44,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tones.bg,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: scheme.outline),
              gradient: tones.backdrop == null ? null : LinearGradient(colors: tones.backdrop!),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final c in [tones.primary, tones.accent])
                  Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(child: Text(theme.name, overflow: TextOverflow.ellipsis)),
      ],
    );
  }
}
