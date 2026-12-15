import 'package:flutter/material.dart';

/// A kezelőelemek (kártya, gomb, mező, kapcsoló) választható kinézete.
enum ControlStyle {
  modern('Modern', Icons.auto_awesome),
  simple('Egyszerű', Icons.crop_square),
  raised('Domború (3D)', Icons.layers),
  inset('Süllyesztett', Icons.vertical_align_bottom),
  glossy('Csillogó', Icons.flare),
  retro('Retro', Icons.border_style),
  steampunk('Steampunk', Icons.settings),
  clay('Agyag (mérőóra)', Icons.bubble_chart);

  final String label;
  final IconData icon;
  const ControlStyle(this.label, this.icon);

  static ControlStyle parse(String? id) {
    for (final v in values) {
      if (v.name == id) return v;
    }
    return ControlStyle.modern;
  }

  double get cardRadius => switch (this) {
        ControlStyle.modern => 22,
        ControlStyle.simple => 8,
        ControlStyle.raised => 20,
        ControlStyle.inset => 16,
        ControlStyle.glossy => 24,
        ControlStyle.retro => 2,
        ControlStyle.steampunk => 10,
        ControlStyle.clay => 26,
      };

  double get buttonRadius => switch (this) {
        ControlStyle.modern => 100,
        ControlStyle.simple => 6,
        ControlStyle.raised => 16,
        ControlStyle.inset => 14,
        ControlStyle.glossy => 100,
        ControlStyle.retro => 2,
        ControlStyle.steampunk => 8,
        ControlStyle.clay => 100,
      };

  double get fieldRadius => switch (this) {
        ControlStyle.modern => 16,
        ControlStyle.simple => 6,
        ControlStyle.raised => 14,
        ControlStyle.inset => 12,
        ControlStyle.glossy => 18,
        ControlStyle.retro => 2,
        ControlStyle.steampunk => 8,
        ControlStyle.clay => 18,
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

/// A stílusnak megfelelő háttér/árnyék leírás egy adott alapszínhez.
BoxDecoration controlDecoration(ControlStyle style, ColorScheme scheme, Color base,
    {double? radius}) {
  final dark = scheme.brightness == Brightness.dark;
  final r = BorderRadius.circular(radius ?? style.cardRadius);
  final light = dark ? Colors.white.withValues(alpha: 0.10) : Colors.white;
  final shade = dark ? Colors.black.withValues(alpha: 0.65) : const Color(0x33000000);
  switch (style) {
    case ControlStyle.modern:
      return BoxDecoration(
        color: base,
        borderRadius: r,
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      );
    case ControlStyle.simple:
      return BoxDecoration(
        color: base,
        borderRadius: r,
        border: Border.all(color: scheme.outline.withValues(alpha: 0.6)),
      );
    case ControlStyle.raised:
      return BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_mix(base, Colors.white, dark ? 0.07 : 0.55), _mix(base, Colors.black, 0.06)],
        ),
        boxShadow: [
          BoxShadow(color: shade, blurRadius: 10, offset: const Offset(4, 5)),
          BoxShadow(color: light, blurRadius: 8, offset: const Offset(-3, -3)),
        ],
      );
    case ControlStyle.inset:
      return BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_mix(base, Colors.black, dark ? 0.35 : 0.10), _mix(base, Colors.black, 0.02)],
          stops: const [0.0, 0.35],
        ),
        border: Border(
          top: BorderSide(color: shade, width: 2),
          left: BorderSide(color: shade.withValues(alpha: 0.5), width: 1.5),
          bottom: BorderSide(color: light, width: 1.5),
          right: BorderSide(color: light.withValues(alpha: 0.6), width: 1),
        ),
      );
    case ControlStyle.glossy:
      return BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _mix(base, Colors.white, dark ? 0.22 : 0.75),
            _mix(base, Colors.white, dark ? 0.06 : 0.25),
            base,
            _mix(base, Colors.black, 0.08),
          ],
          stops: const [0.0, 0.48, 0.5, 1.0],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: dark ? 0.25 : 0.8)),
        boxShadow: [BoxShadow(color: shade.withValues(alpha: 0.25), blurRadius: 8, offset: const Offset(0, 4))],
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
    case ControlStyle.retro:
      return BoxDecoration(
        color: base,
        borderRadius: r,
        border: Border.all(color: scheme.onSurface, width: 2.5),
        boxShadow: [BoxShadow(color: scheme.onSurface, offset: const Offset(4, 4))],
      );
  }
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
    final deco = controlDecoration(style, scheme, color ?? scheme.surfaceContainerLow);
    final radius = style.cardRadius;
    // Retro/domború árnyékhoz hely kell a margóban.
    final defMargin = (style == ControlStyle.raised || style == ControlStyle.retro)
        ? const EdgeInsets.fromLTRB(2, 6, 8, 10)
        : style == ControlStyle.clay
            ? const EdgeInsets.fromLTRB(2, 5, 2, 12)
        : const EdgeInsets.symmetric(vertical: 5);
    return Padding(
      padding: margin ?? defMargin,
      child: DecoratedBox(
        decoration: deco,
        child: Stack(
          children: [
            Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(radius),
              clipBehavior: clipBehavior == Clip.none ? Clip.none : clipBehavior,
              child: child,
            ),
            if (style == ControlStyle.steampunk) ...[
              for (final a in const [
                Alignment.topLeft,
                Alignment.topRight,
                Alignment.bottomLeft,
                Alignment.bottomRight,
              ])
                Align(alignment: a, child: const _Rivet()),
            ],
          ],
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
