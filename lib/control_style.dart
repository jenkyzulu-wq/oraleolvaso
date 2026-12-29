// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// A kezelőelemek (kártya, gomb, mező) formavilága. A színeket a téma adja; a forma
/// alapból a témáé, de a Beállításokban külön is választható.
enum ControlStyle {
  modern('Modern'),
  simple('Egyszerű'),
  raised('Domború 3D'),
  inset('Süllyesztett'),
  glossy('Csillogó'),
  clay('Agyag'),
  soft('Puha, kerek'),
  glass('Üveg'),
  neon('Neon keret'),
  minimal('Minimál'),
  retro('Retró'),
  brutal('Neobrutalista'),
  instrument('Műszer (csavarokkal)'),
  steampunk('Steampunk (sárgaréz)'),
  terminal('Terminál'),
  blueprint('Tervrajz');

  const ControlStyle(this.label);

  /// A forma neve a választólistában.
  final String label;

  double get cardRadius => switch (this) {
        ControlStyle.modern => 16,
        ControlStyle.simple => 10,
        ControlStyle.raised => 18,
        ControlStyle.inset => 14,
        ControlStyle.glossy => 20,
        ControlStyle.clay => 26,
        ControlStyle.soft => 30,
        ControlStyle.glass => 24,
        ControlStyle.neon => 14,
        ControlStyle.minimal => 2,
        ControlStyle.retro => 14,
        ControlStyle.brutal => 6,
        ControlStyle.instrument => 16,
        ControlStyle.steampunk => 10,
        ControlStyle.terminal => 0,
        ControlStyle.blueprint => 4,
      };

  double get buttonRadius => switch (this) {
        ControlStyle.modern => 12,
        ControlStyle.simple => 8,
        ControlStyle.raised => 14,
        ControlStyle.inset => 10,
        ControlStyle.glossy => 100,
        ControlStyle.clay => 100,
        ControlStyle.soft => 100,
        ControlStyle.glass => 100,
        ControlStyle.neon => 10,
        ControlStyle.minimal => 2,
        ControlStyle.retro => 8,
        ControlStyle.brutal => 6,
        ControlStyle.instrument => 8,
        ControlStyle.steampunk => 8,
        ControlStyle.terminal => 0,
        ControlStyle.blueprint => 4,
      };

  double get fieldRadius => switch (this) {
        ControlStyle.modern => 12,
        ControlStyle.simple => 8,
        ControlStyle.raised => 12,
        ControlStyle.inset => 10,
        ControlStyle.glossy => 18,
        ControlStyle.clay => 18,
        ControlStyle.soft => 22,
        ControlStyle.glass => 18,
        ControlStyle.neon => 10,
        ControlStyle.minimal => 2,
        ControlStyle.retro => 8,
        ControlStyle.brutal => 6,
        ControlStyle.instrument => 8,
        ControlStyle.steampunk => 8,
        ControlStyle.terminal => 0,
        ControlStyle.blueprint => 4,
      };

  /// A kártya külső margója (a kemény árnyéknak hely kell).
  EdgeInsets get cardMargin => switch (this) {
        ControlStyle.brutal => const EdgeInsets.fromLTRB(2, 6, 8, 10),
        ControlStyle.retro => const EdgeInsets.fromLTRB(2, 6, 6, 9),
        ControlStyle.clay => const EdgeInsets.fromLTRB(2, 5, 2, 12),
        ControlStyle.raised => const EdgeInsets.fromLTRB(2, 6, 2, 12),
        _ => const EdgeInsets.symmetric(vertical: 5),
      };
}

/// A stílus elérése a témából.
class ControlStyleExt extends ThemeExtension<ControlStyleExt> {
  final ControlStyle style;
  const ControlStyleExt(this.style);

  @override
  ControlStyleExt copyWith({ControlStyle? style}) => ControlStyleExt(style ?? this.style);

  @override
  ControlStyleExt lerp(ThemeExtension<ControlStyleExt>? other, double t) =>
      t < 0.5 || other is! ControlStyleExt ? this : other;
}

ControlStyle controlStyleOf(BuildContext context) =>
    Theme.of(context).extension<ControlStyleExt>()?.style ?? ControlStyle.modern;

/// Steampunk fémszínek.
const Color kBrass = Color(0xFFB5883E);
const Color kCopper = Color(0xFFB87333);
const Color kLeather = Color(0xFF3B2716);
const Color kParchment = Color(0xFFEFE0BC);

Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

