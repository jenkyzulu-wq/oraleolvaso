// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../format.dart';
import '../services/p1_levels.dart';
import 'traffic_light.dart';

/// Régi rádiók equalizerére emlékeztető LED-sáv: a teljes sort kitölti, a szegmensek balról
/// jobbra nőnek, zöld/sárga/piros zónákkal. A skála a névleges teljesítmény 120%-áig tart.
class PowerEqualizer extends StatelessWidget {
  final double? watts;
  final double ratedW; // névleges összteljesítmény (A x 230 V x fázisok)
  final String valueText;
  final int segments;
  final double height;

  const PowerEqualizer({
    super.key,
    required this.watts,
    required this.ratedW,
    required this.valueText,
    this.segments = 36,
    this.height = 46,
  });

  static Level _level(double? w, double rated) {
    if (w == null) return Level.unknown;
    final r = w.abs() / rated;
    return r > 1 ? Level.over : (r >= 0.9 ? Level.warn : Level.ok);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final level = _level(watts, ratedW);
    final target = watts == null ? 0.0 : (watts!.abs() / (ratedW * 1.2)).clamp(0.0, 1.0);
    final still = MediaQuery.of(context).disableAnimations;

    return GlowBox(
      active: level == Level.over,
      borderRadius: BorderRadius.circular(12),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Semantics(
        label: 'Összteljesítmény: $valueText, ${levelText(level)}',
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(valueText,
                      style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const Spacer(),
                  Text('${levelText(level)}  ·  max ${fmtNum(ratedW / 1000, 1)} kW',
                      style: theme.textTheme.bodySmall),
                ],
              ),
              const SizedBox(height: 6),
              TweenAnimationBuilder<double>(
                tween: Tween(end: target),
                duration: still ? Duration.zero : const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => SizedBox(
                  height: height,
                  width: double.infinity,
                  child: CustomPaint(painter: _EqPainter(v, segments)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EqPainter extends CustomPainter {
  final double fraction;
  final int n;
  _EqPainter(this.fraction, this.n);

  @override
  void paint(Canvas canvas, Size size) {
    final gap = size.width / n * 0.22;
    final w = (size.width - gap * (n - 1)) / n;
    final lit = fraction * n;
    for (var i = 0; i < n; i++) {
      final pos = (i + 0.5) / n; // a skála 0..1 (=120% névleges)
      final color = pos < 0.75 ? kLevelGreen : (pos < 0.8333 ? kLevelYellow : kLevelRed);
      // a szegmensek magassága balról jobbra nő, mint a régi LED-es kijelzőkön
      final h = size.height * (0.38 + 0.62 * (i / (n - 1)));
      final on = i < lit.ceil() && (i + 1 <= lit || lit - i > 0.35);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * (w + gap), size.height - h, w, h),
        Radius.circular(w * 0.3),
      );
      if (on) {
        canvas.drawRRect(
          rect,
          Paint()
            ..color = color.withValues(alpha: 0.5)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }
      canvas.drawRRect(rect, Paint()..color = on ? color : color.withValues(alpha: 0.15));
    }
  }

  @override
  bool shouldRepaint(_EqPainter o) => o.fraction != fraction || o.n != n;
}
