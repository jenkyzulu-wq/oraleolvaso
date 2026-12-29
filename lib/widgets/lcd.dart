// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'fx.dart';

/// Hétszegmenses LCD kijelző a mérőállás megjelenítésére (villanyóra, digitális vízóra).
/// Szegmensek: a=fent, b=jobb felső, c=jobb alsó, d=lent, e=bal alsó, f=bal felső, g=közép.
class LcdView extends StatelessWidget {
  final double? value;
  final int intDigits;
  final int decDigits;
  final double size; // egy számjegy magassága

  /// Csak a számjegyek, keret és háttér nélkül (LcdPanel használja).
  final bool bare;

  const LcdView({
    super.key,
    required this.value,
    required this.intDigits,
    required this.decDigits,
    this.size = 32,
    this.bare = false,
  });

  static const _map = <String, String>{
    '0': 'abcdef',
    '1': 'bc',
    '2': 'abdeg',
    '3': 'abcdg',
    '4': 'bcfg',
    '5': 'acdfg',
    '6': 'acdefg',
    '7': 'abc',
    '8': 'abcdefg',
    '9': 'abcdfg',
    '–': 'g',
  };

  @override
  Widget build(BuildContext context) {
    String ints;
    String decs;
    if (value == null) {
      ints = '–' * intDigits;
      decs = '–' * decDigits;
    } else {
      final parts = value!.toStringAsFixed(decDigits).split('.');
      ints = parts[0].padLeft(intDigits, '0');
      decs = parts.length > 1 ? parts[1] : '';
    }
    final spoken =
        value == null ? 'nincs adat' : value!.toStringAsFixed(decDigits).replaceAll('.', ',');
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? const Color(0xFF3A4A3C) : const Color(0xFFC5D1BD);
    final on = dark ? const Color(0xFFD8F5D0) : const Color(0xFF1B2A1B);
    final off = on.withValues(alpha: 0.07);
    final w = size * 0.58;

    // a dob sorszáma balról: a jobbrább állók tovább pörögnek
    var order = 0;
    Widget digit(String ch) => SizedBox(
          width: w,
          height: size,
          child: _LcdDigit(ch: ch, order: order++, on: on, off: off),
        );

    final digitsRow = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final c in ints.split('')) ...[digit(c), SizedBox(width: size * 0.1)],
        if (decs.isNotEmpty)
          Container(
            width: size * 0.12,
            height: size * 0.12,
            margin: EdgeInsets.only(right: size * 0.12),
            decoration: BoxDecoration(color: on, shape: BoxShape.circle),
          ),
        for (final c in decs.split('')) ...[digit(c), SizedBox(width: size * 0.1)],
      ],
    );
    if (bare) {
      return Semantics(label: 'Mérőállás', value: spoken, child: ExcludeSemantics(child: digitsRow));
    }

    return Semantics(
      label: 'Mérőállás',
      value: spoken,
      child: ExcludeSemantics(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: size * 0.25, vertical: size * 0.18),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(size * 0.18),
            border: Border.all(color: Colors.black54, width: 1),
          ),
          child: digitsRow,
        ),
      ),
    );
  }
}

/// Egy hétszegmenses számjegy, amely megjelenéskor végigpörög a számokon, változáskor pedig
/// átszámol az új értékre.
class _LcdDigit extends StatefulWidget {
  final String ch;
  final int order;
  final Color on, off;
  const _LcdDigit({required this.ch, required this.order, required this.on, required this.off});

  @override
  State<_LcdDigit> createState() => _LcdDigitState();
}

class _LcdDigitState extends State<_LcdDigit> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, value: 1);
  double _from = 0, _to = 0;
  bool _started = false;

  double get _pos => _from + (_to - _from) * Curves.easeOutCubic.transform(_c.value);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final d = int.tryParse(widget.ch);
    if (d == null) return;
    _from = _to = d.toDouble();
    if (FxScope.on(context)) {
      _from = _to - (10 + widget.order * 3);
      _c.duration = Duration(milliseconds: 700 + widget.order * 130);
      _c.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(_LcdDigit old) {
    super.didUpdateWidget(old);
    if (old.ch == widget.ch) return;
    final d = int.tryParse(widget.ch);
    if (d == null) return;
    if (int.tryParse(old.ch) == null || !FxScope.on(context)) {
      _from = _to = d.toDouble();
      _c.value = 1;
      return;
    }
    // felfelé számol az új számjegyig, mint egy léptetett kijelző
    final cur = _pos.roundToDouble();
    _from = cur;
    _to = cur + (d - cur) % 10;
    _c.duration = const Duration(milliseconds: 360);
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fixed = int.tryParse(widget.ch) == null;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final ch = fixed ? widget.ch : '${_pos.round() % 10}';
        return CustomPaint(painter: _SegPainter(LcdView._map[ch] ?? 'g', widget.on, widget.off));
      },
    );
  }
}

