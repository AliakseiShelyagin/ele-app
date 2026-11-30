import 'package:material_ui/material_ui.dart';

import 'config.dart';

Color hexColor(String hex) => Color(int.parse('FF${hex.replaceFirst('#', '')}', radix: 16));

/// Colours of the "concavity" style (widgets/concave.dart): a darker, uncoloured fill and an outline.
({Color fill, Color outline}) concavePalette(Brightness brightness) {
  final cfg = AppConfig.instance;
  final dark = brightness == Brightness.dark;
  final mode = dark ? 'dark' : 'light';
  return (
    fill: hexColor(cfg.get('theme.${mode}_concave', dark ? '#1B1B1B' : '#ECEEE9')),
    outline: hexColor(cfg.get('theme.${mode}_concave_outline', dark ? '#454545' : '#D3D7CE')),
  );
}

/// Material 3 theme: saturated yellow-green palette, rounded corners, thin lines and
/// clearly visible shadows that separate cards from the page (2019 Google style). Dark mode is neutral grey (no tint).
/// All values come from assets/config.json -> theme.
class AppTheme {
  static ThemeData build(Brightness brightness) {
    final cfg = AppConfig.instance;
    final dark = brightness == Brightness.dark;
    String c(String key, String fallback) => cfg.get('theme.${dark ? 'dark' : 'light'}_$key', fallback);
    final radius = cfg.get<double>('theme.radius', 12);
    final chipRadius = cfg.get<double>('theme.chip_radius', 20);
    final line = cfg.get<double>('theme.line_width', 1);
    final background = hexColor(c('background', dark ? '#121212' : '#F1F3EF'));
    final surface = hexColor(c('surface', dark ? '#242424' : '#FFFFFF'));
    final surfaceHigh = hexColor(c('surface_high', dark ? '#2E2E2E' : '#EEF0EB'));
    final outline = hexColor(c('outline', dark ? '#3A3A3A' : '#E3E5E0'));
    final primary = hexColor(
      cfg.get(dark ? 'theme.primary_dark' : 'theme.primary_light', dark ? '#9BD45A' : '#56A81F'),
    );
    const shadow = Colors.black; // full strength: Material elevation shadows are faint already
    final concave = concavePalette(brightness);

    var scheme = ColorScheme.fromSeed(
      seedColor: hexColor(cfg.get('theme.seed_color', '#6DB52A')),
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
    );
    scheme = scheme.copyWith(
      primary: primary,
      onPrimary: dark ? const Color(0xFF13290A) : Colors.white,
      // the vibrant palette's containers are neon; keep selections soft
      primaryContainer: Color.alphaBlend(primary.withValues(alpha: dark ? 0.28 : 0.18), surface),
      onPrimaryContainer: dark ? const Color(0xFFE8E8E8) : const Color(0xFF1C1C1C),
      surface: background,
      surfaceContainerLowest: background,
      surfaceContainerLow: surface,
      surfaceContainer: surface,
      surfaceContainerHigh: surfaceHigh,
      surfaceContainerHighest: surfaceHigh,
      surfaceTint: Colors.transparent,
      outline: outline,
      outlineVariant: outline,
      shadow: shadow,
      onSurface: dark ? const Color(0xFFE8E8E8) : const Color(0xFF1C1C1C),
      onSurfaceVariant: dark ? const Color(0xFFB0B0B0) : const Color(0xFF5F5F5F),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      scaffoldBackgroundColor: background,
      shadowColor: shadow,
      dividerTheme: DividerThemeData(color: outline, thickness: line, space: line),
      // cards: 2019 Google style - no outline, separated by a real shadow (ShadowCard draws it)
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        margin: EdgeInsets.zero,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        scrolledUnderElevation: 4,
        shadowColor: shadow,
        foregroundColor: scheme.onSurface,
      ),
      listTileTheme: ListTileThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius))),
      // text fields in the concavity style: darker than the card they are on, outlined
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: concave.fill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(width: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: concave.outline, width: line),
        ),
      ),
      // segmented choices (e.g. System / Light / Dark): unselected segments are concave
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? scheme.primaryContainer : concave.fill,
          ),
          side: WidgetStatePropertyAll(BorderSide(color: concave.outline, width: line)),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(chipRadius),
          side: BorderSide(color: outline, width: line),
        ),
        side: BorderSide(color: outline, width: line),
        backgroundColor: surface,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(4),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius))),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(radius * 1.5))),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius))),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
          side: BorderSide(color: outline, width: line),
          backgroundColor: surface,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
    );
  }
}
