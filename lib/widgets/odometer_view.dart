import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// A mérőóra számlapja: fekete egész és piros tizedes dobok, a felismert számjegyekkel.
/// A számjegyek változáskor gördülnek, a bizonytalan dobot sárga keret jelzi.
class OdometerView extends StatelessWidget {
  final int intDigits;
  final int decDigits;

  /// A felismert számjegyek (egész + tizedes, fix hosszal), vagy null, ha még nincs olvasat.
  final String? digits;

  /// A bizonytalan dobok indexe (balról, 0-tól).
  final Set<int> unsure;

  /// Az olvasat nem friss (az utolsó mintán nem sikerült számot olvasni): halványan látszik.
  final bool stale;

  const OdometerView({
    super.key,
    required this.intDigits,
    required this.decDigits,
    required this.digits,
    this.unsure = const {},
    this.stale = false,
  });

  @override
  Widget build(BuildContext context) {
    final total = intDigits + decDigits;
    final anim = MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 240);
    return LayoutBuilder(builder: (ctx, cons) {
      final avail = cons.maxWidth.isFinite ? cons.maxWidth : 320.0;
      final dw = ((avail - 24) / (total == 0 ? 1 : total)).clamp(14.0, 38.0).toDouble();
      final dh = dw * 1.45;
      final children = <Widget>[];
      for (var i = 0; i < total; i++) {
        if (i == intDigits && decDigits > 0) {
          children.add(SizedBox(
            width: dw * 0.4,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Text(',', style: TextStyle(color: Colors.white, fontSize: dh * 0.6, fontWeight: FontWeight.w900)),
            ),
          ));
        }
        final ch = (digits != null && i < digits!.length) ? digits![i] : '–';
        final isDec = i >= intDigits;
        children.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1.5),
          child: Opacity(
            opacity: stale ? 0.45 : 1,
            child: Container(
              width: dw,
              height: dh,
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                color: isDec ? const Color(0xFFC62828) : const Color(0xFF1B1B1B),
                borderRadius: BorderRadius.circular(3),
                border: Border.all(
                  color: unsure.contains(i) ? Colors.amber : Colors.white24,
                  width: unsure.contains(i) ? 2.5 : 1,
                ),
              ),
              child: AnimatedSwitcher(
                duration: anim,
                transitionBuilder: (child, a) {
                  final incoming = child.key == ValueKey('$i$ch');
                  final tween = Tween<Offset>(
                      begin: incoming ? const Offset(0, 1) : const Offset(0, -1), end: Offset.zero);
                  return SlideTransition(position: tween.animate(a), child: child);
                },
                child: Center(
                  key: ValueKey('$i$ch'),
                  child: Text(ch,
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: dh * 0.7,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                ),
              ),
            ),
          ),
        ));
      }
      return Row(mainAxisAlignment: MainAxisAlignment.center, children: children);
    });
  }
}
