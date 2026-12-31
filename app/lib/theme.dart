import 'package:material_ui/material_ui.dart';

/// Colours come from the road: the yellow and black of an Indian taxi plate, on plain white.
abstract final class C {
  static const ink = Color(0xFF000000);
  static const yellow = Color(0xFFFFB800);
  static const white = Color(0xFFFFFFFF);
  static const fill = Color(0xFFF3F3F3);
  static const press = Color(0xFFE6E6E6);
  static const line = Color(0xFFE7E7E7);
  static const muted = Color(0xFF5C5C5C);
  /// The green of a highway sign.
  static const sign = Color(0xFF0B6B3F);
  static const good = Color(0xFF0A6B3D);
  static const goodSoft = Color(0xFFE2F3E9);
  static const warm = Color(0xFFFFF1CC);
  static const bad = Color(0xFFB3140B);
  static const badSoft = Color(0xFFFDEAE8);
}

/// Overpass is drawn from highway signs: it stays easy to read at a glance.
abstract final class T {
  static const hero = TextStyle(fontSize: 32, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -.9);
  static const head = TextStyle(fontSize: 25, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -.5);
  static const title = TextStyle(fontSize: 19, height: 1.25, fontWeight: FontWeight.w700, letterSpacing: -.2);
  static const strong = TextStyle(fontWeight: FontWeight.w700);
  static const price = TextStyle(fontSize: 23, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -.4, fontFeatures: [FontFeature.tabularFigures()]);
  static const small = TextStyle(fontSize: 15, height: 1.4);
  static const muted = TextStyle(fontSize: 15, height: 1.4, color: C.muted);
}

final appTheme = () {
  const scheme = ColorScheme(
    brightness: Brightness.light, primary: C.ink, onPrimary: C.white, secondary: C.yellow, onSecondary: C.ink, error: C.bad, onError: C.white, surface: C.white, onSurface: C.ink, onSurfaceVariant: C.muted, //
    primaryContainer: C.ink, onPrimaryContainer: C.white, secondaryContainer: C.fill, onSecondaryContainer: C.ink, tertiaryContainer: C.yellow, onTertiaryContainer: C.ink,
    surfaceContainerLowest: C.white, surfaceContainerLow: C.white, surfaceContainer: C.white, surfaceContainerHigh: C.white, surfaceContainerHighest: C.fill, surfaceTint: Colors.transparent, outline: Color(0xFF8A8A8A), outlineVariant: C.line,
  );
  const radius = BorderRadius.all(Radius.circular(12));
  OutlineInputBorder edge([Color? c]) => OutlineInputBorder(borderRadius: radius, borderSide: c == null ? BorderSide.none : BorderSide(color: c, width: 2));
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Overpass',
    colorScheme: scheme,
    scaffoldBackgroundColor: C.white,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder(backgroundColor: C.white), TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(backgroundColor: C.white), TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(backgroundColor: C.white)}),
    splashFactory: InkRipple.splashFactory,
    splashColor: const Color(0x14000000),
    highlightColor: const Color(0x0A000000),
    textTheme: const TextTheme(bodyMedium: TextStyle(fontSize: 17, height: 1.4, letterSpacing: 0, color: C.ink), bodyLarge: TextStyle(fontSize: 17, letterSpacing: 0, color: C.ink)),
    appBarTheme: const AppBarTheme(backgroundColor: C.white, foregroundColor: C.ink, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0, centerTitle: false, titleTextStyle: TextStyle(fontFamily: 'Overpass', fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -.2, color: C.ink)),
    dividerTheme: const DividerThemeData(color: C.line, space: 1, thickness: 1),
    inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: C.fill, hoverColor: C.press, contentPadding: const EdgeInsets.fromLTRB(16, 17, 16, 13), border: edge(), enabledBorder: edge(), focusedBorder: edge(C.ink), errorBorder: edge(C.bad), focusedErrorBorder: edge(C.bad), errorMaxLines: 2, hintStyle: const TextStyle(color: Color(0xFF767676))),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: C.white, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20)))),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: C.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(fontFamily: 'Overpass', fontSize: 13, height: 1, letterSpacing: 0, color: s.contains(WidgetState.selected) ? C.ink : C.muted, fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w600)),
    ),
    switchTheme: SwitchThemeData(trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.ink : C.press), thumbColor: const WidgetStatePropertyAll(C.white), trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent)),
  );
}();
