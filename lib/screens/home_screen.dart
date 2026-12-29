
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../services/local_ocr.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../widgets/fx.dart';
import '../widgets/led.dart';
import '../widgets/reading_image.dart';
import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import '../services/image_prep.dart';
import '../services/stats.dart';
import '../widgets/odometer.dart';
import 'camera_screen.dart';
import 'meter_detail_screen.dart';
import 'p1_read_screen.dart';
import 'meter_edit_screen.dart';
import 'meter_list_screen.dart';
import 'review_screen.dart';
import 'settings_screen.dart';
import '../control_style.dart';
import 'about_screen.dart';

final DateFormat dateTimeFmt = DateFormat('yyyy.MM.dd HH:mm');
final DateFormat dateFmt = DateFormat('yyyy.MM.dd');

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<void> _capture(BuildContext context) async {
    final nav = Navigator.of(context);
    final res = await nav.push<CaptureResult>(
      MaterialPageRoute(builder: (_) => const CameraScreen()),
    );
    if (res == null || !context.mounted) return;
    await _process(context, res.path, res.crop, value: res.value, meterId: res.meterId);
  }

  Future<void> _fromGallery(BuildContext context) async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null || !context.mounted) return;
    await _process(context, x.path, null);
  }

  Future<void> _process(BuildContext context, String path, CropFraction? crop,
      {double? value, int? meterId}) async {
    final app = context.read<AppState>();
    final nav = Navigator.of(context);
    final cancel = OcrCancel();
    final progress = ValueNotifier<String>('Feldolgozás…');
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Leolvasás folyamatban'),
          content: ValueListenableBuilder<String>(
            valueListenable: progress,
            builder: (_, text, __) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(child: ScanSpinner()),
                const SizedBox(height: 16),
                Text(text),
                const SizedBox(height: 8),
                const Text('Minden módszerrel a lehető legpontosabb értéket keresi. '
                    'Leállíthatod és kézzel is megadhatod; a talált értéket a következő képernyőn pontosíthatod.',
                    style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: cancel.cancel,
              child: const Text('Leállítás, kézi megadás'),
            ),
          ],
        ),
      ),
    );
    Reading r;
    try {
      r = await app.addPhoto(path,
          crop: crop, agreedValue: value, agreedMeterId: meterId, cancel: cancel, progress: progress);
    } finally {
      nav.pop(); // töltésjelző
      progress.dispose();
    }
    nav.push(MaterialPageRoute(builder: (_) => ReviewScreen(readingId: r.id!)));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final pending = app.unconfirmed;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Óraleolvasó'),
        actions: [
          if (app.processing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (app.pendingAiCount > 0)
            IconButton(
              tooltip: '${app.pendingAiCount} kép vár AI feldolgozásra',
              icon: Badge(
                label: Text('${app.pendingAiCount}'),
                child: const Icon(Icons.cloud_upload_outlined),
              ),
              onPressed: () => app.processPending(),
            ),
          IconButton(
            tooltip: 'Órák nyilvántartása',
            icon: const Icon(Icons.speed),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const MeterListScreen())),
          ),
          IconButton(
            tooltip: 'Kép a galériából',
            icon: const Icon(Icons.photo_library_outlined),
            onPressed: () => _fromGallery(context),
          ),
          IconButton(
            tooltip: app.updateTag == null
                ? 'Névjegy és frissítés'
                : 'Új verzió érhető el: ${app.updateTag}',
            icon: Badge(
              isLabelVisible: app.updateTag != null,
              label: const Text('új'),
              child: const Icon(Icons.info_outline),
            ),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const AboutScreen())),
          ),
          IconButton(
            tooltip: 'Beállítások',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      floatingActionButton: Pulse(
        radius: controlStyleOf(context).cardRadius,
        child: FloatingActionButton.extended(
          icon: const Icon(Icons.photo_camera),
          label: const Text('Leolvasás'),
          onPressed: () => _capture(context),
        ),
      ),
      body: AmbientBackground(
        child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        children: [
          if (pending.isNotEmpty) ...[
            const _SectionTitle('Ellenőrzésre vár'),
            for (var i = 0; i < pending.length; i++)
              Appear(
                  key: ValueKey('p${pending[i].id}'),
                  order: i,
                  child: _PendingTile(reading: pending[i])),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              const Expanded(child: _SectionTitle('Óráim')),
              TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Új óra'),
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const MeterEditScreen())),
              ),
            ],
          ),
          if (app.meters.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Még nincs óra felvéve. Adj hozzá egyet, vagy fényképezz le egy órát, '
                'és a leolvasás közben is létrehozhatod.',
              ),
            ),
          for (var i = 0; i < app.meters.length; i++)
            Appear(
                key: ValueKey('m${app.meters[i].id}'),
                order: i + pending.length + 1,
                child: Tilt(child: _MeterCard(meter: app.meters[i]))),
        ],
      ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Text(
          text,
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      );
}

