import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'fx.dart';
import 'traffic_light.dart';

/// Egy színes sáv a mérőóra skáláján ([from]..[to] a mért érték egységében).
class GaugeZone {
  final double from;
  final double to;
  final Color color;
  const GaugeZone(this.from, this.to, this.color);
}

/// Mutatós (analóg) mérőóra zöld/sárga/piros zónákkal. A mutató a [value] értékre áll.
class Gauge extends StatelessWidget {
  final double? value;
  final double min;
  final double max;
  final List<GaugeZone> zones;
  final String semanticsLabel;

  const Gauge({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.zones,
    required this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: semanticsLabel,
      child: ExcludeSemantics(
        child: AspectRatio(
          aspectRatio: 1.25,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: min, end: value ?? min),
            duration: FxScope.on(context) ? const Duration(milliseconds: 900) : Duration.zero,
            curve: Curves.easeOutBack,
            builder: (_, v, __) => CustomPaint(
              painter: _GaugePainter(
                value: value == null ? null : v,
                min: min,
                max: max,
                zones: zones,
                needle: scheme.onSurface,
                track: scheme.outlineVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double? value;
  final double min, max;
  final List<GaugeZone> zones;
  final Color needle, track;

  _GaugePainter({
    required this.value,
    required this.min,
    required this.max,
    required this.zones,
    required this.needle,
    required this.track,
  });

  static const double _start = math.pi * 5 / 6; // 150°
  static const double _sweep = math.pi * 4 / 3; // 240°

  double _angle(double v) => _start + _sweep * ((v - min) / (max - min)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width / 2, size.height * 0.72);
    final c = Offset(size.width / 2, size.height * 0.62);
    final w = r * 0.24;
    final rect = Rect.fromCircle(center: c, radius: r - w / 2);

    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..color = track;
    canvas.drawArc(rect, _start, _sweep, false, base);

    for (final z in zones) {
      final a0 = _angle(z.from), a1 = _angle(z.to);
      canvas.drawArc(
        rect,
        a0,
        a1 - a0,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..color = z.color,
      );
    }

    // kis osztásjelek a zónahatárokon
    final tick = Paint()
      ..color = Colors.black54
      ..strokeWidth = 1.5;
    for (final z in zones.skip(1)) {
      final a = _angle(z.from);
      canvas.drawLine(
        c + Offset(math.cos(a), math.sin(a)) * (r - w),
        c + Offset(math.cos(a), math.sin(a)) * r,
        tick,
      );
    }

    final v = value;
    if (v != null) {
      final a = _angle(v);
      final tip = c + Offset(math.cos(a), math.sin(a)) * (r - w * 0.2);
      canvas.drawLine(
        c,
        tip,
        Paint()
          ..color = needle
          ..strokeWidth = r * 0.07
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawCircle(c, r * 0.1, Paint()..color = needle);
  }

  @override
  bool shouldRepaint(_GaugePainter o) =>
      o.value != value || o.min != min || o.max != max || o.zones != zones || o.needle != needle;
}

/// Névleges értékhez (áram vagy teljesítmény) tartozó zónák: 90% alatt zöld, 90-100% sárga,
/// fölötte piros; a skála a névleges érték 120%-áig tart.
List<GaugeZone> ratedZones(double rated) => [
      GaugeZone(0, rated * 0.9, kLevelGreen),
      GaugeZone(rated * 0.9, rated, kLevelYellow),
      GaugeZone(rated, rated * 1.2, kLevelRed),
    ];

const double kVoltMin = 190;
const double kVoltMax = 270;

/// Feszültségzónák 230 V körül: ±5% zöld, ±10% sárga, azon kívül piros.
const List<GaugeZone> voltageZones = [
  GaugeZone(kVoltMin, 207, kLevelRed),
  GaugeZone(207, 218.5, kLevelYellow),
  GaugeZone(218.5, 241.5, kLevelGreen),
  GaugeZone(241.5, 253, kLevelYellow),
  GaugeZone(253, kVoltMax, kLevelRed),
];
