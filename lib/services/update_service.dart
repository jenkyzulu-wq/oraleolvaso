import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class UpdateException implements Exception {
  final String message;
  const UpdateException(this.message);
  @override
  String toString() => message;
}

/// A GitHubon közzétett legfrissebb kiadás adatai.
class UpdateInfo {
  final String tag;
  final String name;
  final String notes;
  final String pageUrl;
  final String? apkUrl;
  final int? apkBytes;

  /// Az APK SHA-256 ujjlenyomata (a GitHub `digest` mezőjéből), ha elérhető.
  final String? apkSha256;
  final DateTime? published;
  const UpdateInfo({
    required this.tag,
    required this.name,
    required this.notes,
    required this.pageUrl,
    this.apkUrl,
    this.apkBytes,
    this.apkSha256,
    this.published,
  });
}

class UpdateService {
  /// Elfogadja a `tulajdonos/repo` alakot és a teljes github.com címet is; hibás bemenetre null.
  static String? normalizeRepo(String input) {
    var t = input.trim();
    t = t.replaceFirst(RegExp(r'^https?://(www\.)?github\.com/'), '');
    t = t.replaceAll(RegExp(r'\.git$'), '').replaceAll(RegExp(r'/+$'), '');
    final parts = t.split('/');
    if (parts.length < 2) return null;
    final repo = '${parts[0]}/${parts[1]}';
    return RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$').hasMatch(repo) ? repo : null;
  }

  static Future<UpdateInfo> latest(String repo) async {
    final uri = Uri.https('api.github.com', '/repos/$repo/releases/latest');
    http.Response res;
    try {
      res = await http.get(uri, headers: {
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      }).timeout(const Duration(seconds: 10));
    } on TimeoutException {
      throw const UpdateException('A GitHub nem válaszolt időben.');
    } catch (_) {
      throw const UpdateException('Nincs internetkapcsolat, vagy a GitHub nem érhető el.');
    }
    if (res.statusCode == 404) {
      throw const UpdateException(
          'Nem találtam kiadást. Ellenőrizd a repó nevét, és hogy van-e közzétett (Release) kiadás; '
          'privát repót ez a funkció nem ér el.');
    }
    if (res.statusCode == 403 || res.statusCode == 429) {
      throw const UpdateException('A GitHub átmenetileg korlátozza a lekérdezést, próbáld később.');
    }
    if (res.statusCode != 200) {
      throw UpdateException('GitHub hiba (${res.statusCode}).');
    }
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    if (j is! Map<String, dynamic>) throw const UpdateException('Váratlan GitHub válasz.');
    String? apk;
    int? bytes;
    String? sha;
    for (final a in (j['assets'] as List? ?? const [])) {
      if (a is Map && (a['name'] as String? ?? '').toLowerCase().endsWith('.apk')) {
        final u = a['browser_download_url'] as String?;
        if (u == null) continue;
        final name = (a['name'] as String).toLowerCase();
        // az univerzális APK-t részesítjük előnyben, ha több van
        if (apk == null || name.contains('release') || name.contains('universal')) {
          apk = u;
          bytes = (a['size'] as num?)?.toInt();
          final dg = a['digest'] as String?;
          sha = (dg != null && dg.startsWith('sha256:')) ? dg.substring(7).toLowerCase() : null;
        }
      }
    }
    return UpdateInfo(
      tag: (j['tag_name'] as String?) ?? '',
      name: (j['name'] as String?)?.trim().isNotEmpty == true ? j['name'] as String : (j['tag_name'] as String? ?? ''),
      notes: (j['body'] as String?) ?? '',
      pageUrl: (j['html_url'] as String?) ?? 'https://github.com/$repo/releases',
      apkUrl: apk,
      apkBytes: bytes,
      apkSha256: sha,
      published: DateTime.tryParse((j['published_at'] as String?) ?? '')?.toLocal(),
    );
  }

  static List<int> _parts(String v) {
    final m = RegExp(r'\d+').allMatches(v.split('+').first.split('-').first);
    return [for (final x in m) int.parse(x.group(0)!)];
  }