/// A műszerkeret fémszíne (világos és sötét módban).
List<Color> _metal(bool dark) => dark
    ? const [Color(0xFF80858D), Color(0xFF3A3E44), Color(0xFF62666D)]
    : const [Color(0xFFF4F5F7), Color(0xFFB4B9C0), Color(0xFFDDE0E4)];

/// A stílusnak megfelelő háttér/árnyék leírás egy adott alapszínhez.
BoxDecoration controlDecoration(ControlStyle style, ColorScheme scheme, Color base,
    {double? radius}) {
  final dark = scheme.brightness == Brightness.dark;
  final r = BorderRadius.circular(radius ?? style.cardRadius);
  final shade = dark ? Colors.black.withValues(alpha: 0.65) : const Color(0x33000000);
  switch (style) {
    case ControlStyle.modern:
      return BoxDecoration(
        color: base,
        borderRadius: r,
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      );
    case ControlStyle.simple:
      // egyszínű, keret és árnyék nélküli lap
      return BoxDecoration(color: _mix(base, scheme.onSurface, 0.05), borderRadius: r);
    case ControlStyle.raised:
      // kiemelkedő lap: fényes bal felső sarok, vastag alsó él
      return BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_mix(base, Colors.white, dark ? 0.10 : 0.6), base, _mix(base, Colors.black, 0.06)],
        ),
        boxShadow: [
          BoxShadow(color: _mix(base, Colors.black, dark ? 0.55 : 0.24), offset: const Offset(0, 5)),
          BoxShadow(color: shade, blurRadius: 12, offset: const Offset(0, 8)),
        ],
      );
    case ControlStyle.inset:
      // a lapba mélyedő mező: sötét felső belső él, világos alsó perem
      return BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _mix(base, Colors.black, dark ? 0.45 : 0.14),
            _mix(base, Colors.black, dark ? 0.15 : 0.04),
            _mix(base, Colors.black, dark ? 0.08 : 0.02),
          ],
          stops: const [0, 0.14, 1],
        ),
        border: Border.all(color: _mix(base, Colors.black, dark ? 0.6 : 0.2), width: 1.2),
        boxShadow: [
          BoxShadow(color: Colors.white.withValues(alpha: dark ? 0.10 : 0.9), offset: const Offset(0, 1.5)),
        ],
      );
    case ControlStyle.glossy:
      // fényes, lakkozott felület éles fénysávval
      return BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _mix(base, Colors.white, dark ? 0.22 : 0.85),
            _mix(base, Colors.white, dark ? 0.08 : 0.35),
            base,
            _mix(base, scheme.primary, 0.10),
          ],
          stops: const [0, 0.42, 0.44, 1],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: dark ? 0.22 : 0.9)),
        boxShadow: [BoxShadow(color: shade, blurRadius: 10, offset: const Offset(0, 4))],
      );
    case ControlStyle.soft:
      // lapos, keret nélküli, nagyon puha árnyék
      return BoxDecoration(
        color: base,
        borderRadius: r,
        boxShadow: [BoxShadow(color: shade.withValues(alpha: 0.10), blurRadius: 24, offset: const Offset(0, 10))],
      );
    case ControlStyle.glass:
      // tejüveg: a lap színátmenete átsejlik
      return BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base.withValues(alpha: dark ? 0.70 : 0.80),
            base.withValues(alpha: dark ? 0.40 : 0.45),
          ],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: dark ? 0.18 : 0.8), width: 1.2),
      );
    case ControlStyle.neon:
      return BoxDecoration(
        color: base,
        borderRadius: r,
        border: Border.all(color: scheme.primary.withValues(alpha: 0.65), width: 1.2),
        boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: dark ? 0.28 : 0.16), blurRadius: 18)],
      );
    case ControlStyle.minimal:
      return BoxDecoration(
        color: base,
        borderRadius: r,
        border: Border.all(color: scheme.outlineVariant),
      );
    case ControlStyle.retro:
      // régi készülékek előlapja: kettős keret és elcsúsztatott árnyék
      return BoxDecoration(
        color: _mix(base, scheme.primary, 0.05),
        borderRadius: r,
        border: Border.all(color: scheme.primary, width: 2),
        boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: 0.35), offset: const Offset(4, 4))],
      );
    case ControlStyle.instrument:
      // fém műszerkeret; a belső számlapot a StyledCard rajzolja rá
      return BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _metal(dark),
        ),
        border: Border.all(color: dark ? Colors.black : const Color(0xFF7D828A)),
        boxShadow: [BoxShadow(color: shade, blurRadius: 8, offset: const Offset(0, 4))],
      );
    case ControlStyle.steampunk:
      return BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_mix(base, const Color(0xFFD9A441), dark ? 0.10 : 0.12), _mix(base, Colors.black, 0.12)],
        ),
        border: Border.all(color: kBrass, width: 3),
        boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 6, offset: Offset(2, 3))],
      );
    case ControlStyle.clay:
      // puha, agyagszerű felület: finom fényes felső él, meleg, nagy sugarú árnyék
      return BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_mix(base, Colors.white, dark ? 0.06 : 0.45), base],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: dark ? 0.08 : 0.7), width: 1.2),
        boxShadow: [
          BoxShadow(
              color: (dark ? Colors.black : const Color(0xFF8C4A44)).withValues(alpha: dark ? 0.5 : 0.18),
              blurRadius: 18,
              offset: const Offset(0, 8)),
        ],
      );
    case ControlStyle.brutal:
      return BoxDecoration(
        color: base,
        borderRadius: r,
        border: Border.all(color: scheme.outline, width: 2.5),
        boxShadow: [BoxShadow(color: scheme.outline, offset: const Offset(5, 5))],
      );
    case ControlStyle.terminal:
      return BoxDecoration(
        color: base,
        border: Border.all(color: scheme.primary.withValues(alpha: 0.25)),
      );
    case ControlStyle.blueprint:
      // a szaggatott keretet a StyledCard rajzolja rá
      return BoxDecoration(color: _mix(base, scheme.tertiary, 0.04), borderRadius: r);
  }
}

