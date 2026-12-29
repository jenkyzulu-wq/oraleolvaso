import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models.dart';
import '../settings.dart';

class AiResult {
  final double? value;
  final String raw;
  final double? confidence;
  final String? note;
  AiResult({this.value, required this.raw, this.confidence, this.note});
}

/// OpenAI-kompatibilis chat/completions kliens (Ollama /v1, OpenAI, Gemini
/// OpenAI-kompat., OpenRouter, LM Studio, vLLM stb.).
class AiService {
  static String renderPrompt(String tpl, {Meter? meter, double? lastValue}) {
    final map = <String, String>{
      'meter_name': meter?.name ?? 'unknown',
      'meter_type': meter == null ? 'utility' : meter.typeEnglish,
      'register': (meter?.register?.trim().isNotEmpty ?? false)
          ? meter!.register!.trim()
          : 'not specified',
      'unit': meter?.unit ?? '',
      'int_digits': '${meter?.intDigits ?? 5}',
      'dec_digits': '${meter?.decDigits ?? 3}',
      'last_value':
          lastValue == null ? 'unknown' : lastValue.toStringAsFixed(meter?.decDigits ?? 3),
    };
    return tpl.replaceAllMapped(
      RegExp(r'\{\{(\w+)\}\}'),
      (m) => map[m[1]] ?? m[0]!,
    );
  }

  static Uri _endpoint(AiProfile p, String path) {
    final base = p.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base/$path');
  }

  static Map<String, String> _headers(AiProfile p) => {
        'Content-Type': 'application/json',
        if (p.apiKey.trim().isNotEmpty) 'Authorization': 'Bearer ${p.apiKey.trim()}',
      };

  /// Kapcsolat teszt: a modellek listázása.
  static Future<String> test(AiProfile p, {int timeoutSec = 15}) async {
    final resp = await http
        .get(_endpoint(p, 'models'), headers: _headers(p))
        .timeout(Duration(seconds: timeoutSec));
    if (resp.statusCode >= 300) {
      throw Exception('HTTP ${resp.statusCode}: ${_short(resp.body)}');
    }
    try {
      final j = jsonDecode(utf8.decode(resp.bodyBytes));
      final data = (j['data'] as List?) ?? const [];
      final ids = data.map((e) => e['id']).whereType<String>().take(8).join(', ');
      return 'OK. Modellek: ${ids.isEmpty ? '(nincs lista)' : ids}';
    } catch (_) {
      return 'OK (HTTP ${resp.statusCode})';
    }
  }

  static Future<AiResult> read({
    required AiProfile profile,
    required Settings settings,
    required File image,
    Meter? meter,
    double? lastValue,
  }) async {
    final bytes = await image.readAsBytes();
    final b64 = base64Encode(bytes);
    final tpl = (meter?.isLcd ?? false) ? settings.userPromptLcd : settings.userPrompt;
    final prompt = renderPrompt(tpl, meter: meter, lastValue: lastValue);

    final body = <String, dynamic>{
      'model': profile.model,
      'temperature': 0,
      'messages': [
        {'role': 'system', 'content': settings.systemPrompt},
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': prompt},
            {
              'type': 'image_url',
              'image_url': {'url': 'data:image/jpeg;base64,$b64'},
            },
          ],
        },
      ],
      if (profile.jsonMode) 'response_format': {'type': 'json_object'},
    };

    final resp = await http
        .post(_endpoint(profile, 'chat/completions'),
            headers: _headers(profile), body: jsonEncode(body))
        .timeout(Duration(seconds: settings.timeoutSec));

    if (resp.statusCode >= 300) {
      throw HttpException('HTTP ${resp.statusCode}: ${_short(resp.body)}');
    }
    final j = jsonDecode(utf8.decode(resp.bodyBytes));
    dynamic content = j['choices'][0]['message']['content'];
    if (content is List) {
      content = content.map((e) => e is Map ? (e['text'] ?? '') : '$e').join();
    }
    return parse('$content', meter);
  }

  /// A modell válaszának feldolgozása (a `<think>` blokkok és a körítés nem zavar).
  static AiResult parse(String text, Meter? meter) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) {
      return AiResult(raw: text, note: 'Nem JSON válasz');
    }
    final Map<String, dynamic> j;
    try {
      j = jsonDecode(text.substring(start, end + 1)) as Map<String, dynamic>;
    } catch (_) {
      return AiResult(raw: text, note: 'Hibás JSON');
    }
    final conf = (j['confidence'] as num?)?.toDouble();
    final note = (j['note'] as String?)?.trim();

    final ip = '${j['integer_digits'] ?? ''}'.replaceAll(RegExp(r'\s'), '');
    final dp = '${j['decimal_digits'] ?? ''}'.replaceAll(RegExp(r'\s'), '');
    if (ip.isNotEmpty) {
      final clean = RegExp(r'^\d+$');
      if (clean.hasMatch(ip) && (dp.isEmpty || clean.hasMatch(dp))) {
        final i = int.parse(ip);
        final v = dp.isEmpty ? i.toDouble() : i + int.parse(dp) / _pow10(dp.length);
        return AiResult(value: v, raw: text, confidence: conf, note: note);
      }
      return AiResult(
        raw: text,
        confidence: conf,
        note: 'Olvashatatlan számjegy: $ip,$dp ${note ?? ''}'.trim(),
      );
    }
    // tartalék: {"value": 1234.567}
    final v = j['value'];
    if (v is num) return AiResult(value: v.toDouble(), raw: text, confidence: conf, note: note);
    if (v is String) {
      final parsed = double.tryParse(v.replaceAll(',', '.'));
      if (parsed != null) return AiResult(value: parsed, raw: text, confidence: conf, note: note);
    }
    return AiResult(raw: text, confidence: conf, note: note ?? 'Nincs érték a válaszban');
  }

  static double _pow10(int n) {
    var r = 1.0;
    for (var i = 0; i < n; i++) {
      r *= 10;
    }
    return r;
  }

  static String _short(String s) => s.length > 200 ? '${s.substring(0, 200)}…' : s;
}
