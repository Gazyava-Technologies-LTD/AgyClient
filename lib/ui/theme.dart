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

ThemeData buildAgyTheme({
  required Brightness brightness,
  ColorScheme? dynamicScheme,
  required Color seedColor,
  IconShape iconShape = IconShape.square,
}) {
  final ColorScheme scheme;
  if (dynamicScheme != null) {
    scheme = dynamicScheme;
  } else if (seedColor.toARGB32() == kAgyDefaultSeedArgb) {
    scheme = _defaultAgyScheme(brightness);
  } else {
    scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );
  }

  final textTheme = buildExpressiveTextTheme(brightness);
  final components = buildExpressiveComponentThemes(scheme);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    textTheme: textTheme,
    scaffoldBackgroundColor: scheme.surface,
    dividerColor: scheme.outlineVariant.withValues(alpha: 0.55),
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

ColorScheme _defaultAgyScheme(Brightness brightness) {
  final base = ColorScheme.fromSeed(
    seedColor: const Color(kAgyDefaultSeedArgb),
    brightness: brightness,
  );

  if (brightness == Brightness.dark) {
    return base.copyWith(
      primary: const Color(0xFFA8C7FA),
      onPrimary: const Color(0xFF062E6F),
      primaryContainer: const Color(0xFF143A78),
      onPrimaryContainer: const Color(0xFFD3E3FD),
      secondary: const Color(0xFFC2E7FF),
      onSecondary: const Color(0xFF003355),
      secondaryContainer: const Color(0xFF2D3138),
      onSecondaryContainer: const Color(0xFFE3E5EA),
      tertiary: const Color(0xFF81C995),
      onTertiary: const Color(0xFF0D3818),
      tertiaryContainer: const Color(0xFF1C3D26),
      onTertiaryContainer: const Color(0xFFC4EED0),
      surface: const Color(0xFF16171A),
      surfaceContainerLowest: const Color(0xFF111214),
      surfaceContainerLow: const Color(0xFF1D1F23),
      surfaceContainer: const Color(0xFF23262B),
      surfaceContainerHigh: const Color(0xFF2C3036),
      surfaceContainerHighest: const Color(0xFF353A42),
      onSurface: const Color(0xFFE8EAED),
      onSurfaceVariant: const Color(0xFFB5BAC4),
      outline: const Color(0xFF7B818C),
      outlineVariant: const Color(0xFF3A3F47),
    );
  }

  return base.copyWith(
    primary: const Color(0xFF1A73E8),
    onPrimary: const Color(0xFFFFFFFF),
    primaryContainer: const Color(0xFFD3E3FD),
    onPrimaryContainer: const Color(0xFF041E49),
    secondary: const Color(0xFF185ABC),
    onSecondary: const Color(0xFFFFFFFF),
    secondaryContainer: const Color(0xFFE8F0FE),
    onSecondaryContainer: const Color(0xFF174EA6),
    surface: const Color(0xFFFAFBFD),
    surfaceContainerLowest: const Color(0xFFFFFFFF),
    surfaceContainerLow: const Color(0xFFF3F5F8),
    surfaceContainer: const Color(0xFFECEFF4),
    surfaceContainerHigh: const Color(0xFFE4E8EF),
    surfaceContainerHighest: const Color(0xFFD9DFE8),
    onSurface: const Color(0xFF191C20),
    onSurfaceVariant: const Color(0xFF565E69),
    outline: const Color(0xFF747B86),
    outlineVariant: const Color(0xFFD2D8E0),
  );
}
