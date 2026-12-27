import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'fx.dart';
import 'lcd.dart';

const _darkDrum = [Color(0xFF2E2E31), Color(0xFF18181A), Color(0xFF2E2E31)];
const _redDrum = [Color(0xFF8E1B14), Color(0xFFB3261E), Color(0xFF8E1B14)];

/// Egyetlen "gördülő" számjegy: sötét (egész) vagy piros (tizedes) dob, henger hatású
/// árnyékolással. Megjelenéskor beforog a helyére, változáskor gördül.
class OdometerDrum extends StatefulWidget {
  final String text;
  final double height;
  final bool red;

  /// A dob sorszáma balról: a jobbrább állók tovább pörögnek.
  final int order;

  const OdometerDrum(
      {super.key, required this.text, required this.height, this.red = false, this.order = 0});

  @override
  State<OdometerDrum> createState() => _OdometerDrumState();
}

class _OdometerDrumState extends State<OdometerDrum> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  double _from = 0, _to = 0;
  bool _started = false;

  double get _pos => _from + (_to - _from) * Curves.easeOutCubic.transform(_c.value);

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, value: 1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final d = int.tryParse(widget.text);
    if (d == null) return;
    _to = d.toDouble();
    _from = _to;
    if (FxScope.on(context)) {
      // beforgás: annál több fordulat, minél jobbra áll a dob
      _from = _to - (7 + widget.order * 2);
      _c.duration = Duration(milliseconds: 650 + widget.order * 120);
      _c.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(OdometerDrum old) {
    super.didUpdateWidget(old);
    if (old.text == widget.text) return;
    final d = int.tryParse(widget.text);
    if (d == null) return;
    if (int.tryParse(old.text) == null || !FxScope.on(context)) {
      _from = _to = d.toDouble();
      _c.value = 1;
      return;
    }
    // a rövidebb irányba gördül (9 -> 0 előre, 0 -> 9 hátra)
    final cur = _pos;
    var delta = (d - cur) % 10;
    if (delta > 5) delta -= 10;
    _from = cur;
    _to = cur + delta;
    _c.duration = const Duration(milliseconds: 240);
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _glyph(String t) => Center(
        child: Text(
          t,
          style: TextStyle(
            color: Colors.white,
            fontSize: widget.height * 0.6,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    final radius = BorderRadius.circular(h * 0.14);
    return Container(
      width: h * 0.68,
      height: h,
      margin: const EdgeInsets.symmetric(horizontal: 1.5),
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: widget.red ? _redDrum : _darkDrum,
          stops: const [0, 0.5, 1],
        ),
        borderRadius: radius,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: Colors.black54, width: 0.8),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x80000000), Color(0x00000000), Color(0x1FFFFFFF), Color(0x00000000), Color(0x80000000)],
          stops: [0, 0.28, 0.45, 0.72, 1],
        ),
      ),
      child: int.tryParse(widget.text) == null
          ? _glyph(widget.text)
          : AnimatedBuilder(
              animation: _c,
              builder: (_, __) {
                final pos = _pos;
                final base = pos.floor();
                final frac = pos - base;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Transform.translate(offset: Offset(0, -frac * h), child: _glyph('${base % 10}')),
                    if (frac > 0.001)
                      Transform.translate(
                          offset: Offset(0, (1 - frac) * h), child: _glyph('${(base + 1) % 10}')),
                  ],
                );
              },
            ),
    );
  }
}

/// Mérőállás megjelenítése mechanikus számláló stílusban (fekete egész + piros tizedes).
class OdometerView extends StatelessWidget {
  final double? value;
  final int intDigits;
  final int decDigits;
  final double size;

  /// LCD / hétszegmenses kijelző a gördülő dobok helyett.
  final bool lcd;

  const OdometerView({
    super.key,
    required this.value,
    required this.intDigits,
    required this.decDigits,
    this.size = 32,
    this.lcd = false,
  });

