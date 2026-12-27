import 'dart:math' as math;

import 'package:flutter/material.dart';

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
    final on = FxScope.on(context);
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
// Ünneplés
// ---------------------------------------------------------------------------

/// Sikeres mentéskor konfetti, lökéshullám és nagy pipa a képernyő fölött.
/// Nem fogja el az érintéseket, magától eltűnik.
void celebrate(BuildContext context) {
  if (!FxScope.on(context)) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final primary = Theme.of(context).colorScheme.primary;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => Positioned.fill(
      child: IgnorePointer(
        child: _Celebration(
          color: primary,
          onDone: () {
            entry.remove();
            entry.dispose();
          },
        ),
      ),
    ),
  );
  overlay.insert(entry);
}

class _Celebration extends StatefulWidget {
  final Color color;
  final VoidCallback onDone;
  const _Celebration({required this.color, required this.onDone});

  @override
  State<_Celebration> createState() => _CelebrationState();
}

class _Particle {
  final double angle, speed, spin, size;
  final Color color;
  final bool round;
  const _Particle(this.angle, this.speed, this.spin, this.size, this.color, this.round);
}

class _CelebrationState extends State<_Celebration> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final List<_Particle> _parts;

  @override
  void initState() {
    super.initState();
    final rnd = math.Random();
    final colors = [
      widget.color,
      const Color(0xFFF2A28C),
      const Color(0xFFF6D28B),
      const Color(0xFF2F5D9E),
      const Color(0xFF4CAF7D),
    ];
    _parts = [
      for (var i = 0; i < 130; i++)
        _Particle(
          rnd.nextDouble() * 2 * math.pi,
          0.25 + rnd.nextDouble() * 0.85,
          (rnd.nextDouble() - 0.5) * 22,
          5 + rnd.nextDouble() * 8,
          colors[rnd.nextInt(colors.length)],
          rnd.nextInt(4) == 0,
        ),
    ];
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900));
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
  Widget build(BuildContext context) =>
      CustomPaint(painter: _CelebrationPainter(_c, _parts, widget.color));
}

class _CelebrationPainter extends CustomPainter {
  final Animation<double> anim;
  final List<_Particle> parts;
  final Color color;
  _CelebrationPainter(this.anim, this.parts, this.color) : super(repaint: anim);

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value;
    final fade = t < 0.7 ? 1.0 : ((1 - t) / 0.3).clamp(0.0, 1.0).toDouble();
    final c = Offset(size.width / 2, size.height * 0.4);
    final reach = size.longestSide * 0.55;

    // lökéshullámok
    for (final delay in const [0.0, 0.15]) {
      final w = ((t - delay) / 0.55).clamp(0.0, 1.0).toDouble();
      if (w <= 0 || w >= 1) continue;
      canvas.drawCircle(
        c,
        reach * Curves.easeOutCubic.transform(w),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14 * (1 - w)
          ..color = color.withValues(alpha: 0.5 * (1 - w)),
      );
    }

    // konfetti: gyors kirobbanás, fékeződés, majd hullás
    final out = Curves.easeOutQuart.transform((t / 0.8).clamp(0.0, 1.0).toDouble());
    for (final p in parts) {
      final pos = c +
          Offset(math.cos(p.angle), math.sin(p.angle)) * (reach * p.speed * out) +
          Offset(0, size.height * 0.42 * t * t);
      final paint = Paint()..color = p.color.withValues(alpha: fade);
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(p.spin * t);
      if (p.round) {
        canvas.drawCircle(Offset.zero, p.size * 0.45, paint);
      } else {
        // a lapka a forgás közben „elfordul”
        final flip = math.cos(p.spin * t * 1.7).abs();
        canvas.drawRect(
            Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.6 * flip + 1), paint);
      }
      canvas.restore();
    }

    // pipa
    final pop = Curves.elasticOut.transform((t / 0.55).clamp(0.0, 1.0).toDouble());
    final rad = 52.0 * pop;
    canvas.drawCircle(
      c,
      rad * 1.15,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.25 * fade)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
    canvas.drawCircle(c, rad, Paint()..color = color.withValues(alpha: fade));
    final check = Path()
      ..moveTo(c.dx - rad * 0.45, c.dy + rad * 0.02)
      ..lineTo(c.dx - rad * 0.12, c.dy + rad * 0.34)
      ..lineTo(c.dx + rad * 0.46, c.dy - rad * 0.30);
    final draw = ((t - 0.1) / 0.3).clamp(0.0, 1.0).toDouble();
    for (final m in check.computeMetrics()) {
      canvas.drawPath(
        m.extractPath(0, m.length * draw),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = rad * 0.17
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.white.withValues(alpha: fade),
      );
    }
  }

  @override
  bool shouldRepaint(_CelebrationPainter old) => false;
}