class _SegPainter extends CustomPainter {
  final String segs;
  final Color on;
  final Color off;
  _SegPainter(this.segs, this.on, this.off);

  @override
  void paint(Canvas canvas, Size s) {
    final t = s.height * 0.11; // szegmens vastagság
    final w = s.width;
    final h = s.height;
    final m = t * 0.75; // margó a sarkokban
    final lines = <String, (Offset, Offset)>{
      'a': (Offset(m + t / 2, t / 2), Offset(w - m - t / 2, t / 2)),
      'b': (Offset(w - t / 2, m + t / 2), Offset(w - t / 2, h / 2 - m)),
      'c': (Offset(w - t / 2, h / 2 + m), Offset(w - t / 2, h - m - t / 2)),
      'd': (Offset(m + t / 2, h - t / 2), Offset(w - m - t / 2, h - t / 2)),
      'e': (Offset(t / 2, h / 2 + m), Offset(t / 2, h - m - t / 2)),
      'f': (Offset(t / 2, m + t / 2), Offset(t / 2, h / 2 - m)),
      'g': (Offset(m + t / 2, h / 2), Offset(w - m - t / 2, h / 2)),
    };
    final paint = Paint()
      ..strokeWidth = t
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    lines.forEach((k, l) {
      paint.color = segs.contains(k) ? on : off;
      canvas.drawLine(l.$1, l.$2, paint);
    });
  }

  @override
  bool shouldRepaint(_SegPainter o) => o.segs != segs || o.on != on || o.off != off;
}

/// Valódi villanyóra előlapját utánzó LCD panel: a ház, a kijelző üvege, a regiszter kódja
/// (pl. 1.8.0), a tarifa jelzés, a mértékegység és az oldalak jelzése, mint egy léptethető
/// kijelzőn.
class LcdPanel extends StatelessWidget {
  final double? value;
  final int intDigits;
  final int decDigits;
  final String code;
  final String unit;
  final String? tariff;
  final int page;
  final int pages;
  final String? title;
  final String? footer;
  final double digitSize;

  const LcdPanel({
    super.key,
    required this.value,
    required this.intDigits,
    required this.decDigits,
    required this.code,
    required this.unit,
    this.tariff,
    this.page = 0,
    this.pages = 1,
    this.title,
    this.footer,
    this.digitSize = 40,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final glass = dark ? const Color(0xFF3A4A3C) : const Color(0xFFC5D1BD);
    final ink = dark ? const Color(0xFFD8F5D0) : const Color(0xFF1B2A1B);
    final small = TextStyle(
      fontFamily: 'monospace',
      fontWeight: FontWeight.w800,
      fontSize: 13,
      color: ink,
      letterSpacing: 1,
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFEDEDED), Color(0xFFB9BCC0)],
        ),
        boxShadow: const [
          BoxShadow(color: Colors.black38, blurRadius: 14, offset: Offset(0, 6)),
        ],
        border: Border.all(color: Colors.white70),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const _Screw(),
                  Expanded(
                    child: Text(
                      title!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF3A3D42),
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const _Screw(),
                ],
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
              color: glass,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.black87, width: 2),
              boxShadow: const [
                BoxShadow(color: Colors.black38, blurRadius: 4, offset: Offset(0, 2)),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(code.isEmpty ? ' ' : code, style: small),
                    const Spacer(),
                    if (tariff != null) Text(tariff!, style: small),
                  ],
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: LcdView(
                    value: value,
                    intDigits: intDigits,
                    decDigits: decDigits,
                    size: digitSize,
                    bare: true,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    for (var i = 0; i < pages; i++)
                      Container(
                        width: 7,
                        height: 7,
                        margin: const EdgeInsets.only(right: 4),
                        decoration: BoxDecoration(
                          color: i == page ? ink : ink.withValues(alpha: 0.15),
                        ),
                      ),
                    const Spacer(),
                    Text(unit, style: small.copyWith(fontSize: 16)),
                  ],
                ),
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                footer!,
                style: const TextStyle(color: Color(0xFF3A3D42), fontSize: 11, letterSpacing: 0.8),
              ),
            ),
        ],
      ),
    );
  }
}

class _Screw extends StatelessWidget {
  const _Screw();

  @override
  Widget build(BuildContext context) => Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(colors: [Color(0xFFF5F5F5), Color(0xFF8C9096)]),
          border: Border.all(color: Colors.black38, width: 0.5),
        ),
      );
}