  @override
  Widget build(BuildContext context) {
    if (lcd) {
      return LcdView(value: value, intDigits: intDigits, decDigits: decDigits, size: size);
    }
    List<String> ints;
    List<String> decs;
    if (value == null) {
      ints = List.filled(intDigits, '–');
      decs = List.filled(decDigits, '–');
    } else {
      final parts = value!.toStringAsFixed(decDigits).split('.');
      ints = parts[0].padLeft(intDigits, '0').split('');
      decs = parts.length > 1 ? parts[1].split('') : <String>[];
    }
    final spoken =
        value == null ? 'nincs adat' : value!.toStringAsFixed(decDigits).replaceAll('.', ',');
    return Semantics(
      label: 'Mérőállás',
      value: spoken,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < ints.length; i++)
              OdometerDrum(text: ints[i], height: size, order: i),
            if (decs.isNotEmpty) SizedBox(width: size * 0.12),
            for (var i = 0; i < decs.length; i++)
              OdometerDrum(text: decs[i], height: size, red: true, order: ints.length + i),
          ],
        ),
      ),
    );
  }
}

/// Szerkeszthető számláló: minden számjegy külön "dob", amit fel-le húzással vagy
/// a nyilakkal lehet léptetni. A képernyőolvasó növelés/csökkentés gesztussal is léptet.
class OdometerInput extends StatefulWidget {
  /// Az összes számjegy egyben (egész + tizedes).
  final String digits;
  final int decDigits;
  final ValueChanged<String> onChanged;

  const OdometerInput({
    super.key,
    required this.digits,
    required this.decDigits,
    required this.onChanged,
  });

  @override
  State<OdometerInput> createState() => _OdometerInputState();
}

class _OdometerInputState extends State<OdometerInput> {
  double _acc = 0;
  static const double _dragStep = 18;

  void _step(int index, int delta) {
    final chars = widget.digits.split('');
    final d = (int.parse(chars[index]) + delta) % 10;
    chars[index] = '$d';
    HapticFeedback.selectionClick();
    widget.onChanged(chars.join());
  }

  Widget _column(int i, double w, double h, bool red) {
    final digit = widget.digits[i];
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      label: 'Számjegy ${i + 1}',
      value: digit,
      increasedValue: '${(int.parse(digit) + 1) % 10}',
      decreasedValue: '${(int.parse(digit) + 9) % 10}',
      onIncrease: () => _step(i, 1),
      onDecrease: () => _step(i, -1),
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkResponse(
              onTap: () => _step(i, 1),
              radius: w / 2,
              child: SizedBox(
                width: w,
                height: 22,
                child: Icon(Icons.keyboard_arrow_up, size: 22, color: color),
              ),
            ),
            GestureDetector(
              onVerticalDragStart: (_) => _acc = 0,
              onVerticalDragUpdate: (d) {
                _acc += d.delta.dy;
                while (_acc <= -_dragStep) {
                  _step(i, 1);
                  _acc += _dragStep;
                }
                while (_acc >= _dragStep) {
                  _step(i, -1);
                  _acc -= _dragStep;
                }
              },
              child: OdometerDrum(text: digit, height: h, red: red, order: i),
            ),
            InkResponse(
              onTap: () => _step(i, -1),
              radius: w / 2,
              child: SizedBox(
                width: w,
                height: 22,
                child: Icon(Icons.keyboard_arrow_down, size: 22, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, cons) {
        final n = widget.digits.length;
        final intCount = n - widget.decDigits;
        final gap = widget.decDigits > 0 ? 10.0 : 0.0;
        final w = ((cons.maxWidth - gap) / n).clamp(26.0, 44.0).toDouble();
        final h = w * 1.3;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < n; i++) ...[
              if (i == intCount && widget.decDigits > 0) SizedBox(width: gap),
              _column(i, w, h, i >= intCount),
            ],
          ],
        );
      },
    );
  }
}
