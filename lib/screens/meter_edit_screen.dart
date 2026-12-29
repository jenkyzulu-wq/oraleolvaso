import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../services/ha_service.dart';
import '../services/local_ocr.dart';
import '../services/meter_matcher.dart';
import '../services/p1_service.dart';
import '../services/serial_finder.dart';
import 'home_screen.dart' show dateFmt;
import 'image_source_sheet.dart';

String _numText(double? v) =>
    v == null ? '' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString());

double? _num(String s) {
  final t = s.trim().replaceAll(' ', '').replaceAll(',', '.');
  return t.isEmpty ? null : double.tryParse(t);
}

/// Óra létrehozása / szerkesztése: minden adat és a referencia fotók.
/// Mentéskor az óra azonosítóját adja vissza.
class MeterEditScreen extends StatefulWidget {
  final Meter? meter;
  final String? initialBarcode;
  final String? initialSerial;
  const MeterEditScreen({super.key, this.meter, this.initialBarcode, this.initialSerial});

  @override
  State<MeterEditScreen> createState() => _MeterEditScreenState();
}

class _MeterEditScreenState extends State<MeterEditScreen> {
  late final TextEditingController _name;
  late final TextEditingController _unit;
  late final TextEditingController _serial;
  late final TextEditingController _location;
  late final TextEditingController _provider;
  late final TextEditingController _barcode;
  late final TextEditingController _intD;
  late final TextEditingController _decD;
  late final TextEditingController _notes;
  late final TextEditingController _price;
  late final TextEditingController _flat;
  late final TextEditingController _startVal;
  late String _type;
  late String _display;
  late final TextEditingController _register;
  late final TextEditingController _haName;
  bool _haOn = false;
  late final TextEditingController _p1Host;
  late final TextEditingController _p1Path;
  late final TextEditingController _p1Field;
  late bool _p1Auto;
  late int _phases;
  late final TextEditingController _maxA;
  DateTime? _installed;
  DateTime? _calibration;
  DateTime? _billingDate;
  int _periodMonths = 12;

  /// Új óránál a még nem mentett referencia fotók (mentéskor kerülnek az adatbázisba).
  final List<String> _pendingRefs = [];

  @override
  void initState() {
    super.initState();
    final m = widget.meter;
    _type = m?.type ?? 'gas';
    _display = m?.display ?? 'drum';
    _haName = TextEditingController(text: m?.haName ?? '');
    _haOn = (m?.haName ?? '').trim().isNotEmpty;
    _p1Host = TextEditingController(text: m?.p1Host ?? '');
    _p1Path = TextEditingController(text: m?.p1Path ?? '/api/v1/data');
    _p1Field = TextEditingController(text: m?.p1Field ?? Meter.defaultP1Field(_type));
    _p1Auto = m?.p1Auto ?? false;
    _phases = m?.phases ?? 3;
    _maxA = TextEditingController(text: _numText(m?.maxCurrentA ?? 16));
    _register = TextEditingController(text: m?.register ?? '');
    _name = TextEditingController(text: m?.name ?? '');
    _unit = TextEditingController(text: m?.unit ?? Meter.defaultUnit(_type));
    _serial = TextEditingController(text: m?.serialNumber ?? widget.initialSerial ?? '');
    _location = TextEditingController(text: m?.location ?? '');
    _provider = TextEditingController(text: m?.provider ?? '');
    _barcode = TextEditingController(text: m?.barcode ?? widget.initialBarcode ?? '');
    _intD = TextEditingController(text: '${m?.intDigits ?? 5}');
    _decD = TextEditingController(text: '${m?.decDigits ?? 3}');
    _notes = TextEditingController(text: m?.notes ?? '');
    _price = TextEditingController(text: _numText(m?.unitPrice));
    _flat = TextEditingController(text: _numText(m?.monthlyFlat));
    _startVal = TextEditingController(text: _numText(m?.billingStartValue));
    _installed = m?.installedAt;
    _calibration = m?.calibrationDue;
    _billingDate = m?.billingDate;
    _periodMonths = m?.periodMonths ?? 12;
  }