/// A kitöltött gomb háttere a stílus szerint; null: az alapértelmezett egyszínű gomb.
BoxDecoration? buttonDecoration(ControlStyle style, ColorScheme scheme, {required bool pressed}) {
  final dark = scheme.brightness == Brightness.dark;
  final p = scheme.primary;
  final radius = BorderRadius.circular(style.buttonRadius);
  switch (style) {
    case ControlStyle.modern:
    case ControlStyle.simple:
    case ControlStyle.soft:
    case ControlStyle.minimal:
      return null;
    case ControlStyle.raised:
      return BoxDecoration(
        borderRadius: radius,
        color: p,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_mix(p, Colors.white, 0.12), p],
        ),
        boxShadow: pressed
            ? null
            : [BoxShadow(color: _mix(p, Colors.black, 0.45), offset: const Offset(0, 4))],
      );
    case ControlStyle.inset:
      return BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_mix(p, Colors.black, pressed ? 0.40 : 0.28), p, p],
          stops: const [0, 0.3, 1],
        ),
        border: Border.all(color: _mix(p, Colors.black, 0.35), width: 1.2),
      );
    case ControlStyle.glossy:
      return BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _mix(p, Colors.white, pressed ? 0.10 : 0.35),
            _mix(p, Colors.white, pressed ? 0.02 : 0.14),
            p,
            _mix(p, Colors.black, 0.08),
          ],
          stops: const [0, 0.46, 0.48, 1],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.45)),
      );
    case ControlStyle.clay:
      return BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: pressed
              ? [_mix(p, Colors.black, 0.12), p]
              : [_mix(p, Colors.white, 0.22), p, _mix(p, Colors.black, 0.10)],
          stops: pressed ? null : const [0.0, 0.5, 1.0],
        ),
        boxShadow: pressed
            ? null
            : [BoxShadow(color: p.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 6))],
      );
    case ControlStyle.glass:
      return BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(colors: [p, _mix(p, scheme.tertiary, pressed ? 0.8 : 0.45)]),
        border: Border.all(color: Colors.white.withValues(alpha: dark ? 0.35 : 0.7)),
      );
    case ControlStyle.neon:
      return BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(colors: [p, _mix(p, scheme.tertiary, pressed ? 0.9 : 0.6)]),
        boxShadow: [BoxShadow(color: p.withValues(alpha: pressed ? 0.25 : 0.55), blurRadius: 16)],
      );
    case ControlStyle.retro:
      return BoxDecoration(
        borderRadius: radius,
        color: p,
        border: Border.all(color: _mix(p, Colors.black, 0.45), width: 2),
        boxShadow: pressed
            ? null
            : [BoxShadow(color: _mix(p, Colors.black, 0.45), offset: const Offset(3, 3))],
      );
    case ControlStyle.brutal:
      return BoxDecoration(
        borderRadius: radius,
        color: p,
        border: Border.all(color: scheme.outline, width: 2.5),
        boxShadow: pressed ? null : [BoxShadow(color: scheme.outline, offset: const Offset(4, 4))],
      );
    case ControlStyle.instrument:
      return BoxDecoration(
        borderRadius: radius,
        color: p,
        border: Border.all(color: _metal(dark)[1], width: 3),
        boxShadow: pressed
            ? null
            : const [BoxShadow(color: Color(0x55000000), blurRadius: 5, offset: Offset(0, 3))],
      );
    case ControlStyle.steampunk:
      return BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: pressed
              ? const [Color(0xFF8A5A1E), Color(0xFFD9A441)]
              : const [Color(0xFFE9C26A), kBrass, Color(0xFF8A5A1E)],
        ),
        border: Border.all(color: kLeather, width: 2),
        boxShadow: pressed
            ? null
            : const [BoxShadow(color: Color(0x55000000), blurRadius: 6, offset: Offset(2, 4))],
      );
    case ControlStyle.terminal:
    case ControlStyle.blueprint:
      // átlátszó hatású, de fedő kitöltés halvány fő színnel
      return BoxDecoration(
        borderRadius: radius,
        color: Color.alphaBlend(p.withValues(alpha: pressed ? 0.28 : 0.12), scheme.surface),
        border: Border.all(color: p, width: 1.5),
      );
  }
}

