import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'fx.dart';

/// Süllyesztett zöld LED az órakártyán. Ha [active] (az utolsó mérésnél volt fogyasztás),
/// másodpercenként felvillan, egyébként nagyon sötét zöld marad. Kikapcsolt effekteknél
/// (vagy a rendszer „animációk eltávolítása” beállításánál) villogás helyett folyamatosan ég.
class ConsumptionLed extends StatefulWidget {
  final bool active;
  final double size;
  const ConsumptionLed({super.key, required this.active, this.size = 20});

  @override
  State<ConsumptionLed> createState() => _ConsumptionLedState();
}

class _ConsumptionLedState extends State<ConsumptionLed> {
  static const _periodMs = 1000;
  static const _flashMs = 280;

  Timer? _timer;
  bool _lit = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restart();
  }

  @override
  void didUpdateWidget(ConsumptionLed old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _restart();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _restart() {
    _timer?.cancel();
    _timer = null;
    final blink = FxScope.on(context);
    // takarásban lévő lapon nem villog
    final visible = TickerMode.valuesOf(context).enabled;
    if (!widget.active || !blink || !visible) {
      _lit = widget.active && !blink;
      return;
    }
    _tick(first: true);
  }

  /// Az órajelhez igazítva villog, így minden kártya LED-je egyszerre villan.
  void _tick({bool first = false}) {
    final ms = DateTime.now().millisecondsSinceEpoch % _periodMs;
    final lit = ms < _flashMs;
    if (first) {
      _lit = lit;
    } else {
      setState(() => _lit = lit);
    }
    final wait = (lit ? _flashMs : _periodMs) - ms;
    _timer = Timer(Duration(milliseconds: wait + 2), _tick);
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.active
        ? 'Volt fogyasztás az utolsó mérésnél'
        : 'Nem volt fogyasztás az utolsó mérésnél';
    return Tooltip(
      message: label,
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: _lit ? 1.0 : 0.0),
          duration: const Duration(milliseconds: 90),
          builder: (_, glow, __) => CustomPaint(
            size: Size.square(widget.size),
            painter: _LedPainter(glow),
          ),
        ),
      ),
    );
  }
}

/// Foglalatba süllyesztett LED: felül árnyékos, alul megvilágított perem, sötét mélyedés,
/// benne domború lencse. [glow] 0 = kialudt, 1 = teljes fénnyel ég.
class _LedPainter extends CustomPainter {
  final double glow;
  _LedPainter(this.glow);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final box = Rect.fromCircle(center: c, radius: r);

    // perem: a fény felülről jön, a süllyesztés teteje árnyékos, az alja világos
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xB3000000), Color(0x33000000), Color(0xCCFFFFFF)],
          stops: [0.0, 0.5, 1.0],
        ).createShader(box),
    );
    // mélyedés
    canvas.drawCircle(c, r * 0.78, Paint()..color = const Color(0xFF06120A));

    // lencse
    final lensR = r * 0.60;
    final lens = Rect.fromCircle(center: c, radius: lensR);
    Color mix(int off, int on) => Color.lerp(Color(off), Color(on), glow)!;
    canvas.drawCircle(
      c,
      lensR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.25, -0.25),
          radius: 0.9,
          colors: [
            mix(0xFF17452A, 0xFFEFFFF0),
            mix(0xFF0D2E1A, 0xFF3BF26A),
            mix(0xFF07190E, 0xFF0C9A36),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(lens),
    );
    // csillanás a domború lencsén
    canvas.drawCircle(
      c + Offset(-lensR * 0.35, -lensR * 0.38),
      lensR * 0.18,
      Paint()..color = Colors.white.withValues(alpha: 0.18 + 0.5 * glow),
    );
    // fényudvar
    if (glow > 0) {
      canvas.drawCircle(
        c,
        r * 0.85,
        Paint()
          ..color = const Color(0xFF2BFF66).withValues(alpha: 0.55 * glow)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.55),
      );
    }
  }

  @override
  bool shouldRepaint(_LedPainter old) => old.glow != glow;
}
