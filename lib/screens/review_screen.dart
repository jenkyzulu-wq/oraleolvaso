
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../services/digit_learning.dart';
import '../services/serial_finder.dart';
import '../widgets/fx.dart';
import '../widgets/reading_image.dart';
import '../widgets/odometer.dart';
import '../widgets/reading_summary.dart';
import 'home_screen.dart' show dateTimeFmt;
import 'meter_edit_screen.dart';

/// Egy leolvasás ellenőrzése: egy képernyőre kifér, görgetés nélkül.
/// A kép tölti ki a maradék helyet; az AI csak a gomb megnyomására fut.
class ReviewScreen extends StatefulWidget {
  final int readingId;
  const ReviewScreen({super.key, required this.readingId});

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  final _ctrl = TextEditingController();
  bool _touched = false;
  bool _saving = false;

  /// Ennyi magasság alatt (pl. fekvő tájolás) a tartalom görgethető lesz.
  static const double _minFitHeight = 600;
  static const double _eps = 1e-6;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _setText(String t) {
    _touched = true;
    _ctrl.text = t;
  }

  double? _parse() => double.tryParse(_ctrl.text.trim().replaceAll(',', '.'));

  String _inputFmt(double v, Meter? m) => v.toStringAsFixed(m?.decDigits ?? 3);

