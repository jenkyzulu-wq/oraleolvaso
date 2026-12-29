import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../control_style.dart';

/// Látványos effektek és animációk, külső csomag nélkül.
///
/// Mind kikapcsolható a Beállítások > Megjelenés alatt, és a rendszer „animációk
/// eltávolítása” beállítását is tiszteletben tartja.
class FxScope extends InheritedWidget {
  final bool enabled;
  const FxScope({super.key, required this.enabled, required super.child});

  static bool on(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<FxScope>();
    return (scope?.enabled ?? true) && !MediaQuery.of(context).disableAnimations;
  }

  @override
  bool updateShouldNotify(FxScope old) => old.enabled != enabled;
}

// ---------------------------------------------------------------------------
// Lapváltás
// ---------------------------------------------------------------------------

/// Az új lap alulról, enyhe nagyítással és áttűnéssel érkezik, az előző hátrébb húzódik.
class FxPageTransitionsBuilder extends PageTransitionsBuilder {
  const FxPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    if (!FxScope.on(context)) return child;
    final enter = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    final leave = secondaryAnimation.drive(CurveTween(curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: enter,
      child: SlideTransition(
        position: enter.drive(Tween(begin: const Offset(0, 0.08), end: Offset.zero)),
        child: ScaleTransition(
          scale: enter.drive(Tween(begin: 0.92, end: 1.0)),
          child: ScaleTransition(
            scale: leave.drive(Tween(begin: 1.0, end: 0.94)),
            child: child,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Beúszás
// ---------------------------------------------------------------------------

/// Lépcsőzetes beúszás: a gyerek [order] sorrendben, késleltetve, alulról érkezik.
class Appear extends StatefulWidget {
  final int order;
  final Widget child;
  const Appear({super.key, this.order = 0, required this.child});

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  static const int _move = 420;
  static const int _step = 70;

  late final AnimationController _c;
  late final double _start;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    final delay = _step * widget.order.clamp(0, 8).toInt();
    _start = delay / (delay + _move);
    _c = AnimationController(vsync: this, duration: Duration(milliseconds: delay + _move));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!FxScope.on(context)) {
      _c.value = 1;
    } else if (!_started) {
      _c.forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) {
        final raw = ((_c.value - _start) / (1 - _start)).clamp(0.0, 1.0).toDouble();
        final t = Curves.easeOutCubic.transform(raw);
        final back = Curves.easeOutBack.transform(raw);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 34 * (1 - back)),
            child: Transform.scale(scale: 0.94 + 0.06 * back, child: child),
          ),
        );
      },
    );
  }
}

/// Balról jobbra „kirajzolódó” tartalom (diagramokhoz).
class Reveal extends StatelessWidget {
  final Widget child;
  const Reveal({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!FxScope.on(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeInOutCubic,
      child: child,
      builder: (_, t, child) => ClipRect(clipper: _LeftClipper(t), child: child),
    );
  }
}

class _LeftClipper extends CustomClipper<Rect> {
  final double t;
  const _LeftClipper(this.t);

  // a végén nem vágunk: a buborékok kilóghatnak a diagramból
  @override
  Rect getClip(Size size) => t >= 1
      ? Rect.fromLTRB(-200, -200, size.width + 200, size.height + 200)
      : Rect.fromLTWH(0, -20, size.width * t, size.height + 40);

  @override
  bool shouldReclip(_LeftClipper old) => old.t != t;
}

// ---------------------------------------------------------------------------
// 3D-s döntés érintésre
// ---------------------------------------------------------------------------

/// Érintésre a kártya a megnyomott pont felé dől és kicsit besüpped.
/// Csak figyeli az érintést, a koppintást a gyerek kapja meg.
class Tilt extends StatefulWidget {
  final Widget child;
  const Tilt({super.key, required this.child});

  @override
  State<Tilt> createState() => _TiltState();
}

class _TiltState extends State<Tilt> {
  Offset _dir = Offset.zero;
  Offset? _downAt;

  void _down(PointerDownEvent e) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    _downAt = e.position;
    setState(() {
      _dir = Offset(
        (e.localPosition.dx / box.size.width * 2 - 1).clamp(-1.0, 1.0).toDouble(),
        (e.localPosition.dy / box.size.height * 2 - 1).clamp(-1.0, 1.0).toDouble(),
      );
    });
  }

  void _release() {
    if (_downAt == null) return;
    setState(() => _downAt = null);
  }

