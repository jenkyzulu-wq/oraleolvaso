import 'package:flutter/material.dart';

import 'control_style.dart';
import 'settings.dart';
import 'widgets/fx.dart';

/// Egy téma egyik (világos vagy sötét) változatának alapszínei.
class ThemeTones {
  /// Lap háttere, kártyák, fő szín és a rajta lévő szöveg, kísérő szín, szöveg, keret.
  final Color bg, card, primary, onPrimary, accent, ink, outline;

  /// Színátmenetes lapháttér; ha nincs, a [bg] egyszínű.
  final List<Color>? backdrop;

  const ThemeTones({
    required this.bg,
    required this.card,
    required this.primary,
    required this.onPrimary,
    required this.accent,
    required this.ink,
    required this.outline,
    this.backdrop,
  });
}

/// Teljes téma: színek, a kezelőelemek formája és a betűtípus együtt.
class AppTheme {
  final String id;
  final String name;
  final ControlStyle style;
  final ThemeTones light, dark;
  final String? font;

  const AppTheme({
    required this.id,
    required this.name,
    required this.style,
    required this.light,
    required this.dark,
    this.font,
  });
}

const List<AppTheme> kThemes = [
  AppTheme(
    id: 'meter',
    name: 'Mérőóra',
    style: ControlStyle.clay,
    light: ThemeTones(
      bg: Color(0xFFF8EEDD),
      card: Color(0xFFFBF1E0),
      primary: Color(0xFFB8454A),
      onPrimary: Color(0xFFFFFFFF),
      accent: Color(0xFF2F5D9E),
      ink: Color(0xFF3B2A27),
      outline: Color(0xFFA5857D),
    ),
    dark: ThemeTones(
      bg: Color(0xFF2A1D1B),
      card: Color(0xFF2F211F),
      primary: Color(0xFFF0968F),
      onPrimary: Color(0xFF4A1414),
      accent: Color(0xFFA9C7F5),
      ink: Color(0xFFF5E6D3),
      outline: Color(0xFF9C8179),
    ),
  ),
  AppTheme(
    id: 'neon',
    name: 'Neon éjszaka',
    style: ControlStyle.neon,
    light: ThemeTones(
      bg: Color(0xFFF3F3FF),
      card: Color(0xFFFFFFFF),
      primary: Color(0xFF6A00F4),
      onPrimary: Color(0xFFFFFFFF),
      accent: Color(0xFFC4008A),
      ink: Color(0xFF15122E),
      outline: Color(0xFF8477D9),
    ),
    dark: ThemeTones(
      bg: Color(0xFF060813),
      card: Color(0xFF0E1226),
      primary: Color(0xFF00E5FF),
      onPrimary: Color(0xFF00141A),
      accent: Color(0xFFFF4FD8),
      ink: Color(0xFFE6F6FF),
      outline: Color(0xFF2C7A92),
    ),
  ),
  AppTheme(
    id: 'aurora',
    name: 'Aurora üveg',
    style: ControlStyle.glass,
    light: ThemeTones(
      bg: Color(0xFFEFEBFF),
      card: Color(0xFFFFFFFF),
      primary: Color(0xFF5B39C9),
      onPrimary: Color(0xFFFFFFFF),
      accent: Color(0xFF0A7568),
      ink: Color(0xFF1F1842),
      outline: Color(0xFF9D92C9),
      backdrop: [Color(0xFFE4D9FF), Color(0xFFFFE3F1), Color(0xFFD5F3F1)],
    ),
    dark: ThemeTones(
      bg: Color(0xFF1C1547),
      card: Color(0xFF332B66),
      primary: Color(0xFFBCABFF),
      onPrimary: Color(0xFF1B0F52),
      accent: Color(0xFF5CE6D1),
      ink: Color(0xFFF1EEFF),
      outline: Color(0xFF8C82C4),
      backdrop: [Color(0xFF191043), Color(0xFF3C1D6B), Color(0xFF0A4560)],
    ),
  ),
  AppTheme(
    id: 'minimal',
    name: 'Minimál',
    style: ControlStyle.minimal,
    light: ThemeTones(
      bg: Color(0xFFFFFFFF),
      card: Color(0xFFFFFFFF),
      primary: Color(0xFF111111),
      onPrimary: Color(0xFFFFFFFF),
      accent: Color(0xFFD63A18),
      ink: Color(0xFF111111),
      outline: Color(0xFFBDBDBD),
    ),
    dark: ThemeTones(
      bg: Color(0xFF0A0A0A),
      card: Color(0xFF0A0A0A),
      primary: Color(0xFFF4F4F4),
      onPrimary: Color(0xFF0A0A0A),
      accent: Color(0xFFFF6A45),
      ink: Color(0xFFF4F4F4),
      outline: Color(0xFF4A4A4A),
    ),
  ),
  AppTheme(
    id: 'brutal',
    name: 'Neobrutalista',
    style: ControlStyle.brutal,
    light: ThemeTones(
      bg: Color(0xFFFFF1C9),
      card: Color(0xFFFFFFFF),
      primary: Color(0xFF2B50E8),
      onPrimary: Color(0xFFFFFFFF),
      accent: Color(0xFFC2255C),
      ink: Color(0xFF111111),
      outline: Color(0xFF111111),
    ),
    dark: ThemeTones(
      bg: Color(0xFF18181D),
      card: Color(0xFF26262E),
      primary: Color(0xFFFFD02F),
      onPrimary: Color(0xFF111111),
      accent: Color(0xFFFF7AAE),
      ink: Color(0xFFFAF6EA),
      outline: Color(0xFFFAF6EA),
    ),
  ),
  AppTheme(
    id: 'forest',
    name: 'Erdő',
    style: ControlStyle.soft,
    light: ThemeTones(
      bg: Color(0xFFEAEFE4),
      card: Color(0xFFFBFCF8),
      primary: Color(0xFF3F6E4E),
      onPrimary: Color(0xFFFFFFFF),
      accent: Color(0xFF8C5A2B),
      ink: Color(0xFF22301F),
      outline: Color(0xFF9DAE97),
    ),
    dark: ThemeTones(
      bg: Color(0xFF121914),
      card: Color(0xFF1D2720),
      primary: Color(0xFF9ED3A8),
      onPrimary: Color(0xFF0C2413),
      accent: Color(0xFFDDB481),
      ink: Color(0xFFE4ECE2),
      outline: Color(0xFF52634F),
    ),
  ),
  AppTheme(
    id: 'ocean',
    name: 'Óceán',
    style: ControlStyle.modern,
    light: ThemeTones(
      bg: Color(0xFFF1F5FB),
      card: Color(0xFFFFFFFF),
      primary: Color(0xFF0A5CC2),
      onPrimary: Color(0xFFFFFFFF),
      accent: Color(0xFF007C7C),
      ink: Color(0xFF0C1A2E),
      outline: Color(0xFF9FB3D1),
    ),
    dark: ThemeTones(
      bg: Color(0xFF07111F),
      card: Color(0xFF0F1F35),
      primary: Color(0xFF63AEFF),
      onPrimary: Color(0xFF02203F),
      accent: Color(0xFF4FE0D0),
      ink: Color(0xFFE5EFFF),
      outline: Color(0xFF385578),
    ),
  ),
  AppTheme(
    id: 'steampunk',
    name: 'Steampunk',
    style: ControlStyle.steampunk,
    font: 'serif',
    light: ThemeTones(
      bg: Color(0xFFF4E9CC),
      card: kParchment,
      primary: Color(0xFF8A5220),
      onPrimary: Color(0xFFFFFFFF),
      accent: Color(0xFF2E5E57),
      ink: kLeather,
      outline: kBrass,
    ),
    dark: ThemeTones(
      bg: Color(0xFF241A11),
      card: kLeather,
      primary: Color(0xFFD9A441),
      onPrimary: kLeather,
      accent: Color(0xFF8FC5BB),
      ink: kParchment,
      outline: kBrass,
    ),
  ),
];