  @override
  void dispose() {
    for (final c in [
      _name, _unit, _serial, _location, _provider, _barcode, _intD, _decD, _notes,
      _price, _flat, _startVal, _register, _p1Host, _p1Path, _p1Field, _maxA, _haName,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _nullIfEmpty(String s) => s.trim().isEmpty ? null : s.trim();

  Future<void> _scanBarcode() async {
    final src = await chooseImageSource(context);
    if (src == null) return;
    final x = await ImagePicker().pickImage(source: src, maxWidth: 1600);
    if (x == null) return;
    final codes = await MeterMatcher.scanBarcodes(x.path);
    if (!mounted) return;
    if (codes.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Nem találtam vonalkódot a képen')));
    } else {
      setState(() => _barcode.text = codes.first);
    }
  }

  /// Fotóról felismert szövegből gyári szám javaslatok.
  Future<void> _suggestSerial() async {
    final src = await chooseImageSource(context);
    if (src == null) return;
    final x = await ImagePicker().pickImage(source: src, maxWidth: 2048, imageQuality: 90);
    if (x == null || !mounted) return;
    final ocr = await LocalOcr.recognize(x.path);
    final barcodes = await MeterMatcher.scanBarcodes(x.path);
    final cands = SerialFinder.candidates(ocr.text, exclude: barcodes);
    if (!mounted) return;
    if (cands.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nem találtam gyári szám jelöltet a képen')));
      return;
    }
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Melyik a gyári szám?'),
            ),
            for (final c in cands)
              ListTile(
                leading: const Icon(Icons.tag),
                title: Text(c),
                onTap: () => Navigator.pop(ctx, c),
              ),
          ],
        ),
      ),
    );
    if (picked != null) setState(() => _serial.text = picked);
  }

  Future<void> _addReference(AppState app) async {
    final src = await chooseImageSource(context);
    if (src == null) return;
    final x = await ImagePicker().pickImage(source: src, maxWidth: 1600, imageQuality: 88);
    if (x == null) return;
    final id = widget.meter?.id;
    if (id != null) {
      await app.addReferencePhoto(id, x.path);
    } else if (mounted) {
      setState(() => _pendingRefs.add(x.path));
    }
  }

  Future<void> _pickDate(DateTime? current, ValueChanged<DateTime> onPicked) async {
    final d = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
    );
    if (d != null) onPicked(d);
  }

  /// Típusváltáskor a még át nem írt alapértékeket (mértékegység, kijelző) is átállítja.
  void _changeType(String t) {
    setState(() {
      if (_unit.text.trim().isEmpty || _unit.text.trim() == Meter.defaultUnit(_type)) {
        _unit.text = Meter.defaultUnit(t);
      }
      if (_p1Field.text.trim().isEmpty || _p1Field.text.trim() == Meter.defaultP1Field(_type)) {
        _p1Field.text = Meter.defaultP1Field(t);
      }
      _type = t;
      // új villanyórák többnyire LCD-sek, a gáz- és vízórák gördülő számjegyesek
      if (widget.meter == null) _applyDisplayDefaults(t == 'electric' ? 'lcd' : 'drum');
    });
  }

  void _changeDisplay(String d) => setState(() => _applyDisplayDefaults(d));

  void _applyDisplayDefaults(String d) {
    final oldInt = _display == 'lcd' ? '6' : '5';
    final oldDec = _display == 'lcd' ? '2' : '3';
    _display = d;
    if (widget.meter != null) return;
    if (_intD.text.trim() == oldInt) _intD.text = d == 'lcd' ? '6' : '5';
    if (_decD.text.trim() == oldDec) _decD.text = d == 'lcd' ? '2' : '3';
  }

  Future<void> _testP1() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final data = await P1Service.fetchJson(_p1Host.text, _p1Path.text);
      final v = data.number(_p1Field.text.trim());
      if (!mounted) return;
      final fields = data.numericFields.keys.take(12).join(', ');
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: Icon(v == null ? Icons.warning_amber : Icons.check_circle),
          title: Text(v == null ? 'Elérhető, de a mező hiányzik' : 'Működik'),
          content: Text(v == null
              ? 'A mérő válaszolt, de a(z) "${_p1Field.text.trim()}" mező nem szám vagy nincs benne. '
                  'A válasz számmezői: $fields'
              : '${_p1Field.text.trim()} = ${v.toStringAsFixed(3)}\n\nA válasz számmezői: $fields'),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Rendben'))],
        ),
      );
    } on P1Exception catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _save(AppState app) async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Adj nevet az órának')));
      return;
    }
    final haName = _haOn ? _nullIfEmpty(_haName.text) : null;
    if (haName != null) {
      final entity = HaService.entityIdFor(haName);
      String? error;
      if (entity == 'input_number.') {
        error = 'A Home Assistant változó nevében legyen betű vagy szám';
      } else if (app.meters.any((o) =>
          o.id != widget.meter?.id &&
          (o.haName ?? '').trim().isNotEmpty &&
          (o.haEntity ?? HaService.entityIdFor(o.haName!)) == entity)) {
        error = 'Ezt a Home Assistant változót már egy másik óra használja';
      }
      if (error != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
        return;
      }
    }
    final m = widget.meter ?? Meter(name: name);
    // a küldés közben talált entitás a lista példányán van; névváltásnál újat keresünk
    final current = app.meterById(widget.meter?.id);
    m.haEntity = current != null && current.haName == haName ? current.haEntity : null;
    m.haName = haName;
    m.name = name;
    m.type = _type;
    m.display = _display;
    m.register = _display == 'lcd' ? _nullIfEmpty(_register.text) : null;
    m.unit = _unit.text.trim().isEmpty ? Meter.defaultUnit(_type) : _unit.text.trim();
    m.barcode = _nullIfEmpty(_barcode.text);
    m.intDigits = (int.tryParse(_intD.text) ?? 5).clamp(1, 10).toInt();
    m.decDigits = (int.tryParse(_decD.text) ?? 3).clamp(0, 5).toInt();
    m.serialNumber = _nullIfEmpty(_serial.text);
    m.location = _nullIfEmpty(_location.text);
    m.provider = _nullIfEmpty(_provider.text);
    m.installedAt = _installed;
    m.calibrationDue = _calibration;
    m.notes = _nullIfEmpty(_notes.text);
    m.unitPrice = _num(_price.text);
    m.monthlyFlat = _num(_flat.text);
    m.billingDate = _billingDate;
    m.periodMonths = _periodMonths;
    m.billingStartValue = _num(_startVal.text);
    m.p1Host = _type == 'water' ? null : _nullIfEmpty(_p1Host.text);
    m.p1Path = _nullIfEmpty(_p1Path.text) ?? '/api/v1/data';
    m.p1Field = _nullIfEmpty(_p1Field.text) ?? Meter.defaultP1Field(_type);
    m.p1Auto = _p1Auto && m.p1Host != null;
    m.phases = _phases;
    final ma = _num(_maxA.text);
    m.maxCurrentA = (ma == null || ma <= 0) ? 16 : ma;
    final id = await app.saveMeter(m);
    for (final path in _pendingRefs) {
      await app.addReferencePhoto(id, path);
    }
    if (!mounted) return;
    if (haName != null) {
      // a segéd változó létrehozása és az állás elküldése a képernyő bezárása után fut le
      final messenger = ScaffoldMessenger.of(context);
      unawaited(app.syncHa(force: true, onlyMeter: id).then((_) {
        final error = app.haErrors[id];
        final entity = app.meterById(id)?.haEntity;
        final text = error != null
            ? 'Home Assistant: $error'
            : entity != null
                ? 'Home Assistant rendben: $entity'
                : 'Home Assistant: add meg a címet és a tokent a Beállításokban.';
        messenger.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 6)));
      }));
    }
    Navigator.pop(context, id);
  }

  Future<void> _delete(AppState app) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Törlöd az órát?'),
        content: const Text('Az összes hozzá tartozó mérés és fotó is törlődik.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Mégsem')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Törlés')),
        ],
      ),
    );
    if (ok != true) return;
    await app.deleteMeter(widget.meter!.id!);
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  void _showImage(String path) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(),
          body: InteractiveViewer(maxScale: 8, child: Center(child: Image.file(File(path)))),
        ),
      ),
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Text(title, style: Theme.of(context).textTheme.titleMedium),
      );

  Widget _dateField(String label, DateTime? value, ValueChanged<DateTime?> onChanged) {
    return InkWell(
      onTap: () => _pickDate(value, (d) => setState(() => onChanged(d))),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          
          suffixIcon: value == null
              ? const Icon(Icons.calendar_today)
              : IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () => setState(() => onChanged(null)),
                ),
        ),
        child: Text(value == null ? '–' : dateFmt.format(value)),
      ),
    );
  }

  Widget _thumb(String path, VoidCallback onDelete) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Stack(
        children: [
          GestureDetector(
            onTap: () => _showImage(path),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.file(File(path), width: 110, height: 110, fit: BoxFit.cover),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: IconButton.filledTonal(
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              tooltip: 'Törlés',
              icon: const Icon(Icons.close),
              onPressed: onDelete,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final id = widget.meter?.id;
    final saved = id == null ? <MeterRef>[] : app.manualRefsFor(id);
    final learned = id == null ? 0 : app.learnedRefCount(id);
    final noIdentity = _barcode.text.trim().isEmpty && saved.isEmpty && _pendingRefs.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.meter == null ? 'Új óra' : 'Óra adatlapja'),
        actions: [
          if (widget.meter != null)
            IconButton(
                tooltip: 'Óra törlése',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(app)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _section('Alapadatok'),
          TextField(
            controller: _name,
            decoration: const InputDecoration(
                labelText: 'Név (pl. Konyha gázóra)', ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                  value: 'gas', label: Text('Gáz'), icon: Icon(Icons.local_fire_department)),
              ButtonSegment(value: 'water', label: Text('Víz'), icon: Icon(Icons.water_drop)),
              ButtonSegment(value: 'electric', label: Text('Villany'), icon: Icon(Icons.bolt)),
            ],
            selected: {_type},
            onSelectionChanged: (s) => _changeType(s.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _serial,
            decoration: InputDecoration(
              labelText: 'Gyári szám',
              helperText: 'Ha megadod, a leolvasáskor ez alapján is felismeri az órát.',
              helperMaxLines: 2,
              suffixIcon: IconButton(
                tooltip: 'Felismerés fotóról',
                icon: const Icon(Icons.document_scanner),
                onPressed: _suggestSerial,
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _location,
            decoration: const InputDecoration(
                labelText: 'Elhelyezés (pl. pince, konyha, kert)',
                ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _provider,
            decoration: const InputDecoration(
                labelText: 'Szolgáltató', ),
          ),

          _section('Számlap'),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                  value: 'drum', label: Text('Gördülő számjegyek'), icon: Icon(Icons.pin)),
              ButtonSegment(
                  value: 'lcd', label: Text('LCD kijelző'), icon: Icon(Icons.calculate)),
            ],
            selected: {_display},
            onSelectionChanged: (s) => _changeDisplay(s.first),
          ),
          const SizedBox(height: 12),
          if (_display == 'lcd') ...[
            TextField(
              controller: _register,
              decoration: const InputDecoration(
                labelText: 'Leolvasandó regiszter (pl. 1.8.0)',
                helperText: 'Ha az óra több értéket vált egymás után, ezt kell lefényképezni. '
                    'Az AI-nak is átadjuk. Üresen hagyható.',
                helperMaxLines: 3,
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _unit,
            decoration: const InputDecoration(
                labelText: 'Mértékegység', ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _intD,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                      labelText: _display == 'lcd' ? 'Egész számjegyek' : 'Fekete (egész) számjegyek',
                      ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _decD,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                      labelText: _display == 'lcd' ? 'Tizedes számjegyek' : 'Piros (tizedes) számjegyek',
                      ),
                ),
              ),
            ],
          ),

          _section('Elszámolás és díjak'),
          TextField(
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText:
                  'Egységár (Ft / ${_unit.text.trim().isEmpty ? 'egység' : _unit.text.trim()})',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _flat,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Havi átalány (Ft / hó)'),
          ),
          const SizedBox(height: 12),
          _dateField('Fordulónap (az elszámolási időszak kezdete)', _billingDate,
              (d) => _billingDate = d),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _periodMonths,
            decoration: const InputDecoration(labelText: 'Az elszámolási időszak hossza'),
            items: [
              for (final n in const [1, 2, 3, 4, 6, 12])
                DropdownMenuItem(
                  value: n,
                  child: Text(n == 12 ? '12 hónap (éves)' : (n == 1 ? '1 hónap (havi)' : '$n hónap')),
                ),
            ],
            onChanged: (v) => setState(() => _periodMonths = v ?? 12),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _startVal,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Mérőállás a fordulónapon (opcionális)',
              helperText: 'Ha megadod, pontosabb a fordulónap óta mért fogyasztás.',
              helperMaxLines: 2,
            ),
          ),

          if (_type == 'electric') ...[
            _section('Villamos csatlakozás'),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 1, label: Text('1 fázis')),
                ButtonSegment(value: 3, label: Text('3 fázis')),
              ],
              selected: {_phases},
              onSelectionChanged: (s) => setState(() => _phases = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _maxA,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Betáplálás fázisonként (A)',
                helperText: 'A fázisonkénti biztosíték / főkapcsoló névleges árama, pl. 16. '
                    'Rövid ideig ennél több is folyhat, a jelző akkor pirosan fénylik; '
                    'a névleges érték 90%-a fölött sárga, alatta zöld.',
                helperMaxLines: 4,
              ),
            ),
          ],

          if (_type != 'water') ...[
            _section('P1 mérő (helyi hálózat)'),
            Text(
              'Ha az óra P1 portjához csatlakozik egy hálózati P1 mérő (pl. HomeWizard P1), '
              'az app a helyi hálózaton át, fényképezés nélkül is ki tudja olvasni a '
              'mérőállást. Csak az otthoni Wi-Fi-n működik.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _p1Host,
              keyboardType: TextInputType.url,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'A P1 mérő IP címe',
                hintText: '192.168.1.50',
                prefixIcon: Icon(Icons.router),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _p1Field,
              decoration: const InputDecoration(
                labelText: 'Mérőállás mező a válaszban',
                helperText: 'Villany összes fogyasztás: total_power_import_kwh',
                helperMaxLines: 2,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final f in const [
                  ('Összes (1.8.0)', 'total_power_import_kwh'),
                  ('1. tarifa (1.8.1)', 'total_power_import_t1_kwh'),
                  ('2. tarifa (1.8.2)', 'total_power_import_t2_kwh'),
                  ('Gáz', 'total_gas_m3'),
                ])
                  ActionChip(
                    label: Text(f.$1),
                    onPressed: () => setState(() => _p1Field.text = f.$2),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _p1Path,
              decoration: const InputDecoration(
                labelText: 'Végpont',
                helperText: 'HomeWizard P1: /api/v1/data',
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Naponta egyszer automatikus lekérés'),
              subtitle: const Text(
                  'Az app megnyitásakor, illetve nyitott appnál a nap első sikeres lekérdezésekor '
                  'új mérést ment. Háttérszolgáltatás nincs: ha nem nyitod meg az appot, nem fut.'),
              value: _p1Auto,
              onChanged: _p1Host.text.trim().isEmpty ? null : (v) => setState(() => _p1Auto = v),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.wifi_find),
                label: const Text('Kapcsolat kipróbálása'),
                onPressed: _p1Host.text.trim().isEmpty ? null : _testP1,
              ),
            ),
          ],

          _section('Home Assistant'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Állás küldése a Home Assistantnak'),
            subtitle: Text(app.settings.haUrl.trim().isEmpty || app.settings.haToken.trim().isEmpty
                ? 'A címet és a tokent a Beállításokban add meg.'
                : 'Minden új jóváhagyott állás elmegy; a segéd változót az app hozza létre.'),
            value: _haOn,
            onChanged: (v) => setState(() {
              _haOn = v;
              // javaslat az óra nevéből, átírható
              if (v && _haName.text.trim().isEmpty) {
                final n = _name.text.trim().isEmpty ? '${Meter.typeLabelOf(_type)} óra' : _name.text.trim();
                _haName.text = '$n állás';
              }
            }),
          ),
          if (_haOn) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _haName,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Segéd változó neve',
                helperText: _haName.text.trim().isEmpty
                    ? 'Pl. Gázóra állás'
                    : 'Entitás: ${widget.meter?.haName == _haName.text.trim() && widget.meter?.haEntity != null ? widget.meter!.haEntity : HaService.entityIdFor(_haName.text)}',
                helperMaxLines: 3,
                prefixIcon: const Icon(Icons.home_outlined),
              ),
            ),
            if (app.haErrors[widget.meter?.id] != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(app.haErrors[widget.meter!.id]!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],

          _section('Azonosítás'),
          TextField(
            controller: _barcode,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Vonalkód',
              
              suffixIcon: IconButton(
                tooltip: 'Beolvasás fényképről',
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: _scanBarcode,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Referencia fotók', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            'Fényképezd le az órát úgy, ahogy leolvasáskor szoktad. Ha több szögből vagy '
            'fényben is felveszel egyet, az app megbízhatóbban ismeri fel. '
            'Vonalkód nélkül ezek alapján azonosítja az órát.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 110,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final r in saved) _thumb(r.path!, () => app.deleteReference(r)),
                for (final path in _pendingRefs)
                  _thumb(path, () => setState(() => _pendingRefs.remove(path))),
                InkWell(
                  onTap: () => _addReference(app),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    width: 110,
                    height: 110,
                    decoration: BoxDecoration(
                      border: Border.all(color: Theme.of(context).colorScheme.outline),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [Icon(Icons.add_a_photo), SizedBox(height: 4), Text('Új fotó')],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (learned > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '+ $learned automatikusan tanult kép a jóváhagyott mérésekből.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (noIdentity)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Vonalkód és referencia fotó nélkül az órát kézzel kell kiválasztani.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),

          _section('Egyéb'),
          _dateField('Üzembe helyezés', _installed, (d) => _installed = d),
          const SizedBox(height: 12),
          _dateField('Hitelesítés lejárata', _calibration, (d) => _calibration = d),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            maxLines: 3,
            decoration: const InputDecoration(
                labelText: 'Megjegyzés', ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            icon: const Icon(Icons.save),
            label: const Text('Mentés'),
            onPressed: () => _save(app),
          ),
        ],
      ),
    );
  }
}