  @override
  Widget build(BuildContext context) {
    if (!FxScope.on(context)) return widget.child;
    return Listener(
      onPointerDown: _down,
      onPointerMove: (e) {
        // görgetésnél azonnal visszaáll
        if (_downAt != null && (e.position - _downAt!).distance > 14) _release();
      },
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _downAt == null ? 0.0 : 1.0),
        duration: Duration(milliseconds: _downAt == null ? 500 : 110),
        curve: _downAt == null ? Curves.elasticOut : Curves.easeOut,
        child: widget.child,
        builder: (_, t, child) => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateX(-_dir.dy * 0.07 * t)
            ..rotateY(_dir.dx * 0.07 * t),
          child: Transform.scale(scale: 1 - 0.03 * t, child: child),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Lüktető gyűrű
// ---------------------------------------------------------------------------

/// A gomb körül kifelé terjedő, elhalványuló gyűrűk.
class Pulse extends StatefulWidget {
  final Widget child;
  final double radius;
  const Pulse({super.key, required this.child, this.radius = 16});

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!FxScope.on(context)) {
      _c.stop();
      _c.value = 0;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return CustomPaint(
      painter: FxScope.on(context) ? _PulsePainter(_c, color, widget.radius) : null,
      child: widget.child,
    );
  }
}

class _PulsePainter extends CustomPainter {
  final Animation<double> anim;
  final Color color;
  final double radius;
  _PulsePainter(this.anim, this.color, this.radius) : super(repaint: anim);

  @override
  void paint(Canvas canvas, Size size) {
    for (final shift in const [0.0, 0.5]) {
      final t = (anim.value + shift) % 1.0;
      final grow = 16.0 * Curves.easeOut.transform(t);
      canvas.drawRRect(
        RRect.fromRectAndRadius((Offset.zero & size).inflate(grow), Radius.circular(radius + grow)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - t) + 0.5
          ..color = color.withValues(alpha: 0.55 * (1 - t)),
      );
    }
  }

  @override
  bool shouldRepaint(_PulsePainter old) => old.color != color || old.radius != radius;
}

// ---------------------------------------------------------------------------
// Élő háttér
// ---------------------------------------------------------------------------

/// Lassan úszó, meleg fényfoltok és halvány számjegyek a tartalom mögött.
class AmbientBackground extends StatefulWidget {
  final Widget child;
  const AmbientBackground({super.key, required this.child});

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 36));

  /// A letisztult és a kemény vonalas témák háttere sima marad.
  bool _enabled(BuildContext context) {
    final style = controlStyleOf(context);
    return FxScope.on(context) && !const {
      ControlStyle.minimal,
      ControlStyle.brutal,
      ControlStyle.terminal,
      ControlStyle.blueprint,
    }.contains(style);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_enabled(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = _enabled(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (on)
          RepaintBoundary(
            child: CustomPaint(
              painter: _AmbientPainter(
                _c,
                [scheme.primary, scheme.tertiary, scheme.primaryContainer, scheme.secondary],
                scheme.onSurface,
              ),
            ),
          ),
        widget.child,
      ],
    );
  }
}

class _AmbientPainter extends CustomPainter {
  final Animation<double> anim;
  final List<Color> colors;
  final Color ink;
  _AmbientPainter(this.anim, this.colors, this.ink) : super(repaint: anim);

  List<TextPainter>? _digits;

  @override
  void paint(Canvas canvas, Size size) {
    final a = anim.value * 2 * math.pi;
    final r = size.shortestSide * 0.62;
    for (var i = 0; i < colors.length; i++) {
      final phase = i * math.pi / 2;
      final c = Offset(
        size.width * (0.5 + 0.45 * math.sin(a * (i.isEven ? 1 : 2) + phase)),
        size.height * (0.14 + 0.25 * i + 0.09 * math.cos(a * 2 + phase)),
      );
      final rect = Rect.fromCircle(center: c, radius: r);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [colors[i].withValues(alpha: 0.22), colors[i].withValues(alpha: 0)],
          ).createShader(rect),
      );
    }
    final digits = _digits ??= [
      for (var d = 0; d < 10; d++)
        TextPainter(
          text: TextSpan(
            text: '$d',
            style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, color: ink.withValues(alpha: 0.055)),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
    ];
    for (var i = 0; i < 12; i++) {
      // minden számjegy a saját sávjában emelkedik, körbeérve alul jön vissza
      final speed = 1 + i % 3;
      final y = 1.0 - ((anim.value * speed + i * 0.083) % 1.0);
      final x = ((i * 0.381966) % 1.0) * 0.92 + 0.02 * math.sin(a * 3 + i);
      canvas.save();
      canvas.translate(size.width * x, size.height * (y * 1.2 - 0.1));
      canvas.rotate(0.25 * math.sin(a * 2 + i));
      digits[(i * 7) % 10].paint(canvas, Offset.zero);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_AmbientPainter old) => old.ink != ink || old.colors.first != colors.first;
}