  Future<void> _typeValue(Meter? m) async {
    final c = TextEditingController(text: _ctrl.text);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Érték beírása'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: m == null ? 'Mérőállás' : 'Mérőállás (${m.unit})'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Mégsem')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    );
    final text = c.text.trim().replaceAll(',', '.');
    c.dispose();
    if (ok == true && double.tryParse(text) != null) _setText(text);
  }

  /// Dupla koppintás ellen: mentés közben (a felugró érték alatt is) nem indul újabb mentés.
  Future<void> _save(AppState app, Reading r) async {
    if (_saving) return;
    _saving = true;
    try {
      await _doSave(app, r);
    } finally {
      _saving = false;
    }
  }

  Future<void> _doSave(AppState app, Reading r) async {
    final v = _parse();
    if (v == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Adj meg egy érvényes számot')));
      return;
    }
    if (r.meterId == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Válaszd ki, melyik óra ez')));
      return;
    }
    final prev = app.lastConfirmed(r.meterId, before: r.takenAt, excludeId: r.id);
    if (prev != null && v < prev.value!) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Kisebb, mint az előző'),
          content: Text(
              'Az előző jóváhagyott érték ${prev.value}, az újonnan megadott $v kisebb. '
              'Biztosan ezt mented?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Mégsem')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Mentés')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await app.confirm(r, v);
    final meter = app.meterById(r.meterId);
    var popped = false;
    if (mounted && meter != null && prev != null) {
      // a növekedés az előző jóváhagyott leolvasáshoz képest (első leolvasásnál nincs ilyen)
      final diff = v - prev.value!;
      final sign = diff < 0 ? '−' : '+';
      popped = popValue(context, '$sign${meter.format(diff.abs())} ${meter.unit}', negative: diff < 0);
    }
    // a felugró érték látszódjon, mielőtt az összefoglaló ablak megnyílik
    if (popped && app.settings.showSummary) {
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }
    if (mounted && app.settings.showSummary) await showReadingSummary(context, app, r);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete(AppState app, Reading r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Törlöd a mérést?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Mégsem')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Törlés')),
        ],
      ),
    );
    if (ok != true) return;
    await app.deleteReading(r);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _newMeter(AppState app, Reading r, {String? serial}) async {
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(
        builder: (_) => MeterEditScreen(initialBarcode: r.barcode, initialSerial: serial),
      ),
    );
    if (id != null) {
      _touched = false;
      _ctrl.clear();
      await app.assignMeter(r, id);
    }
  }

  void _showImage(Reading r) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(),
          body: InteractiveViewer(
            maxScale: 8,
            child: Center(child: ReadingImage(reading: r, fit: BoxFit.contain)),
          ),
        ),
      ),
    );
  }

  /// A leolvasás egyetlen képe (a kivágott számsor, vagy a teljes kép), az adatbázisból.
  Widget _imageArea(Reading r) {
    final label = r.imageIsCrop ? 'Kivágott számsor' : 'Kép';
    return GestureDetector(
      onTap: () => _showImage(r),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: ReadingImage(reading: r, fit: r.imageIsCrop ? BoxFit.contain : BoxFit.cover),
          ),
          Positioned(
            left: 8,
            top: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 11)),
            ),
          ),
        ],
      ),
    );
  }

  /// Az AI gomb állapotai: nincs futtatva / fut / megerősítette (pipa) / eltér / hiba.
  Widget _aiButton(AppState app, Reading r, double? current) {
    final scheme = Theme.of(context).colorScheme;
    final canRun = r.meterId != null && app.settings.active != null;

    switch (r.aiStatus) {
      case 'pending':
        return Semantics(
          label: 'AI ellenőrzés folyamatban',
          child: const SizedBox(
            width: 48,
            height: 48,
            child: Padding(
              padding: EdgeInsets.all(13),
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ),
        );
      case 'done':
        if (r.aiValue == null) {
          return IconButton.filledTonal(
            tooltip: 'Az AI nem tudta kiolvasni, újra',
            icon: const Icon(Icons.help_outline),
            onPressed: canRun ? () => app.requestAi(r) : null,
          );
        }
        final agree = current != null && (r.aiValue! - current).abs() < _eps;
        if (agree) {
          return IconButton.filled(
            tooltip: 'Az AI megerősítette az értéket',
            style: IconButton.styleFrom(
              backgroundColor: scheme.tertiary,
              foregroundColor: scheme.onTertiary,
            ),
            icon: const Icon(Icons.check),
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Az AI megerősítette az értéket')),
            ),
          );
        }
        return IconButton.filledTonal(
          tooltip: 'Az AI eltérő értéket olvasott, újra',
          style: IconButton.styleFrom(
            backgroundColor: scheme.errorContainer,
            foregroundColor: scheme.onErrorContainer,
          ),
          icon: const Icon(Icons.priority_high),
          onPressed: canRun ? () => app.requestAi(r) : null,
        );
      case 'error':
        return IconButton.outlined(
          tooltip: 'AI hiba, újra',
          color: scheme.error,
          icon: const Icon(Icons.refresh),
          onPressed: canRun ? () => app.requestAi(r) : null,
        );
      default:
        return IconButton.outlined(
          tooltip: app.settings.active == null
              ? 'Nincs AI végpont beállítva'
              : (r.meterId == null ? 'Előbb válaszd ki az órát' : 'AI ellenőrzés'),
          icon: const Icon(Icons.auto_awesome),
          onPressed: canRun ? () => app.requestAi(r) : null,
        );
    }
  }

  /// Csak akkor látszik, ha az AI eltérő értéket olvasott, vagy hiba történt.
  Widget? _aiDetail(AppState app, Reading r, Meter? meter, double? current) {
    final scheme = Theme.of(context).colorScheme;
    if (r.aiStatus == 'error') {
      return Text(
        'AI hiba: ${r.aiError ?? ''}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: scheme.error, fontSize: 12),
      );
    }
    if (r.aiStatus != 'done') return null;
    if (r.aiValue == null) {
      return Text(
        'Az AI nem tudta kiolvasni${r.aiError != null ? ': ${r.aiError}' : ''}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12),
      );
    }
    final agree = current != null && (r.aiValue! - current).abs() < _eps;
    if (agree) return null;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(Icons.auto_awesome, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Az AI szerint', style: Theme.of(context).textTheme.bodySmall),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: OdometerView(
                    value: r.aiValue,
                    intDigits: meter?.intDigits ?? 5,
                    decDigits: meter?.decDigits ?? 3,
                    lcd: meter?.isLcd ?? false,
                    size: 26,
                  ),
                ),
              ],
            ),
          ),
          FilledButton.tonal(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: () => _setText(_inputFmt(r.aiValue!, meter)),
            child: const Text('Használ'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final r = app.readingById(widget.readingId);
    if (r == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('A mérés nem található')),
      );
    }
    final meter = app.meterById(r.meterId);
    final scheme = Theme.of(context).colorScheme;

    // Előtöltés: a telefonos érték (ha nincs, az AI-é). A felhasználó átírhatja.
    final suggestion = r.confirmed ? r.value : (r.localValue ?? r.aiValue);
    if (!_touched && _ctrl.text.isEmpty && suggestion != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_touched && _ctrl.text.isEmpty) {
          _ctrl.text = _inputFmt(suggestion, meter);
        }
      });
    }

    // Gyári szám javaslatok az OCR szövegből (csak ha az órának még nincs gyári száma)
    final hasSerial = meter?.serialNumber != null && meter!.serialNumber!.trim().isNotEmpty;
    final serialCands = (r.ocrText == null || r.ocrText!.isEmpty || hasSerial)
        ? const <String>[]
        : SerialFinder.candidates(r.ocrText!, exclude: [
            if (r.localRaw != null) r.localRaw!,
            if (r.barcode != null) r.barcode!,
          ]);

    final matchText = switch (r.matchMethod) {
      'barcode' => 'Azonosítva vonalkód alapján',
      'serial' => 'Azonosítva a gyári szám alapján',
      'image' => 'Azonosítva képi hasonlóság alapján (${((r.matchScore ?? 0) * 100).round()}%)',
      'manual' => 'Kézzel kiválasztva',
      _ => null,
    };

    final controls = <Widget>[
      // --- Óra kiválasztása ---
      Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<int?>(
              initialValue: meter?.id,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Óra',
                helperText: matchText,
                isDense: true,
              ),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('— nincs kiválasztva —')),
                for (final m in app.meters)
                  DropdownMenuItem<int?>(
                    value: m.id,
                    child: Text('${m.name} (${m.typeLabel})', overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) async {
                _touched = false;
                _ctrl.clear();
                await app.assignMeter(r, v);
              },
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: 'Új óra',
            icon: const Icon(Icons.add),
            onPressed: () =>
                _newMeter(app, r, serial: serialCands.isEmpty ? null : serialCands.first),
          ),
        ],
      ),

      if (r.barcode != null && meter != null && meter.barcode != r.barcode)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.qr_code, size: 18),
            label: Text('Vonalkód (${r.barcode}) hozzárendelése', overflow: TextOverflow.ellipsis),
            onPressed: () => app.assignBarcodeToMeter(meter, r.barcode!),
          ),
        ),

      // --- Gyári szám javaslatok: egy sor, vízszintesen görgethető ---
      if (serialCands.isNotEmpty)
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              const Center(
                child: Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Text('Gyári szám?', style: TextStyle(fontSize: 12)),
                ),
              ),
              for (final c in serialCands)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.tag, size: 16),
                    label: Text(c),
                    onPressed: () async {
                      if (meter != null) {
                        await app.assignSerialToMeter(meter, c);
                      } else {
                        await _newMeter(app, r, serial: c);
                      }
                    },
                  ),
                ),
            ],
          ),
        ),

      // --- Mért (offline) érték + AI gomb ---
      ListenableBuilder(
        listenable: _ctrl,
        builder: (ctx, _) {
          final current = _parse() ?? r.localValue;
          final detail = _aiDetail(app, r, meter, current);
          return Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.phone_android),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Mért érték (telefon, offline)',
                              style: Theme.of(context).textTheme.bodySmall),
                          const SizedBox(height: 2),
                          if (r.localValue != null)
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: OdometerView(
                                value: r.localValue,
                                intDigits: meter?.intDigits ?? 5,
                                decDigits: meter?.decDigits ?? 3,
                                lcd: meter?.isLcd ?? false,
                                size: 30,
                              ),
                            )
                          else
                            Text(
                              meter == null
                                  ? 'Válaszd ki az órát'
                                  : 'Nem sikerült leolvasni, állítsd be lent',
                              style: const TextStyle(fontSize: 13),
                            ),
                          if (r.localFix != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                'Tanult javítás alkalmazva (${DigitLearning.describe(r.localFix)})',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _aiButton(app, r, current),
                  ],
                ),
              ),
              if (detail != null) ...[const SizedBox(height: 6), detail],
            ],
          );
        },
      ),

      // --- Végleges érték ---
      Row(
        children: [
          Expanded(
            child: Text(
              'Végleges érték${meter != null ? ' (${meter.unit})' : ''}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          IconButton(
            tooltip: 'Beírás számokkal',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.keyboard),
            onPressed: () => _typeValue(meter),
          ),
        ],
      ),
      if (meter != null)
        ListenableBuilder(
          listenable: _ctrl,
          builder: (ctx, _) {
            final d = meter.splitDigits(_parse() ?? 0);
            return OdometerInput(
              digits: d.integer + d.decimal,
              decDigits: meter.decDigits,
              onChanged: (s) {
                final cut = s.length - meter.decDigits;
                final nv = meter.fromDigits(s.substring(0, cut), s.substring(cut));
                _setText(nv.toStringAsFixed(meter.decDigits));
              },
            );
          },
        )
      else
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('Válaszd ki az órát a számláló szerkesztéséhez.'),
        ),
      FilledButton.icon(
        icon: const Icon(Icons.check),
        label: Text(r.confirmed ? 'Módosítás mentése' : 'Jóváhagyás és mentés'),
        onPressed: () => _save(app, r),
      ),
    ];

    // Szóközök a vezérlők között
    final spaced = <Widget>[];
    for (var i = 0; i < controls.length; i++) {
      if (i > 0) spaced.add(const SizedBox(height: 8));
      spaced.add(controls[i]);
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Leolvasás'),
            Text(dateTimeFmt.format(r.takenAt), style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Törlés',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(app, r),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, cons) {
            const pad = EdgeInsets.fromLTRB(16, 4, 16, 12);
            if (cons.maxHeight >= _minFitHeight) {
              // Egy képernyő: a kép kitölti a maradék helyet.
              return Padding(
                padding: pad,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _imageArea(r)),
                    const SizedBox(height: 8),
                    ...spaced,
                  ],
                ),
              );
            }
            // Nagyon alacsony nézet (pl. fekvő tájolás): görgethető.
            return ListView(
              padding: pad,
              children: [
                SizedBox(height: 160, child: _imageArea(r)),
                const SizedBox(height: 8),
                ...spaced,
              ],
            );
          },
        ),
      ),
    );
  }
}
