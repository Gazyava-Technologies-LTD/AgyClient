import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

const int kAgyDefaultSeedArgb = 0xFF1A73E8;

const List<int> kAgySeedPalette = [
  0xFF1A73E8, // Cobalt
  0xFF006D77, // Slate Teal
  0xFF3F6212, // Moss
  0xFF8C5200, // Ochre
  0xFF5E4DB2, // Indigo
  0xFF475569, // Graphite
];

/// Builds a true Material 3 Expressive (`kequi`) theme using
/// `DynamicSchemeVariant.expressive` so `primary`, `secondary`, and `tertiary`
/// have genuine chromatic spread and clear tonal stepping between canvas
/// (`surfaceContainerLowest`), floating sheets (`surface`), and elevated controls
/// (`surfaceContainerLow` / `surfaceContainerHigh`).
ThemeData buildAgyTheme({
  required Brightness brightness,
  ColorScheme? dynamicScheme,
  required Color seedColor,
  IconShape iconShape = IconShape.square,
}) {
  final effectiveSeed = dynamicScheme?.primary ?? seedColor;
  final raw = ColorScheme.fromSeed(
    seedColor: effectiveSeed,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.expressive,
  );
  final scheme = _enhanceSurfaceHierarchy(raw, brightness);

  final textTheme = buildExpressiveTextTheme(brightness);
  final components = buildExpressiveComponentThemes(scheme);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    textTheme: textTheme,
    scaffoldBackgroundColor: scheme.surfaceContainerLowest,
    dividerColor: scheme.outlineVariant.withValues(alpha: 0.45),
    appBarTheme: components.appBar.copyWith(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    cardTheme: components.card.copyWith(
      elevation: 0,
      margin: EdgeInsets.zero,
    ),
    dialogTheme: components.dialog,
    bottomSheetTheme: components.sheet,
    snackBarTheme: components.snackBar,
    chipTheme: components.chip,
    filledButtonTheme: components.filledButton,
    outlinedButtonTheme: components.outlinedButton,
    textButtonTheme: components.textButton,
    floatingActionButtonTheme: components.fab,
    navigationBarTheme: components.navigationBar,
    listTileTheme: components.listTile,
    inputDecorationTheme: components.inputDecoration.copyWith(
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
    ),
    popupMenuTheme: components.popupMenu.copyWith(
      color: scheme.surfaceContainerHigh,
    ),
    segmentedButtonTheme: components.segmentedButton,
    progressIndicatorTheme: components.progressIndicator,
    sliderTheme: components.slider,
    extensions: [
      ExpressiveIconShapeTheme(shape: iconShape),
    ],
  );
}

/// Ensures crisp, unmistakable tonal separation between the window canvas
/// (`surfaceContainerLowest`), floating sheets (`surface`), cards
/// (`surfaceContainerLow`), and elevated pills (`surfaceContainerHigh`)
/// without needing 1px borders.
ColorScheme _enhanceSurfaceHierarchy(ColorScheme s, Brightness brightness) {
  if (brightness == Brightness.dark) {
    return s.copyWith(
      surfaceContainerLowest: Color.lerp(s.surface, Colors.black, 0.42)!,
      surface: Color.lerp(s.surface, Colors.white, 0.025)!,
      surfaceContainerLow: Color.lerp(s.surface, Colors.white, 0.065)!,
      surfaceContainer: Color.lerp(s.surface, Colors.white, 0.095)!,
      surfaceContainerHigh: Color.lerp(s.surface, Colors.white, 0.135)!,
      surfaceContainerHighest: Color.lerp(s.surface, Colors.white, 0.185)!,
    );
  }
  return s.copyWith(
    surfaceContainerLowest: Color.lerp(s.surface, s.primary, 0.055)!,
    surface: const Color(0xFFFFFFFF),
    surfaceContainerLow: Color.lerp(s.surface, s.primary, 0.035)!,
    surfaceContainer: Color.lerp(s.surface, s.primary, 0.065)!,
    surfaceContainerHigh: Color.lerp(s.surface, s.primary, 0.095)!,
    surfaceContainerHighest: Color.lerp(s.surface, s.primary, 0.13)!,
  );
}