// ---------------------------------------------------------------------------
// Feldolgozás-jelző
// ---------------------------------------------------------------------------

/// Forgó mutatós „szkenner” a leolvasás feldolgozása alatt.
class ScanSpinner extends StatefulWidget {
  final double size;
  const ScanSpinner({super.key, this.size = 96});

  @override
  State<ScanSpinner> createState() => _ScanSpinnerState();
}

class _ScanSpinnerState extends State<ScanSpinner> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!FxScope.on(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: FxScope.on(context)
          ? CustomPaint(
              painter: _SpinnerPainter(_c, scheme.primary, scheme.tertiary, scheme.outlineVariant))
          : const Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  final Animation<double> anim;
  final Color primary, tertiary, track;
  _SpinnerPainter(this.anim, this.primary, this.tertiary, this.track) : super(repaint: anim);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final a = anim.value * 2 * math.pi;

    // skálaosztások: a mutató mögötti osztások felizzanak
    for (var i = 0; i < 36; i++) {
      final ta = i * 2 * math.pi / 36;
      final behind = ((a - ta) % (2 * math.pi)) / (2 * math.pi);
      final glow = math.pow(1 - behind, 4).toDouble();
      final dir = Offset(math.cos(ta), math.sin(ta));
      canvas.drawLine(
        c + dir * (r * (0.80 - 0.06 * glow)),
        c + dir * (r * 0.92),
        Paint()
          ..strokeWidth = 2 + 1.5 * glow
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(track, primary, glow)!,
      );
    }
    final dir = Offset(math.cos(a), math.sin(a));
    canvas.drawLine(
      c,
      c + dir * (r * 0.68),
      Paint()
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = primary,
    );
    canvas.drawCircle(c, r * 0.10, Paint()..color = primary);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.46),
      -a * 1.5,
      math.pi * (0.5 + 0.4 * math.sin(a)),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = tertiary,
    );
  }

  @override
  bool shouldRepaint(_SpinnerPainter old) => old.primary != primary;
}

// ---------------------------------------------------------------------------
// Mentés visszajelzése
// ---------------------------------------------------------------------------

/// Sikeres mentéskor egy pillanatra a [text] (a növekedés mértéke) ugrik fel a képernyő
/// közepén, mint a „szív” a közösségi alkalmazásokban. Nem fogja el az érintéseket, magától
/// eltűnik. Kikapcsolt effekteknél nem jelenik meg; a visszatérési érték ezt jelzi.
bool popValue(BuildContext context, String text, {bool negative = false}) {
  if (!FxScope.on(context)) return false;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return false;
  final scheme = Theme.of(context).colorScheme;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => Positioned.fill(
      child: IgnorePointer(
        child: _ValuePop(
          text: text,
          color: negative ? scheme.error : scheme.primary,
          textColor: negative ? scheme.onError : scheme.onPrimary,
          onDone: () {
            entry.remove();
            entry.dispose();
          },
        ),
      ),
    ),
  );
  overlay.insert(entry);
  return true;
}

class _ValuePop extends StatefulWidget {
  final String text;
  final Color color, textColor;
  final VoidCallback onDone;
  const _ValuePop({required this.text, required this.color, required this.textColor, required this.onDone});

  @override
  State<_ValuePop> createState() => _ValuePopState();
}

class _ValuePopState extends State<_ValuePop> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  /// Beugrás túllendüléssel, majd egy kis „dobbanás”, mint a szívnél.
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.2, end: 1.18).chain(CurveTween(curve: Curves.easeOutCubic)), weight: 20),
    TweenSequenceItem(tween: Tween(begin: 1.18, end: 0.95).chain(CurveTween(curve: Curves.easeInOut)), weight: 12),
    TweenSequenceItem(tween: Tween(begin: 0.95, end: 1.04).chain(CurveTween(curve: Curves.easeInOut)), weight: 10),
    TweenSequenceItem(tween: Tween(begin: 1.04, end: 1.0).chain(CurveTween(curve: Curves.easeInOut)), weight: 8),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 50),
  ]).animate(_c);

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Center(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, child) {
            // az utolsó negyedben felfelé úszva elhalványul
            final out = ((_c.value - 0.72) / 0.28).clamp(0.0, 1.0).toDouble();
            return Opacity(
              opacity: 1 - out,
              child: Transform.translate(
                offset: Offset(0, -40 * out),
                child: Transform.scale(scale: _scale.value, child: child),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: widget.color,
                borderRadius: BorderRadius.circular(40),
                boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 24, offset: Offset(0, 8))],
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.text,
                    style: TextStyle(
                      color: widget.textColor,
                      fontSize: 36,
                      fontWeight: FontWeight.w900,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