class _PendingTile extends StatelessWidget {
  final Reading reading;
  const _PendingTile({required this.reading});

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final meter = app.meterById(reading.meterId);
    final guess = reading.aiValue ?? reading.localValue;
    final status = switch (reading.aiStatus) {
      'pending' => 'AI-ra vár',
      'done' => reading.aiValue != null ? 'AI kész' : 'AI: nem olvasható',
      'error' => 'AI hiba',
      _ => 'csak helyi felismerés',
    };
    return StyledCard(
      child: ListTile(
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ReadingImage(reading: reading, width: 52, height: 52),
        ),
        title: Text(meter?.name ?? 'Ismeretlen óra'),
        subtitle: Text(
          '${dateTimeFmt.format(reading.takenAt)} • $status'
          '${guess != null ? ' • ${meter?.format(guess) ?? guess}' : ''}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => ReviewScreen(readingId: reading.id!))),
      ),
    );
  }
}

class _MeterCard extends StatelessWidget {
  final Meter meter;
  const _MeterCard({required this.meter});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final stats = MeterStats(app.confirmedFor(meter.id!));
    final last = stats.last;
    // fél utolsó tizedesnél nagyobb növekmény számít fogyasztásnak
    var step = 0.5;
    for (var d = 0; d < meter.decDigits; d++) {
      step /= 10;
    }
    final consuming = (stats.sinceEarlierDay?.delta ?? 0) > step;
    return StyledCard(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => MeterDetailScreen(meterId: meter.id!))),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: scheme.primaryContainer,
                    foregroundColor: scheme.onPrimaryContainer,
                    child: Icon(meter.typeIcon),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(meter.name,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700)),
                        Text(
                          [if (meter.location != null) meter.location!, meter.unit].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (meter.hasP1)
                    IconButton(
                      tooltip: 'Leolvasás a P1 mérőről',
                      icon: const Icon(Icons.sensors),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => P1ReadScreen(meterId: meter.id!)),
                      ),
                    ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 10),
              // a számsor a kártya teljes szélességét kitölti
              if (last != null)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 76),
                    child: SizedBox(
                      width: double.infinity,
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: OdometerView(
                          value: last.value,
                          intDigits: meter.intDigits,
                          decDigits: meter.decDigits,
                          lcd: meter.isLcd,
                          size: 48,
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: last == null
                        ? Text('Még nincs jóváhagyott mérés',
                            style: Theme.of(context).textTheme.bodyMedium)
                        : _UsageLine(meter: meter, stats: stats),
                  ),
                  const SizedBox(width: 8),
                  // jobb alsó sarok: villog, ha az utolsó mérésnél volt fogyasztás
                  ConsumptionLed(active: consuming),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Az óra alatt: az utolsó egy hét napi átlaga és az utolsó mérés változása.
class _UsageLine extends StatelessWidget {
  final Meter meter;
  final MeterStats stats;
  const _UsageLine({required this.meter, required this.stats});

  @override
  Widget build(BuildContext context) {
    final growth = stats.sinceEarlierDay;
    if (growth == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme.bodyMedium;
    final bold = TextStyle(fontWeight: FontWeight.w800, color: scheme.onSurface);
    final u = meter.unit;
    final week = stats.window(7);
    // fél napnál rövidebb adatsorból a napi átlag félrevezető lenne
    final average = week != null && week.effectiveDays >= 0.5 ? week.perDay : null;
    final down = growth.delta < 0;

    return Wrap(
      spacing: 16,
      runSpacing: 2,
      children: [
        if (average != null)
          Text.rich(
            TextSpan(
              text: 'Napi átlag: ',
              children: [TextSpan(text: '${fmtShort(average, 2)} $u', style: bold)],
            ),
            style: text,
          ),
        Text.rich(
          TextSpan(
            text: 'Utolsó változás: ',
            children: [
              TextSpan(
                text: '${down ? '−' : '+'}${fmtShort(growth.delta.abs(), meter.decDigits)} $u',
                style: down ? bold.copyWith(color: scheme.error) : bold,
              ),
            ],
          ),
          style: text,
        ),
      ],
    );
  }
}