AppTheme themeById(String id) =>
    kThemes.firstWhere((t) => t.id == id, orElse: () => kThemes.first);

/// A téma alapszíneiből felépített teljes Material 3 színséma.
ColorScheme schemeOf(ThemeTones t, Brightness b) {
  Color mix(Color a, Color c, double k) => Color.lerp(a, c, k)!;
  Color on(Color c) => ThemeData.estimateBrightnessForColor(c) == Brightness.dark ? Colors.white : Colors.black;
  final dark = b == Brightness.dark;
  final secondary = mix(t.primary, t.ink, 0.45);
  return ColorScheme.fromSeed(seedColor: t.primary, brightness: b).copyWith(
    primary: t.primary,
    onPrimary: t.onPrimary,
    primaryContainer: mix(t.bg, t.primary, dark ? 0.32 : 0.22),
    onPrimaryContainer: t.ink,
    secondary: secondary,
    onSecondary: on(secondary),
    secondaryContainer: mix(t.bg, t.primary, dark ? 0.22 : 0.14),
    onSecondaryContainer: t.ink,
    tertiary: t.accent,
    onTertiary: on(t.accent),
    tertiaryContainer: mix(t.bg, t.accent, dark ? 0.30 : 0.18),
    onTertiaryContainer: t.ink,
    surface: t.bg,
    onSurface: t.ink,
    onSurfaceVariant: mix(t.ink, t.bg, 0.22),
    surfaceContainerLowest: mix(t.card, dark ? Colors.black : Colors.white, 0.4),
    surfaceContainerLow: t.card,
    surfaceContainer: mix(t.card, t.ink, 0.04),
    surfaceContainerHigh: mix(t.card, t.ink, 0.07),
    surfaceContainerHighest: mix(t.card, t.ink, 0.11),
    outline: t.outline,
    outlineVariant: mix(t.outline, t.bg, 0.45),
    surfaceTint: Colors.transparent,
  );
}