/// A gomb feliratának színe, ha a stílus eltér az alaptól.
Color? buttonForeground(ControlStyle style, ColorScheme scheme) => switch (style) {
      ControlStyle.steampunk => kLeather,
      ControlStyle.terminal || ControlStyle.blueprint => scheme.onSurface,
      _ => null,
    };

/// A körvonalas gombok kerete; null: az alapértelmezett.
BorderSide? buttonSide(ControlStyle style, ColorScheme scheme) => switch (style) {
      ControlStyle.brutal => BorderSide(color: scheme.outline, width: 2.5),
      ControlStyle.steampunk => const BorderSide(color: kBrass, width: 2.5),
      ControlStyle.neon => BorderSide(color: scheme.tertiary, width: 1.5),
      ControlStyle.retro => BorderSide(color: scheme.primary, width: 2),
      ControlStyle.instrument =>
        BorderSide(color: _metal(scheme.brightness == Brightness.dark)[1], width: 2.5),
      ControlStyle.terminal || ControlStyle.blueprint => BorderSide(color: scheme.primary, width: 1.2),
      _ => null,
    };

/// A sima `Card` és a párbeszédablakok kerete.
BorderSide cardBorderSide(ControlStyle style, ColorScheme scheme) {
  final dark = scheme.brightness == Brightness.dark;
  return switch (style) {
    ControlStyle.clay ||
    ControlStyle.soft ||
    ControlStyle.simple ||
    ControlStyle.raised =>
      BorderSide.none,
    ControlStyle.neon => BorderSide(color: scheme.primary.withValues(alpha: 0.55), width: 1.2),
    ControlStyle.glass || ControlStyle.glossy =>
      BorderSide(color: Colors.white.withValues(alpha: dark ? 0.18 : 0.8)),
    ControlStyle.brutal => BorderSide(color: scheme.outline, width: 2.5),
    ControlStyle.retro => BorderSide(color: scheme.primary, width: 2),
    ControlStyle.instrument => BorderSide(color: _metal(dark)[1], width: 4),
    ControlStyle.terminal || ControlStyle.blueprint => BorderSide(color: scheme.primary, width: 1.2),
    ControlStyle.minimal || ControlStyle.inset => BorderSide(color: scheme.outlineVariant),
    ControlStyle.modern || ControlStyle.steampunk =>
      BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
  };
}

/// A `Card` helyett használt, a kiválasztott kezelőelem-stílust követő kártya.
class StyledCard extends StatelessWidget {
  final Widget? child;
  final Color? color;
  final EdgeInsetsGeometry? margin;
  final Clip clipBehavior;

