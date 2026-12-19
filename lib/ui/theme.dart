import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

const kCodeFontFamily = 'Roboto Mono';

const int kAgyDefaultSeedArgb = 0xFF1A73E8;

const kAgySeedPalette = [
  (0xFF1A73E8, 'Cobalt'),
  (0xFF006D77, 'Slate teal'),
  (0xFF3F6212, 'Moss'),
  (0xFF8C5200, 'Ochre'),
  (0xFF5E4DB2, 'Indigo'),
  (0xFF475569, 'Graphite'),
];

/// Builds a clean, harmonious Material 3 Expressive (`kequi`) theme using
/// `DynamicSchemeVariant.tonalSpot` so `primary`, `secondary`, and all
/// `surfaceContainer*` layers belong to one cohesive palette (matching `kequi`'s
/// `AppTheme` and avoiding clashing hue rotations).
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
    dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
  );
  final scheme = _refineSurfaceHierarchy(raw, brightness);

  final textTheme = buildExpressiveTextTheme(brightness).apply(
    fontFamily: 'Google Sans',
  );
  final components = buildExpressiveComponentThemes(scheme);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: 'Google Sans',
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
      // Desktop density otherwise subtracts 8 px from single-line fields,
      // shifting the baseline even in a collapsed search decoration.
      visualDensity: VisualDensity.standard,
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
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 400),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      textStyle: textTheme.labelSmall?.copyWith(
        color: scheme.onSurface,
        height: 1.4,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.4),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: brightness == Brightness.dark ? 0.35 : 0.12),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
    ),
    segmentedButtonTheme: components.segmentedButton,
    progressIndicatorTheme: components.progressIndicator,
    sliderTheme: components.slider,
    extensions: [
      ExpressiveIconShapeTheme(shape: iconShape),
    ],
  );
}

/// Subtle tonal refinement so the outer canvas (`surfaceContainerLowest`),
/// floating sheets (`surface`), cards (`surfaceContainerLow`), and popovers
/// (`surfaceContainerHigh`) stay cleanly separated without muddy tinting.
ColorScheme _refineSurfaceHierarchy(ColorScheme s, Brightness brightness) {
  if (brightness == Brightness.dark) {
    return s.copyWith(
      surfaceContainerLowest: Color.lerp(s.surfaceContainerLowest, Colors.black, 0.25)!,
    );
  }
  return s.copyWith(
    surface: const Color(0xFFFFFFFF),
  );
}
