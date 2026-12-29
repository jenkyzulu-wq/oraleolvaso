import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Home Assistant hiba, a felhasználónak megmutatható szöveggel.
class HaException implements Exception {
  final String message;
  const HaException(this.message);
  @override
  String toString() => message;
}

/// Kapcsolat egy Home Assistant példánnyal hosszú élettartamú hozzáférési tokennel.
///
/// Az értéket a REST API írja (input_number.set_value). A segéd változót a WebSocket API
/// hozza létre (input_number/create) – ehhez adminisztrátor felhasználó tokenje kell.
class HaService {
  final Uri base;
  final String token;
  static const Duration timeout = Duration(seconds: 10);

  HaService._(this.base, this.token);

  factory HaService(String url, String token) {
    var u = url.trim();
    if (u.isEmpty || token.trim().isEmpty) {
      throw const HaException('Add meg a Home Assistant címét és tokenjét a Beállításokban.');
    }
    if (!u.contains('://')) u = 'http://$u';
    u = u.replaceFirst(RegExp(r'/+$'), '').replaceFirst(RegExp(r'/api$'), '');
    final uri = Uri.tryParse(u);
    if (uri == null || uri.host.isEmpty || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw HaException('Érvénytelen Home Assistant cím: $url');
    }
    return HaService._(uri, token.trim());
  }

  Uri _uri(String path) => base.replace(path: '${base.path}$path');

  Map<String, String> get _headers =>
      {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'};

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on HaException {
      rethrow;
    } on TimeoutException {
      throw const HaException('A Home Assistant nem válaszol (időtúllépés).');
    } on SocketException {
      throw const HaException('A Home Assistant nem érhető el. Ellenőrizd a címet és a hálózatot.');
    } on HandshakeException {
      throw const HaException('A biztonságos (https) kapcsolat nem jött létre.');
    } on WebSocketException {
      throw const HaException('A Home Assistant WebSocket kapcsolata nem jött létre.');
    } on http.ClientException {
      throw const HaException('A Home Assistant nem érhető el. Ellenőrizd a címet és a hálózatot.');
    } on FormatException {
      throw const HaException('A cím nem Home Assistantként válaszolt.');
    }
  }

  void _check(http.Response r) {
    if (r.statusCode == 401) throw const HaException('A token érvénytelen.');
    if (r.statusCode < 200 || r.statusCode > 299) {
      throw HaException('Home Assistant hiba: HTTP ${r.statusCode}');
    }
  }

  /// Az entitás állapota; null, ha nincs ilyen.
  Future<Map<String, dynamic>?> state(String entityId) => _guard(() async {
        final r = await http.get(_uri('/api/states/$entityId'), headers: _headers).timeout(timeout);
        if (r.statusCode == 404) return null;
        _check(r);
        return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      });

  Future<void> setValue(String entityId, double value) => _guard(() async {
        final r = await http
            .post(_uri('/api/services/input_number/set_value'),
                headers: _headers, body: jsonEncode({'entity_id': entityId, 'value': value}))
            .timeout(timeout);
        _check(r);
      });

  /// Hitelesített WebSocket munkamenet; a [body] parancsokat küldhet a kapott függvénnyel.
  Future<T> _socket<T>(
      Future<T> Function(Future<Object?> Function(Map<String, Object?>) send) body) {
    return _guard(() async {
      final url = _uri('/api/websocket').replace(scheme: base.scheme == 'https' ? 'wss' : 'ws');
      final ws = await WebSocket.connect(url.toString()).timeout(timeout);
      final messages = StreamIterator<dynamic>(ws);
      Future<Map<String, dynamic>> next() async {
        if (!await messages.moveNext().timeout(timeout)) {
          throw const HaException('A Home Assistant bontotta a kapcsolatot.');
        }
        return jsonDecode(messages.current as String) as Map<String, dynamic>;
      }

      try {
        final hello = await next();
        if (hello['type'] != 'auth_required') {
          throw const HaException('A cím nem Home Assistantként válaszolt.');
        }
        ws.add(jsonEncode({'type': 'auth', 'access_token': token}));
        final auth = await next();
        if (auth['type'] != 'auth_ok') throw const HaException('A token érvénytelen.');

        var id = 0;
        return await body((command) async {
          final commandId = ++id;
          ws.add(jsonEncode({'id': commandId, ...command}));
          while (true) {
            final m = await next();
            if (m['id'] != commandId || m['type'] != 'result') continue;
            if (m['success'] == true) return m['result'];
            final error = m['error'];
            if (error is Map && error['code'] == 'unauthorized') {
              throw const HaException(
                  'A segéd változó létrehozásához adminisztrátor felhasználó tokenje kell.');
            }
            throw HaException('Home Assistant hiba: ${error is Map ? error['message'] : error}');
          }
        });
      } finally {
        unawaited(messages.cancel());
        unawaited(ws.close().then<void>((_) {}, onError: (Object _) {}));
      }
    });
  }

  /// A token felhasználójának neve, és hogy adminisztrátor-e.
  Future<({String name, bool admin})> currentUser() => _socket((send) async {
        final u = await send({'type': 'auth/current_user'}) as Map<String, dynamic>;
        return (name: '${u['name'] ?? ''}', admin: u['is_admin'] == true);
      });

  /// Szám típusú segéd változó (input_number) létrehozása; az entitás azonosítóját adja.
  Future<String> createNumber({
    required String name,
    required double max,
    required double step,
    required String unit,
    required String icon,
  }) =>
      _socket((send) async {
        final item = await send({
          'type': 'input_number/create',
          'name': name,
          'min': 0,
          'max': max,
          'step': step,
          'mode': 'box',
          'unit_of_measurement': unit,
          'icon': icon,
        }) as Map<String, dynamic>;
        final id = item['id'] as String;
        // a HA ütközésnél számozza az entitást, ezért a nyilvántartásból olvassuk ki
        final entries = await send({'type': 'config/entity_registry/list'}) as List<dynamic>;
        for (final e in entries) {
          if (e is Map && e['platform'] == 'input_number' && e['unique_id'] == id) {
            return e['entity_id'] as String;
          }
        }
        return 'input_number.$id';
      });

  static const _accents = {
    'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e',
    'í': 'i', 'ì': 'i', 'î': 'i', 'ó': 'o', 'ò': 'o', 'ö': 'o', 'ő': 'o', 'ô': 'o',
    'ú': 'u', 'ù': 'u', 'ü': 'u', 'ű': 'u', 'û': 'u', 'ß': 'ss', 'č': 'c', 'ć': 'c',
    'š': 's', 'ž': 'z', 'ł': 'l', 'ñ': 'n', 'ç': 'c', 'ș': 's', 'ț': 't', 'ř': 'r',
  };

  /// A Home Assistant elnevezéséhez igazodó azonosító (ékezet nélkül, aláhúzásokkal).
  static String slug(String text) {
    final b = StringBuffer();
    for (final rune in text.toLowerCase().runes) {
      final c = String.fromCharCode(rune);
      b.write(_accents[c] ?? c);
    }
    return b
        .toString()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
  }

  /// A beírt névhez tartozó entitás (teljes "input_number.x" azonosító is megadható).
  static String entityIdFor(String name) {
    final t = name.trim();
    if (t.startsWith('input_number.')) return 'input_number.${slug(t.substring(13))}';
    return 'input_number.${slug(t)}';
  }
}