/// Minden lap mögé saját hátteret fest (a színátmenetes témák átlátszó lapjai alá),
/// majd a kiválasztott lapváltási animációt futtatja.
class _BackdropTransitions extends PageTransitionsBuilder {
  final List<Color> colors;
  final PageTransitionsBuilder inner;
  const _BackdropTransitions(this.colors, this.inner);

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    return inner.buildTransitions<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        ),
        child: child,
      ),
    );
  }
}

ThemeData buildTheme(Settings s, Brightness brightness) {
  final theme = themeById(s.themeId);
  final dark = brightness == Brightness.dark;
  final amoled = dark && s.amoled;
  final tones = dark ? theme.dark : theme.light;
  var scheme = schemeOf(tones, brightness);
  if (amoled) {
    scheme = scheme.copyWith(
      surface: Colors.black,
      surfaceContainerLowest: Colors.black,
      surfaceContainerLow: const Color(0xFF0C0C0C),
      surfaceContainer: const Color(0xFF131313),
      surfaceContainerHigh: const Color(0xFF191919),
      surfaceContainerHighest: const Color(0xFF212121),
    );
  }
  final backdrop = amoled ? null : tones.backdrop;

  final cs = theme.style;
  final steam = cs == ControlStyle.steampunk;
  final brutal = cs == ControlStyle.brutal;
  final minimal = cs == ControlStyle.minimal;
  final neon = cs == ControlStyle.neon;
  final glass = cs == ControlStyle.glass;

  final fieldRadius = BorderRadius.circular(cs.fieldRadius);
  final btnShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(cs.buttonRadius));
  final outlinedFields = steam || brutal || minimal || neon;
  final fieldWidth = brutal ? 2.0 : 1.2;
  OutlineInputBorder fb(Color c, double w) =>
      OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide(color: c, width: w));
  final noBorder = OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide.none);

  // Gomb háttere a stílus szerint (színátmenet / fény / árnyék).
  Widget Function(BuildContext, Set<WidgetState>, Widget?)? filledBg;
  if (cs == ControlStyle.clay || steam || brutal || neon || glass) {
    filledBg = (context, states, child) {
      if (states.contains(WidgetState.disabled)) return child ?? const SizedBox.shrink();
      final p = scheme.primary;
      final pressed = states.contains(WidgetState.pressed);
      final radius = BorderRadius.circular(cs.buttonRadius);
      final BoxDecoration deco;
      switch (cs) {
        case ControlStyle.steampunk:
          deco = BoxDecoration(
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
        case ControlStyle.brutal:
          deco = BoxDecoration(
            borderRadius: radius,
            color: p,
            border: Border.all(color: scheme.outline, width: 2.5),
            boxShadow: pressed ? null : [BoxShadow(color: scheme.outline, offset: const Offset(4, 4))],
          );
        case ControlStyle.neon:
          deco = BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(colors: [p, Color.lerp(p, scheme.tertiary, pressed ? 0.9 : 0.6)!]),
            boxShadow: [BoxShadow(color: p.withValues(alpha: pressed ? 0.25 : 0.55), blurRadius: 16)],
          );
        case ControlStyle.glass:
          deco = BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(colors: [p, Color.lerp(p, scheme.tertiary, pressed ? 0.8 : 0.45)!]),
            border: Border.all(color: Colors.white.withValues(alpha: dark ? 0.35 : 0.7)),
          );
        default:
          deco = BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: pressed
                  ? [Color.lerp(p, Colors.black, 0.12)!, p]
                  : [Color.lerp(p, Colors.white, 0.22)!, p, Color.lerp(p, Colors.black, 0.10)!],
              stops: pressed ? null : const [0.0, 0.5, 1.0],
            ),
            boxShadow: pressed
                ? null
                : [BoxShadow(color: p.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 6))],
          );
      }
      return DecoratedBox(decoration: deco, child: child);
    };
  }

  final BorderSide cardSide = switch (cs) {
    ControlStyle.clay || ControlStyle.soft => BorderSide.none,
    ControlStyle.neon => BorderSide(color: scheme.primary.withValues(alpha: 0.55), width: 1.2),
    ControlStyle.glass => BorderSide(color: Colors.white.withValues(alpha: dark ? 0.18 : 0.8)),
    ControlStyle.brutal => BorderSide(color: scheme.outline, width: 2.5),
    ControlStyle.minimal => BorderSide(color: scheme.outlineVariant),
    ControlStyle.modern || ControlStyle.steampunk =>
      BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
  };

  return ThemeData(
    useMaterial3: true,
    extensions: [ControlStyleExt(cs)],
    colorScheme: scheme,
    fontFamily: theme.font,
    pageTransitionsTheme: PageTransitionsTheme(builders: {
      TargetPlatform.android: _BackdropTransitions(
        backdrop ?? [scheme.surface, scheme.surface],
        s.effects ? const FxPageTransitionsBuilder() : const ZoomPageTransitionsBuilder(),
      ),
    }),
    scaffoldBackgroundColor: backdrop == null ? scheme.surface : Colors.transparent,
    appBarTheme: AppBarTheme(
      centerTitle: minimal,
      backgroundColor: backdrop == null ? scheme.surface : Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: theme.font,
        fontSize: minimal ? 18 : 22,
        fontWeight: brutal ? FontWeight.w900 : FontWeight.w700,
        letterSpacing: minimal ? 2.0 : (neon ? 0.8 : -0.2),
        color: neon ? scheme.primary : scheme.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 5),
      color: glass ? scheme.surfaceContainerLow.withValues(alpha: 0.6) : scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(cs.cardRadius), side: cardSide),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: minimal ? 0.25 : 0.55),
      border: outlinedFields ? fb(scheme.outline, fieldWidth) : noBorder,
      enabledBorder: outlinedFields ? fb(scheme.outline, fieldWidth) : noBorder,
      focusedBorder: fb(scheme.primary, brutal ? 3 : 2),
      errorBorder: fb(scheme.error, 1.5),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: btnShape,
        elevation: filledBg == null ? null : 0,
        foregroundColor: steam ? kLeather : null,
        backgroundBuilder: filledBg,
        textStyle: TextStyle(
          fontFamily: theme.font,
          fontSize: 16,
          fontWeight: brutal ? FontWeight.w800 : FontWeight.w600,
          letterSpacing: minimal || neon ? 1.0 : 0,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: btnShape,
        side: brutal
            ? BorderSide(color: scheme.outline, width: 2.5)
            : steam
                ? const BorderSide(color: kBrass, width: 2.5)
                : neon
                    ? BorderSide(color: scheme.tertiary, width: 1.5)
                    : null,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(cs.cardRadius),
        side: brutal ? BorderSide(color: scheme.outline, width: 2.5) : BorderSide.none,
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(cs.buttonRadius.clamp(2, 12).toDouble())),
      side: BorderSide(color: scheme.outlineVariant),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(minimal || brutal ? 4 : 14)),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(cs.cardRadius + 6),
        side: brutal || neon ? cardSide : BorderSide.none,
      ),
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(cs.fieldRadius)),
    ),
  );
}
