import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'widgets/fx.dart';

/// Indítóképernyő: a teljes méretű grafika rövid ideig látszik, aztán áttűnik a
/// kezdőlapra. Egy koppintással át lehet ugrani.
class SplashGate extends StatefulWidget {
  const SplashGate({super.key});

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  static const _asset = 'assets/branding/splash.jpg';
  static const _cream = Color(0xFFF4ECD8);

  Timer? _timer;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 2100), _finish);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // előre betöltjük, hogy ne ugorjon be késve
    precacheImage(const AssetImage(_asset), context);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _finish() {
    if (mounted && !_done) setState(() => _done = true);
  }

  @override
  Widget build(BuildContext context) {
    final fx = FxScope.on(context);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 600),
      switchInCurve: Curves.easeOutCubic,
      // a nyitókép kifelé „elrepül”, a kezdőlap a helyére nő
      transitionBuilder: (child, anim) {
        if (!fx) return FadeTransition(opacity: anim, child: child);
        final begin = child.key == const ValueKey('splash') ? 1.18 : 0.94;
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(scale: Tween(begin: begin, end: 1.0).animate(anim), child: child),
        );
      },
      child: _done
          ? const HomeScreen(key: ValueKey('home'))
          : GestureDetector(
              key: const ValueKey('splash'),
              behavior: HitTestBehavior.opaque,
              onTap: _finish,
              child: Scaffold(
                backgroundColor: _cream,
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 1.0, end: fx ? 1.12 : 1.0),
                      duration: const Duration(milliseconds: 2600),
                      curve: Curves.easeOut,
                      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
                      child: Image.asset(
                        _asset,
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        frameBuilder: (context, child, frame, sync) => AnimatedOpacity(
                          opacity: (frame != null || sync) ? 1 : 0,
                          duration: const Duration(milliseconds: 300),
                          child: child,
                        ),
                      ),
                    ),
                    const Positioned(left: 0, right: 0, bottom: 48, child: _SplashTitle('Óraleolvasó')),
                  ],
                ),
              ),
            ),
    );
  }
}

/// A cím betűi egymás után, rugózva ugranak a helyükre.
class _SplashTitle extends StatelessWidget {
  final String text;
  const _SplashTitle(this.text);

  static const _style = TextStyle(
    color: Colors.white,
    fontSize: 30,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
    shadows: [Shadow(color: Color(0x99000000), blurRadius: 10, offset: Offset(0, 3))],
  );

  @override
  Widget build(BuildContext context) {
    if (!FxScope.on(context)) return Text(text, textAlign: TextAlign.center, style: _style);
    const total = 1300.0;
    return Semantics(
      label: text,
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: total),
          duration: const Duration(milliseconds: 1300),
          builder: (_, ms, __) => Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < text.length; i++)
                _letter(text[i], ((ms - 150 - i * 60) / 450).clamp(0.0, 1.0).toDouble()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _letter(String ch, double t) => Opacity(
        opacity: Curves.easeOut.transform(t),
        child: Transform.translate(
          offset: Offset(0, 40 * (1 - Curves.easeOutBack.transform(t))),
          child: Text(ch, style: _style),
        ),
      );
}
