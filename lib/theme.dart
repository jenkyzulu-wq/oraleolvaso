import 'package:flutter/material.dart';

import 'control_style.dart';
import 'settings.dart';
import 'widgets/fx.dart';

/// Választható színvilágok (a Material 3 színsémát ebből a színből generáljuk).
const List<({String name, Color color})> kPalettes = [
  (name: 'Türkiz', color: Color(0xFF00897B)),
  (name: 'Kék', color: Color(0xFF1E88E5)),
  (name: 'Indigó', color: Color(0xFF5C6BC0)),
  (name: 'Lila', color: Color(0xFF8E24AA)),
  (name: 'Rózsa', color: Color(0xFFD81B60)),
  (name: 'Narancs', color: Color(0xFFF4511E)),
  (name: 'Borostyán', color: Color(0xFFFFA000)),
  (name: 'Zöld', color: Color(0xFF43A047)),
  (name: 'Mérőóra', color: Color(0xFFB8454A)),
];

/// A „Mérőóra” színvilág indexe: a nyitóképernyő krém, barackszín, rózsaszín és pirosas színei.
const int kMeterPalette = 8;

/// A nyitóképernyő színeiből kézzel megírt színséma: meleg krém felületek, rózsás-piros
/// kiemelés (a számlap piros dobjai), espresszóbarna szöveg és a vízóra kékje harmadlagosként.
ColorScheme meterScheme(Brightness b) {
  final base = ColorScheme.fromSeed(seedColor: const Color(0xFFB8454A), brightness: b);
  if (b == Brightness.light) {
    return base.copyWith(
      primary: const Color(0xFFB8454A),
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFF6D2CB),
      onPrimaryContainer: const Color(0xFF4A1E1E),
      secondary: const Color(0xFF5D413D),
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFEBD9C7),
      onSecondaryContainer: const Color(0xFF3A2724),
      tertiary: const Color(0xFF2F5D9E),
      onTertiary: Colors.white,
      tertiaryContainer: const Color(0xFFD5E3F7),
      onTertiaryContainer: const Color(0xFF0F2A50),
      surface: const Color(0xFFF8EEDD),
      onSurface: const Color(0xFF3B2A27),
      onSurfaceVariant: const Color(0xFF6B524D),
      surfaceContainerLowest: const Color(0xFFFFFAF0),
      surfaceContainerLow: const Color(0xFFFBF1E0),
      surfaceContainer: const Color(0xFFF3E2CD),
      surfaceContainerHigh: const Color(0xFFEDD8C3),
      surfaceContainerHighest: const Color(0xFFE6CDB9),
      outline: const Color(0xFFA5857D),
      outlineVariant: const Color(0xFFDCC1B3),
      surfaceTint: Colors.transparent,
    );
  }
  return base.copyWith(
    primary: const Color(0xFFF0968F),
    onPrimary: const Color(0xFF4A1414),
    primaryContainer: const Color(0xFF8E2F33),
    onPrimaryContainer: const Color(0xFFFFDAD5),
    secondary: const Color(0xFFD9B8A7),
    onSecondary: const Color(0xFF3A2724),
    secondaryContainer: const Color(0xFF5D413D),
    onSecondaryContainer: const Color(0xFFF5E6D3),
    tertiary: const Color(0xFFA9C7F5),
    onTertiary: const Color(0xFF0F2A50),
    tertiaryContainer: const Color(0xFF2F4F7E),
    onTertiaryContainer: const Color(0xFFD5E3F7),
    surface: const Color(0xFF2A1D1B),
    onSurface: const Color(0xFFF5E6D3),
    onSurfaceVariant: const Color(0xFFD7BFB4),
    surfaceContainerLowest: const Color(0xFF201513),
    surfaceContainerLow: const Color(0xFF2F211F),
    surfaceContainer: const Color(0xFF382826),
    surfaceContainerHigh: const Color(0xFF433230),
    surfaceContainerHighest: const Color(0xFF4F3B38),
    outline: const Color(0xFF9C8179),
    outlineVariant: const Color(0xFF54413D),
    surfaceTint: Colors.transparent,
  );
}

