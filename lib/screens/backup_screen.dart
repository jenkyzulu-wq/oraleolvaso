import 'dart:io';

import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../services/backup_service.dart';

/// Mentés és visszaállítás: egyetlen JSON fájl (a képekkel együtt), amit egyből meg lehet osztani.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _withImages = true;
  bool _busy = false;
  String? _status;
  bool _statusIsError = false;

  static final DateFormat _fmt = DateFormat('yyyy.MM.dd HH:mm');

  String _size(int bytes) => bytes >= 1048576
      ? '${(bytes / 1048576).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).toStringAsFixed(0)} KB';

  void _say(String m, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _status = m;
      _statusIsError = error;
    });
  }

  Future<void> _backup() async {
    final app = context.read<AppState>();
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final f = await app.createBackup(withImages: _withImages);
      final size = await f.length();
      _say('Mentés kész (${_size(size)}). Válaszd ki, hová küldöd vagy hová mented.');
      await app.shareBackup(f);
    } catch (e) {
      _say('A mentés nem sikerült: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final app = context.read<AppState>();
    final picked = await FilePicker.pickFiles(type: FileType.any);
    final path = picked.isEmpty ? null : picked.first.path;
    if (path == null || !mounted) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final info = await app.inspectBackup(File(path));
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Visszaállítás'),
          content: Text(
            'Mentés ideje: ${_fmt.format(info.exportedAt)}\n'
            'Alkalmazás verziója: ${info.appVersion}\n'
            'Órák: ${info.meters}, mérések: ${info.readings}\n'
            'Képek: ${info.withImages ? 'benne vannak' : 'nincsenek benne'}\n'
            'Méret: ${_size(info.bytes)}\n\n'
            'A telefonon most lévő összes adat (órák, mérések, képek) a mentés tartalmára cserélődik. '
            'Ez nem vonható vissza.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Mégse')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Visszaállítás')),
          ],
        ),
      );
      if (ok != true) return;
      await app.restoreBackup(File(path));
      _say('Visszaállítva: ${info.meters} óra, ${info.readings} mérés.');
    } on BackupException catch (e) {
      _say(e.message, error: true);
    } catch (e) {
      _say('A visszaállítás nem sikerült: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final theme = Theme.of(context);
    final last = app.settings.lastBackupMs;

    return Scaffold(
      appBar: AppBar(title: const Text('Mentés és visszaállítás')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Az órák, a mérések, a mért állások, a tanult javítások és (ha kéred) a képek egyetlen '
            'JSON fájlba kerülnek. A fájlt egyből elküldheted e-mailben, vagy elmentheted felhőbe, '
            'a telefon tárhelyére. A beállítások és az AI kulcsa nem kerülnek bele.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('A képekkel együtt'),
            subtitle: const Text('Nagyobb fájl; kikapcsolva csak az adatok kerülnek bele.'),
            value: _withImages,
            onChanged: _busy ? null : (v) => setState(() => _withImages = v),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy ? null : _backup,
            icon: const Icon(Icons.ios_share),
            label: const Text('Mentés és megosztás'),
          ),
          const SizedBox(height: 4),
          Text(
            last == 0
                ? 'Még nem volt mentés.'
                : 'Utolsó mentés: ${_fmt.format(DateTime.fromMillisecondsSinceEpoch(last))}',
            style: theme.textTheme.bodySmall,
          ),
          const Divider(height: 32),
          OutlinedButton.icon(
            onPressed: _busy ? null : _restore,
            icon: const Icon(Icons.restore),
            label: const Text('Visszaállítás fájlból'),
          ),
          const SizedBox(height: 4),
          Text(
            'Válaszd ki a korábban mentett .json fájlt (pl. az e-mailből letöltöttet). '
            'Visszaállítás előtt megmutatja a tartalmát, és megerősítést kér.',
            style: theme.textTheme.bodySmall,
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: LinearProgressIndicator(),
            ),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(_statusIsError ? Icons.error_outline : Icons.check_circle_outline,
                      color: _statusIsError ? theme.colorScheme.error : Colors.green),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(_status!,
                        style: TextStyle(color: _statusIsError ? theme.colorScheme.error : null)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
