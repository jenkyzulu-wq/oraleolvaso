import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../widgets/reading_image.dart';
import '../app_state.dart';
import '../models.dart';
import '../services/local_ocr.dart';
import '../services/meter_matcher.dart';
import 'home_screen.dart' show dateFmt;
import 'image_source_sheet.dart';
import 'meter_detail_screen.dart';
import 'meter_edit_screen.dart';
import '../control_style.dart';

/// Az órák nyilvántartása: adatlapok, referencia képek, azonosítás kipróbálása.
class MeterListScreen extends StatelessWidget {
  const MeterListScreen({super.key});

  Future<void> _testMatch(BuildContext context) async {
    final app = context.read<AppState>();
    final nav = Navigator.of(context);
    final src = await chooseImageSource(context);
    if (src == null || !context.mounted) return;
    final x = await ImagePicker().pickImage(source: src, maxWidth: 1600, imageQuality: 88);
    if (x == null || !context.mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    MatchResult res;
    try {
      final ocr = await LocalOcr.recognize(x.path);
      res = await MeterMatcher.identify(
        x.path,
        app.meters,
        app.refs,
        app.settings.matchThreshold,
        ocrText: ocr.text,
      );
    } finally {
      nav.pop();
    }
    if (!context.mounted) return;

    final matched = app.meterById(res.meterId);
    final scores = res.scores.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final thr = (app.settings.matchThreshold * 100).round();
    final how = switch (res.method) {
      'barcode' => 'Vonalkód alapján.',
      'serial' => 'A képen olvasható gyári szám alapján.',
      'image' => 'Képi hasonlóság alapján (${(res.score * 100).round()}%).',
      _ => 'Nincs egyértelmű találat: a legjobb hasonlóság a küszöb ($thr%) alatt van, '
          'vagy két óra túl közel van egymáshoz.',
    };

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(matched != null ? 'Felismert óra: ${matched.name}' : 'Nem ismertem fel'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(File(x.path), height: 140, fit: BoxFit.cover),
              ),
              const SizedBox(height: 8),
              Text(how),
              if (res.barcode != null) Text('Talált vonalkód: ${res.barcode}'),
              if (scores.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('Képi hasonlóság óránként:'),
                for (final e in scores)
                  Text('• ${app.meterById(e.key)?.name ?? '?'}: ${(e.value * 100).round()}%'),
              ] else
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('Még nincs referencia fotó, ezért képi összehasonlítás sem lehetséges.'),
                ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Rendben'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Órák nyilvántartása'),
        actions: [
          IconButton(
            tooltip: 'Azonosítás kipróbálása',
            icon: const Icon(Icons.image_search),
            onPressed: () => _testMatch(context),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Új óra'),
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const MeterEditScreen())),
      ),
      body: app.meters.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Még nincs óra felvéve. Az "Új óra" gombbal adhatod hozzá az elsőt.'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              children: [for (final m in app.meters) _MeterTile(meter: m)],
            ),
    );
  }
}

class _MeterTile extends StatelessWidget {
  final Meter meter;
  const _MeterTile({required this.meter});

  Widget _chip(BuildContext context, IconData icon, String text, {Color? color}) {
    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(icon, size: 16, color: color),
      label: Text(text, style: TextStyle(fontSize: 12, color: color)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final manualRefs = app.manualRefsFor(meter.id!).length;
    final learned = app.learnedRefCount(meter.id!);
    final readings = app.readingsFor(meter.id!).length;

    Widget? calibration;
    final due = meter.calibrationDue;
    if (due != null) {
      final days = due.difference(DateTime.now()).inDays;
      if (days < 0) {
        calibration = _chip(context, Icons.warning_amber, 'Hitelesítés lejárt (${dateFmt.format(due)})',
            color: scheme.error);
      } else if (days <= 90) {
        calibration = _chip(context, Icons.event, 'Hitelesítés $days nap múlva',
            color: Colors.orange.shade800);
      } else {
        calibration = _chip(context, Icons.event_available, 'Hitelesítés: ${dateFmt.format(due)}');
      }
    }

    final details = <String>[
      meter.typeLabel,
      meter.unit,
      '${meter.intDigits}+${meter.decDigits} számjegy',
    ].join(' • ');

    return StyledCard(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => MeterEditScreen(meter: meter))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: MeterThumb(meterId: meter.id!, icon: meter.typeIcon),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(meter.name, style: Theme.of(context).textTheme.titleMedium),
                        Text(details, style: Theme.of(context).textTheme.bodySmall),
                        if (meter.serialNumber != null) Text('Gyári szám: ${meter.serialNumber}'),
                        if (meter.location != null) Text('Hely: ${meter.location}'),
                        if (meter.provider != null) Text('Szolgáltató: ${meter.provider}'),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Grafikon és statisztika',
                    icon: const Icon(Icons.show_chart),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => MeterDetailScreen(meterId: meter.id!)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 0,
                children: [
                  _chip(context, Icons.qr_code, meter.barcode != null ? 'Vonalkód' : 'Nincs vonalkód'),
                  _chip(context, Icons.image,
                      manualRefs == 0 && learned == 0
                          ? 'Nincs referencia kép'
                          : '$manualRefs ref. kép${learned > 0 ? ' + $learned tanult' : ''}',
                      color: manualRefs == 0 && meter.barcode == null ? scheme.error : null),
                  _chip(context, Icons.history, '$readings mérés'),
                  if (calibration != null) calibration,
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