ThemeData buildTheme(Settings s, Brightness brightness) {
  final index = s.paletteIndex.clamp(0, kPalettes.length - 1).toInt();
  var scheme = index == kMeterPalette
      ? meterScheme(brightness)
      : ColorScheme.fromSeed(seedColor: kPalettes[index].color, brightness: brightness);
  if (brightness == Brightness.dark && s.amoled) {
    scheme = scheme.copyWith(
      surface: Colors.black,
      surfaceContainerLowest: Colors.black,
      surfaceContainerLow: const Color(0xFF0C0C0C),
      surfaceContainer: const Color(0xFF131313),
      surfaceContainerHigh: const Color(0xFF191919),
      surfaceContainerHighest: const Color(0xFF212121),
    );
  }

  final cs = ControlStyle.parse(s.controlStyle);
  final steam = cs == ControlStyle.steampunk;
  if (steam) {
    final dark = brightness == Brightness.dark;
    scheme = scheme.copyWith(
      primary: dark ? const Color(0xFFD9A441) : kCopper,
      onPrimary: dark ? kLeather : Colors.white,
      primaryContainer: dark ? const Color(0xFF5A3E14) : const Color(0xFFE6C98A),
      onPrimaryContainer: dark ? kParchment : kLeather,
      secondary: kBrass,
      surface: dark ? const Color(0xFF241A11) : const Color(0xFFF4E9CC),
      onSurface: dark ? kParchment : kLeather,
      surfaceContainerLow: dark ? kLeather : kParchment,
      surfaceContainer: dark ? const Color(0xFF4A3320) : const Color(0xFFE8D6A8),
      surfaceContainerHigh: dark ? const Color(0xFF55391F) : const Color(0xFFE0CC9A),
      surfaceContainerHighest: dark ? const Color(0xFF63442A) : const Color(0xFFD8C18C),
      outline: kBrass,
      outlineVariant: dark ? const Color(0xFF7A5A28) : const Color(0xFFB59A5E),
    );
  }
  final fieldRadius = BorderRadius.circular(cs.fieldRadius);
  final btnShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(cs.buttonRadius));
  final fancy = cs == ControlStyle.raised || cs == ControlStyle.glossy || cs == ControlStyle.clay || steam;
  final outlinedFields = cs == ControlStyle.simple || cs == ControlStyle.retro || steam;
  final fieldBorderColor = cs == ControlStyle.retro ? scheme.onSurface : scheme.outline;
  OutlineInputBorder fb(Color c, double w) => OutlineInputBorder(
      borderRadius: fieldRadius, borderSide: BorderSide(color: c, width: w));
  // Gomb háttere a stílus szerint (színátmenet / fény / árnyék).
  Widget Function(BuildContext, Set<WidgetState>, Widget?)? filledBg;
  if (cs == ControlStyle.raised || cs == ControlStyle.glossy || cs == ControlStyle.inset || cs == ControlStyle.clay || steam) {
    filledBg = (context, states, child) {
      if (states.contains(WidgetState.disabled)) return child ?? const SizedBox.shrink();
      final p = scheme.primary;
      final pressed = states.contains(WidgetState.pressed);
      final List<Color> colors;
      List<double>? stops;
      switch (cs) {
        case ControlStyle.glossy:
          colors = [
            Color.lerp(p, Colors.white, 0.55)!,
            Color.lerp(p, Colors.white, 0.12)!,
            p,
            Color.lerp(p, Colors.black, 0.15)!,
          ];
          stops = const [0.0, 0.48, 0.5, 1.0];
        case ControlStyle.steampunk:
          colors = pressed
              ? [const Color(0xFF8A5A1E), const Color(0xFFD9A441)]
              : [const Color(0xFFE9C26A), kBrass, const Color(0xFF8A5A1E)];
        case ControlStyle.clay:
          colors = pressed
              ? [Color.lerp(p, Colors.black, 0.12)!, p]
              : [Color.lerp(p, Colors.white, 0.22)!, p, Color.lerp(p, Colors.black, 0.10)!];
          stops = pressed ? null : const [0.0, 0.5, 1.0];
        case ControlStyle.inset:
          colors = [Color.lerp(p, Colors.black, 0.3)!, p];
          stops = const [0.0, 0.5];
        default:
          colors = pressed
              ? [Color.lerp(p, Colors.black, 0.15)!, Color.lerp(p, Colors.white, 0.1)!]
              : [Color.lerp(p, Colors.white, 0.25)!, Color.lerp(p, Colors.black, 0.18)!];
      }
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(cs.buttonRadius),
          gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors, stops: stops),
          border: steam ? Border.all(color: kLeather, width: 2) : null,
          boxShadow: cs == ControlStyle.clay && !pressed
              ? [BoxShadow(color: p.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 6))]
              : (cs == ControlStyle.raised || steam) && !pressed
                  ? const [BoxShadow(color: Color(0x55000000), blurRadius: 6, offset: Offset(2, 4))]
                  : null,
        ),
        child: child,
      );
    };
  }
  return ThemeData(
    useMaterial3: true,
    extensions: [ControlStyleExt(cs)],
    colorScheme: scheme,
    fontFamily: steam ? 'serif' : null,
    pageTransitionsTheme: s.effects
        ? const PageTransitionsTheme(builders: {TargetPlatform.android: FxPageTransitionsBuilder()})
        : null,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      centerTitle: false,
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: scheme.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 5),
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(cs.cardRadius),
        side: cs == ControlStyle.clay
            ? BorderSide.none
            : BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      border: outlinedFields ? fb(fieldBorderColor, 1.2) : OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide.none),
      enabledBorder: outlinedFields
          ? fb(fieldBorderColor, cs == ControlStyle.retro ? 2 : 1.2)
          : cs == ControlStyle.inset
              ? fb(scheme.outline.withValues(alpha: 0.6), 1.5)
              : OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: scheme.error, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: btnShape,
        elevation: fancy ? 0 : null,
        foregroundColor: steam ? kLeather : null,
        backgroundBuilder: filledBg,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: btnShape,
        side: cs == ControlStyle.retro
            ? BorderSide(color: scheme.onSurface, width: 2.5)
            : steam
                ? const BorderSide(color: kBrass, width: 2.5)
                : null,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(cs.cardRadius)),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(cs.buttonRadius.clamp(2, 12).toDouble())),
      side: BorderSide(color: scheme.outlineVariant),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(cs.cardRadius + 6)),
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(cs.fieldRadius)),
    ),
  );
}

/// Kör alakú színminta-választó: a kiválasztottat pipa is jelzi (nem csak a szín).
class PaletteSwatch extends StatelessWidget {
  final Color color;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  const PaletteSwatch({
    super.key,
    required this.color,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      child: Tooltip(
        message: name,
        child: InkResponse(
          onTap: onTap,
          radius: 30,
          child: AnimatedContainer(
            duration: MediaQuery.of(context).disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 180),
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: selected ? Border.all(color: onSurface, width: 3) : null,
            ),
            child: selected ? const Icon(Icons.check, color: Colors.white) : null,
          ),
        ),
      ),
    );
  }
}
