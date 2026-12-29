import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import '../services/p1_service.dart';
import '../widgets/lcd.dart';
import '../widgets/reading_summary.dart';
import '../control_style.dart';

/// Kézi leolvasás a helyi hálózati P1 mérőről. A kijelző úgy néz ki és úgy viselkedik,
/// mint egy valódi LCD-s villanyóra: a regiszterek (1.8.0, 1.8.1, 1.8.2, 2.8.0 ...) egymás
/// után váltakoznak, léptethetők vagy megállíthatók. Mentéskor az óra beállított
/// mezője kerül jóváhagyott mérésként az adatbázisba.
class P1ReadScreen extends StatefulWidget {
  final int meterId;
  const P1ReadScreen({super.key, required this.meterId});

  @override
  State<P1ReadScreen> createState() => _P1ReadScreenState();
}

class _P1ReadScreenState extends State<P1ReadScreen> {
  P1Data? _data;
  String? _error;
  bool _loading = true;
  bool _saving = false;
  bool _auto = true; // a kijelző magától lép a következő regiszterre
  int _page = 0;
  Timer? _cycle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _cycle = Timer.periodic(const Duration(seconds: 4), (_) {
      final d = _data;
      final m = context.read<AppState>().meterById(widget.meterId);
      if (!_auto || d == null || m == null || !mounted) return;
      final n = d.pages(m).length;
      if (n > 1) setState(() => _page = (_page + 1) % n);
    });
  }

  @override
  void dispose() {
    _cycle?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final m = context.read<AppState>().meterById(widget.meterId);
    if (m == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (data, _) = await P1Service.readValue(m);
      if (!mounted) return;
      final pages = data.pages(m);
      // a beállított regiszterrel indul a kijelző
      final start = pages.indexWhere((p) => p.field == m.p1Field);
      setState(() {
        _data = data;
        _page = start < 0 ? 0 : start;
        _loading = false;
      });
    } on P1Exception catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  void _step(int dir, int n) {
    HapticFeedback.selectionClick();
    setState(() {
      _auto = false;
      _page = (_page + dir + n) % n;
    });
  }

  Future<void> _save(AppState app, Meter m) async {
    final data = _data;
    if (data == null) return;
    final v = data.number(m.p1Field);
    if (v == null) return;
    setState(() => _saving = true);
    final r = await app.saveP1Reading(m, v, note: 'P1 (kézi): ${m.p1Field}');
    if (!mounted) return;
    setState(() => _saving = false);
    if (app.settings.showSummary) await showReadingSummary(context, app, r);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final m = app.meterById(widget.meterId);
    if (m == null) return Scaffold(appBar: AppBar(), body: const SizedBox());
    final theme = Theme.of(context);
    final data = _data;
    final pages = data?.pages(m) ?? const <P1Page>[];
    final page = pages.isEmpty ? null : pages[_page.clamp(0, pages.length - 1).toInt()];
    final value = page == null ? null : data!.number(page.field);
    final saveValue = data?.number(m.p1Field);

    int intDigits = 5;
    if (value != null && page != null) {
      final len = value.abs().floor().toString().length;
      intDigits = len > 5 ? len : 5;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('${m.name}: P1 leolvasás'),
        actions: [
          IconButton(
            tooltip: 'Újra lekérdezés',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading && data == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_error != null)
            StyledCard(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(Icons.wifi_off, color: theme.colorScheme.onErrorContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(_error!,
                          style: TextStyle(color: theme.colorScheme.onErrorContainer)),
                    ),
                  ],
                ),
              ),
            ),
          if (page != null) ...[
            GestureDetector(
              onTap: () => setState(() => _auto = !_auto),
              onHorizontalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v.abs() > 120) _step(v < 0 ? 1 : -1, pages.length);
              },
              child: LcdPanel(
                value: value,
                intDigits: intDigits,
                decDigits: page.decimals,
                code: page.code,
                unit: page.unit,
                tariff: page.tariff,
                page: _page,
                pages: pages.length,
                title: m.serialNumber != null && m.serialNumber!.isNotEmpty
                    ? 'P1  ·  ${m.serialNumber}'
                    : 'P1  ·  ${m.name}',
                footer: _auto ? 'automatikus léptetés  ·  koppints a megállításhoz' : 'megállítva  ·  koppints a folytatáshoz',
                digitSize: 38,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton.filledTonal(
                  tooltip: 'Előző érték',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: pages.length > 1 ? () => _step(-1, pages.length) : null,
                ),
                Expanded(
                  child: Text(
                    page.label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Következő érték',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: pages.length > 1 ? () => _step(1, pages.length) : null,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Center(
              child: Text(
                'Lekérdezve: ${DateFormat('yyyy.MM.dd HH:mm:ss').format(data!.at)}',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
          const SizedBox(height: 20),
          if (data != null)
            StyledCard(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Mentésre kerül', style: theme.textTheme.bodySmall),
                    const SizedBox(height: 2),
                    Text(
                      saveValue == null
                          ? 'A beállított mező (${m.p1Field}) nincs a válaszban.'
                          : '${fmtNum(saveValue, 3)} ${m.unit}',
                      style: theme.textTheme.titleMedium,
                    ),
                    Text('mező: ${m.p1Field}', style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: (saveValue == null || _saving) ? null : () => _save(app, m),
            icon: const Icon(Icons.check),
            label: const Text('Mentés mérésként'),
          ),
        ],
      ),
    );
  }
}
