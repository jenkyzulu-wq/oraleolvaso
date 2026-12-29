// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../build_info.dart';
import '../services/update_service.dart';
import '../control_style.dart';

/// Névjegy: verzió, fordítási dátum, GitHub kapcsolat és frissítés keresése a GitHub kiadásokból.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  late final TextEditingController _repo;
  bool _checking = false;
  String? _error;
  UpdateInfo? _info;
  bool _downloading = false;
  bool _cancelDownload = false;
  double? _progress;
  bool _installStarted = false;

  @override
  void initState() {
    super.initState();
    _repo = TextEditingController(
        text: context.read<AppState>().settings.githubRepo.isEmpty
            ? kGithubRepo
            : context.read<AppState>().settings.githubRepo);
  }

  @override
  void dispose() {
    _repo.dispose();
    super.dispose();
  }

  Future<void> _open(String url) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok) messenger.showSnackBar(const SnackBar(content: Text('Nem sikerült megnyitni a hivatkozást.')));
  }

  /// Letölti az új APK-t az app ideiglenes mappájába, majd elindítja a telepítést. A letöltött
  /// fájl az új verzió első indításakor törlődik.
  Future<void> _updateNow(UpdateInfo info) async {
    if (_downloading) return;
    setState(() {
      _downloading = true;
      _cancelDownload = false;
      _progress = 0;
      _error = null;
      _installStarted = false;
    });
    try {
      final apk = await UpdateService.download(
        info,
        onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        },
        cancel: () => _cancelDownload,
      );
      if (!mounted) return;
      await UpdateService.install(apk);
      if (mounted) setState(() => _installStarted = true);
    } on UpdateException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'A frissítés nem sikerült: $e');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _check() async {
    final app = context.read<AppState>();
    final repo = UpdateService.normalizeRepo(_repo.text);
    if (repo == null) {
      setState(() {
        _info = null;
        _error = 'Adj meg egy GitHub repót, pl. nev/oraleolvaso vagy a teljes github.com címet.';
      });
      return;
    }
    app.settings.githubRepo = repo;
    _repo.text = repo;
    await app.saveSettings();
    if (!mounted) return;
    setState(() {
      _checking = true;
      _error = null;
      _info = null;
    });
    try {
      final info = await UpdateService.latest(repo);
      if (mounted) setState(() => _info = info);
    } on UpdateException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final repo = UpdateService.normalizeRepo(_repo.text);
    final info = _info;
    final newer = info != null && UpdateService.isNewer(info.tag, kAppVersion);

    Widget row(IconData icon, String title, String value) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(value),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Névjegy')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: Column(
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Icon(Icons.speed, size: 40, color: scheme.onPrimaryContainer),
                ),
                const SizedBox(height: 12),
                Text('Óraleolvasó', style: theme.textTheme.headlineSmall),
                Text('Gáz-, víz- és villanyóra leolvasó', style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
          const SizedBox(height: 16),
          row(Icons.tag, 'Verzió', kAppVersion),
          row(Icons.build_circle_outlined, 'Az APK fordításának ideje', buildTimeText),
          row(Icons.history, 'A forráskód összeállításának ideje', kSourceStamp),
          const Divider(height: 32),
          Text('GitHub', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _repo,
            keyboardType: TextInputType.url,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Repó (tulajdonos/név)',
              helperText: 'A frissítéseket a repó legfrissebb nyilvános kiadásából (Release) keresi.',
              helperMaxLines: 2,
              prefixIcon: Icon(Icons.code),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: repo == null ? null : () => _open('https://github.com/$repo'),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Megnyitás GitHubon'),
              ),
              FilledButton.icon(
                onPressed: _checking ? null : _check,
                icon: _checking
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.system_update),
                label: const Text('Frissítés keresése'),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline, color: scheme.error, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_error!, style: TextStyle(color: scheme.error))),
                ],
              ),
            ),
          if (info != null)
            StyledCard(
              margin: const EdgeInsets.only(top: 12),
              color: newer ? scheme.primaryContainer : null,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(newer ? Icons.new_releases : Icons.check_circle_outline),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            newer ? 'Új verzió érhető el: ${info.tag}' : 'A legfrissebb verziót használod.',
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text([
                      'Legfrissebb kiadás: ${info.name}',
                      if (info.published != null) DateFormat('yyyy.MM.dd HH:mm').format(info.published!),
                    ].join('  ·  '), style: theme.textTheme.bodySmall),
                    if (info.notes.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(info.notes.trim(), maxLines: 8, overflow: TextOverflow.fade),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (newer && info.apkUrl != null)
                          FilledButton.icon(
                            onPressed: _downloading ? null : () => _updateNow(info),
                            icon: const Icon(Icons.system_update_alt),
                            label: Text(info.apkBytes == null
                                ? 'Frissítés letöltése és telepítése'
                                : 'Frissítés letöltése és telepítése (${(info.apkBytes! / 1048576).toStringAsFixed(0)} MB)'),
                          ),
                        OutlinedButton(
                          onPressed: () => _open(info.pageUrl),
                          child: const Text('Kiadás oldala'),
                        ),
                      ],
                    ),
                    if (_downloading)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Row(children: [
                          Expanded(child: LinearProgressIndicator(value: _progress)),
                          const SizedBox(width: 8),
                          Text(_progress == null ? '' : '${(_progress! * 100).round()}%'),
                          TextButton(
                            onPressed: () => setState(() => _cancelDownload = true),
                            child: const Text('Mégse'),
                          ),
                        ]),
                      ),
                    if (_installStarted)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('A telepítő elindult. Erősítsd meg az Android kérdését; az új verzió első '
                            'indításakor a letöltött fájl törlődik.',
                            style: theme.textTheme.bodySmall),
                      ),
                    if (newer && info.apkUrl != null && !_downloading && !_installStarted)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Az app letölti az új verziót, és elindítja a telepítést; az adataid megmaradnak. '
                          'Első alkalommal az Android az „ismeretlen alkalmazások telepítése” engedélyt kéri '
                          'az Óraleolvasónak. A letöltött fájl az új verzió első indításakor törlődik.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const Divider(height: 32),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.description_outlined),
            title: const Text('Nyílt forrású licencek'),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Óraleolvasó',
              applicationVersion: kAppVersion,
            ),
          ),
        ],
      ),
    );
  }
}
