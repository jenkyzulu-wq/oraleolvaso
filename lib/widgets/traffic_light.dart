// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/p1_levels.dart';

const Color kLevelGreen = Color(0xFF2E9E5B);
const Color kLevelYellow = Color(0xFFF2B01E);
const Color kLevelRed = Color(0xFFE5484D);

Color levelColor(Level l, BuildContext context) => switch (l) {
      Level.ok => kLevelGreen,
      Level.warn => kLevelYellow,
      Level.over => kLevelRed,
      Level.unknown => Theme.of(context).colorScheme.outline,
    };

/// A szint szöveges neve (hogy a jelzés ne csak színből derüljön ki).
String levelText(Level l) => switch (l) {
      Level.ok => 'rendben',
      Level.warn => 'a határ közelében',
      Level.over => 'túllépés',
      Level.unknown => 'nincs adat',
    };

/// Függőleges szemafor: felül piros, középen sárga, alul zöld lámpa; az aktuális szint
/// világít (a piros fénylik is), a többi halvány.
class TrafficLight extends StatelessWidget {
  final Level level;
  final double lamp; // egy lámpa átmérője

  const TrafficLight({super.key, required this.level, this.lamp = 14});

  @override
  Widget build(BuildContext context) {
    Widget bulb(Level mine, Color c) {
      final lit = level == mine;
      return Container(
        width: lamp,
        height: lamp,
        margin: EdgeInsets.symmetric(vertical: lamp * 0.12),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: lit ? c : c.withValues(alpha: 0.16),
          boxShadow: lit
              ? [BoxShadow(color: c.withValues(alpha: mine == Level.over ? 0.8 : 0.45), blurRadius: mine == Level.over ? 12 : 6, spreadRadius: mine == Level.over ? 2 : 0)]
              : null,
        ),
      );
    }

    return Semantics(
      label: 'Jelzőlámpa: ${levelText(level)}',
      child: ExcludeSemantics(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: lamp * 0.22, vertical: lamp * 0.1),
          decoration: BoxDecoration(
            color: const Color(0xFF26282C),
            borderRadius: BorderRadius.circular(lamp * 0.8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              bulb(Level.over, kLevelRed),
              bulb(Level.warn, kLevelYellow),
              bulb(Level.ok, kLevelGreen),
            ],
          ),
        ),
      ),
    );
  }
}

/// A gyermek mögé piros, lüktető fényhatást (glow) rak, ha [active]. Csökkentett mozgásnál
/// (kisegítő beállítás) a fény nem lüktet, de látszik.
class GlowBox extends StatefulWidget {
  final bool active;
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;

  const GlowBox({
    super.key,
    required this.active,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.padding = const EdgeInsets.all(8),
  });

  @override
  State<GlowBox> createState() => _GlowBoxState();
}

class _GlowBoxState extends State<GlowBox> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(GlowBox old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.active) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = (widget.active && !still) ? _c.value : 0.5;
        return Container(
          padding: widget.padding,
          decoration: BoxDecoration(
            borderRadius: widget.borderRadius,
            color: widget.active ? kLevelRed.withValues(alpha: 0.10 + 0.08 * t) : null,
            boxShadow: widget.active
                ? [
                    BoxShadow(
                      color: kLevelRed.withValues(alpha: 0.35 + 0.35 * t),
                      blurRadius: 10 + 12 * t,
                      spreadRadius: 1 + 2 * t,
                    ),
                  ]
                : null,
          ),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}