  const StyledCard({
    super.key,
    this.child,
    this.color,
    this.margin,
    this.clipBehavior = Clip.none,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = controlStyleOf(context);
    final base = color ?? scheme.surfaceContainerLow;
    final deco = controlDecoration(style, scheme, base);
    final radius = style.cardRadius;
    Widget body = Material(
      type: MaterialType.transparency,
      borderRadius: radius == 0 ? null : BorderRadius.circular(radius),
      clipBehavior: clipBehavior,
      child: child,
    );
    // műszer: a fémkereten belül külön számlap
    if (style == ControlStyle.instrument) {
      body = Padding(
        padding: const EdgeInsets.all(10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: base,
            borderRadius: BorderRadius.circular(radius - 7),
            border: Border.all(color: Colors.black26),
          ),
          child: body,
        ),
      );
    }
    final painter = switch (style) {
      ControlStyle.retro => _InnerFramePainter(scheme.primary.withValues(alpha: 0.45), radius - 5),
      ControlStyle.terminal => _CornerPainter(scheme.primary),
      ControlStyle.blueprint => _DashPainter(scheme.primary.withValues(alpha: 0.8), radius),
      _ => null,
    };
    final Widget? screw = switch (style) {
      ControlStyle.steampunk => const _Rivet(),
      ControlStyle.instrument => const _Screw(),
      _ => null,
    };
    return Padding(
      padding: margin ?? style.cardMargin,
      child: DecoratedBox(
        decoration: deco,
        child: CustomPaint(
          foregroundPainter: painter,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              body,
              if (screw != null)
                for (final a in const [
                  Alignment.topLeft,
                  Alignment.topRight,
                  Alignment.bottomLeft,
                  Alignment.bottomRight,
                ])
                  Positioned.fill(child: Align(alignment: a, child: screw)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Szegecs a steampunk kártyák sarkában.
class _Rivet extends StatelessWidget {
  const _Rivet();

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: Padding(
        padding: EdgeInsets.all(3),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              center: Alignment(-0.4, -0.4),
              colors: [Color(0xFFF3D08A), kBrass, Color(0xFF5A3E14)],
            ),
          ),
          child: SizedBox(width: 9, height: 9),
        ),
      ),
    );
  }
}

/// Hornyos fejű csavar a műszerkeret sarkaiban.
class _Screw extends StatelessWidget {
  const _Screw();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Container(
          width: 9,
          height: 9,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              center: Alignment(-0.4, -0.4),
              colors: [Color(0xFFFFFFFF), Color(0xFF9AA0A8), Color(0xFF4A4F57)],
            ),
          ),
          child: Transform.rotate(
            angle: 0.7,
            child: const ColoredBox(color: Color(0xFF2B2E33), child: SizedBox(width: 6.5, height: 1.4)),
          ),
        ),
      ),
    );
  }
}

/// Belső díszvonal a retró kártyákon.
class _InnerFramePainter extends CustomPainter {
  final Color color;
  final double radius;
  _InnerFramePainter(this.color, this.radius);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 12 || size.height <= 12) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius((Offset.zero & size).deflate(5), Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_InnerFramePainter o) => o.color != color || o.radius != radius;
}

/// Saroklécek a terminál stílusú kártyákon.
class _CornerPainter extends CustomPainter {
  final Color color;
  _CornerPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    const l = 14.0;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = color;
    final w = size.width, h = size.height;
    canvas.drawPath(
      Path()
        ..moveTo(0, l)
        ..lineTo(0, 0)
        ..lineTo(l, 0)
        ..moveTo(w - l, 0)
        ..lineTo(w, 0)
        ..lineTo(w, l)
        ..moveTo(w, h - l)
        ..lineTo(w, h)
        ..lineTo(w - l, h)
        ..moveTo(l, h)
        ..lineTo(0, h)
        ..lineTo(0, h - l),
      p,
    );
  }

  @override
  bool shouldRepaint(_CornerPainter o) => o.color != color;
}

/// Szaggatott körvonal a tervrajz stílushoz.
class _DashPainter extends CustomPainter {
  final Color color;
  final double radius;
  _DashPainter(this.color, this.radius);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)));
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = color;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 11) {
        canvas.drawPath(m.extractPath(d, d + 7), p);
      }
    }
  }

  @override
  bool shouldRepaint(_DashPainter o) => o.color != color || o.radius != radius;
}
