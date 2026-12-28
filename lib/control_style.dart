import 'package:flutter/material.dart';

/// A kezelőelemek (kártya, gomb, mező) formavilága; a témák választják (theme.dart).
enum ControlStyle {
  clay,
  modern,
  soft,
  glass,
  neon,
  minimal,
  brutal,
  steampunk;

  double get cardRadius => switch (this) {
        ControlStyle.clay => 26,
        ControlStyle.modern => 16,
        ControlStyle.soft => 30,
        ControlStyle.glass => 24,
        ControlStyle.neon => 14,
        ControlStyle.minimal => 2,
        ControlStyle.brutal => 6,
        ControlStyle.steampunk => 10,
      };

  double get buttonRadius => switch (this) {
        ControlStyle.clay => 100,
        ControlStyle.modern => 12,
        ControlStyle.soft => 100,
        ControlStyle.glass => 100,
        ControlStyle.neon => 10,
        ControlStyle.minimal => 2,
        ControlStyle.brutal => 6,
        ControlStyle.steampunk => 8,
      };

  double get fieldRadius => switch (this) {
        ControlStyle.clay => 18,
        ControlStyle.modern => 12,
        ControlStyle.soft => 22,
        ControlStyle.glass => 18,
        ControlStyle.neon => 10,
        ControlStyle.minimal => 2,
        ControlStyle.brutal => 6,
        ControlStyle.steampunk => 8,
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
  final shade = dark ? Colors.black.withValues(alpha: 0.65) : const Color(0x33000000);
  switch (style) {
    case ControlStyle.modern:
      return BoxDecoration(
        color: base,
        borderRadius: r,
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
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
    // A kemény árnyéknak hely kell a margóban.
    final defMargin = style == ControlStyle.brutal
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