  /// Igaz, ha a [tag] (pl. `v0.2.0`) magasabb verzió, mint az [current] (pl. `0.1.0`).
  static bool isNewer(String tag, String current) {
    final a = _parts(tag), b = _parts(current);
    for (var i = 0; i < 4; i++) {
      final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  // ---- Letöltés és telepítés az alkalmazásból ----

  static Future<Directory> _updateDir() async {
    final tmp = await getTemporaryDirectory();
    final d = Directory(p.join(tmp.path, 'update'));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// A korábban letöltött frissítő APK-k törlése. Az alkalmazás indulásakor fut: a telepítés
  /// után az új verzió első indításakor eltűnik a letöltött fájl.
  static Future<void> cleanup() async {
    try {
      final tmp = await getTemporaryDirectory();
      final d = Directory(p.join(tmp.path, 'update'));
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }

  /// Az APK letöltése az alkalmazás ideiglenes mappájába. A [onProgress] 0..1 értéket kap
  /// (ismeretlen méretnél null). A [cancel] igazra állításával megszakítható. Ellenőrzi a méretet
  /// és, ha a GitHub megadta, az SHA-256 ujjlenyomatot. Hiba vagy megszakítás esetén törli a fájlt.
  static Future<File> download(UpdateInfo info,
      {void Function(double? progress)? onProgress, bool Function()? cancel}) async {
    final url = info.apkUrl;
    if (url == null) throw const UpdateException('A kiadáshoz nincs APK csatolva.');
    await cleanup();
    final dir = await _updateDir();
    final file = File(p.join(dir.path, 'oraleolvaso-${info.tag.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '')}.apk'));
    final part = File('${file.path}.part');
    final client = http.Client();
    IOSink? sink;
    try {
      final res = await client.send(http.Request('GET', Uri.parse(url))).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw UpdateException('A letöltés nem sikerült (HTTP ${res.statusCode}).');
      final total = res.contentLength ?? info.apkBytes;
      sink = part.openWrite();
      var got = 0;
      await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
        if (cancel?.call() == true) throw const UpdateException('A letöltés megszakítva.');
        sink.add(chunk);
        got += chunk.length;
        onProgress?.call(total == null || total <= 0 ? null : (got / total).clamp(0.0, 1.0).toDouble());
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (info.apkBytes != null && got != info.apkBytes) {
        throw const UpdateException('A letöltött fájl mérete nem egyezik, próbáld újra.');
      }
      if (info.apkSha256 != null) {
        final digest = await sha256.bind(part.openRead()).first;
        if (digest.toString() != info.apkSha256) {
          throw const UpdateException('A letöltött APK ellenőrző összege nem egyezik, nem telepítem.');
        }
      }
      await part.rename(file.path);
      return file;
    } on UpdateException {
      await _quietDelete(part);
      rethrow;
    } on TimeoutException {
      await _quietDelete(part);
      throw const UpdateException('A letöltés megszakadt (időtúllépés).');
    } catch (_) {
      await _quietDelete(part);
      throw const UpdateException('A letöltés nem sikerült. Ellenőrizd az internetkapcsolatot.');
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      client.close();
    }
  }

  static Future<void> _quietDelete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// A letöltött APK telepítésének indítása (az Android telepítő megerősítést kér). Első
  /// alkalommal az Android az „ismeretlen alkalmazások telepítése” engedélyt kéri az appnak.
  static Future<void> install(File apk) async {
    final r = await OpenFilex.open(apk.path, type: 'application/vnd.android.package-archive');
    switch (r.type) {
      case ResultType.done:
        return;
      case ResultType.permissionDenied:
        throw const UpdateException(
            'Engedélyezd az Óraleolvasónak az ismeretlen alkalmazások telepítését (a megnyíló beállításban), '
            'majd nyomd meg újra a frissítést.');
      case ResultType.noAppToOpen:
        throw const UpdateException('Nincs telepítő, amely megnyitná az APK-t.');
      default:
        throw UpdateException('A telepítő nem indult el: ${r.message}');
    }
  }
}
