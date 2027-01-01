import 'package:material_ui/material_ui.dart';

/// Curated, safety-safe accent palettes.
///
/// None of these use danger-red as primary so the Stop button remains
/// unmistakably red across every theme and brightness mode.
enum AppThemePreset {
  emerald,
  ocean,
  amber,
  violet,
  volt,
  oled;

  String get storageKey => name;

  String get iconAssetPath => 'assets/icon/icon_$storageKey.png';

  String get label => switch (this) {
        AppThemePreset.emerald => 'Emerald',
        AppThemePreset.ocean => 'Ocean',
        AppThemePreset.amber => 'Sunset Amber',
        AppThemePreset.violet => 'Violet',
        AppThemePreset.volt => 'Volt Lime',
        AppThemePreset.oled => 'OLED Black',
      };

  Color get previewPrimary => switch (this) {
        AppThemePreset.emerald => const Color(0xFF2CC58B),
        AppThemePreset.ocean => const Color(0xFF38BDF8),
        AppThemePreset.amber => const Color(0xFFF59E0B),
        AppThemePreset.violet => const Color(0xFFA78BFA),
        AppThemePreset.volt => const Color(0xFFA3E635),
        AppThemePreset.oled => const Color(0xFFE2E8F0),
      };

  Color get previewSurface => switch (this) {
        AppThemePreset.emerald => const Color(0xFF131E1A),
        AppThemePreset.ocean => const Color(0xFF111C2A),
        AppThemePreset.amber => const Color(0xFF1F1811),
        AppThemePreset.violet => const Color(0xFF181426),
        AppThemePreset.volt => const Color(0xFF171E12),
        AppThemePreset.oled => const Color(0xFF000000),
      };

  static AppThemePreset fromStorage(String? value) {
    return AppThemePreset.values.firstWhere(
      (p) => p.storageKey == value,
      orElse: () => AppThemePreset.emerald,
    );
  }

  _PaletteTokens get _tokens => switch (this) {
        AppThemePreset.emerald => const _PaletteTokens(
            lightSeed: Color(0xFF1B8F63),
            darkAccent: Color(0xFF2CC58B),
            lightBg: Color(0xFFF3F7F5),
            darkBg: Color(0xFF0B1210),
            darkCard: Color(0xFF131E1A),
          ),
        AppThemePreset.ocean => const _PaletteTokens(
            lightSeed: Color(0xFF0284C7),
            darkAccent: Color(0xFF38BDF8),
            lightBg: Color(0xFFF2F7FB),
            darkBg: Color(0xFF0A111A),
            darkCard: Color(0xFF111C2A),
          ),
        AppThemePreset.amber => const _PaletteTokens(
            lightSeed: Color(0xFFC26B00),
            darkAccent: Color(0xFFF59E0B),
            lightBg: Color(0xFFFBF7F2),
            darkBg: Color(0xFF14100B),
            darkCard: Color(0xFF1F1811),
          ),
        AppThemePreset.violet => const _PaletteTokens(
            lightSeed: Color(0xFF7C3AED),
            darkAccent: Color(0xFFA78BFA),
            lightBg: Color(0xFFF6F4FB),
            darkBg: Color(0xFF0E0C17),
            darkCard: Color(0xFF181426),
          ),
        AppThemePreset.volt => const _PaletteTokens(
            lightSeed: Color(0xFF4D7C0F),
            darkAccent: Color(0xFFA3E635),
            lightBg: Color(0xFFF6F8F2),
            darkBg: Color(0xFF0E120B),
            darkCard: Color(0xFF171E12),
          ),
        AppThemePreset.oled => const _PaletteTokens(
            lightSeed: Color(0xFF334155),
            darkAccent: Color(0xFFE2E8F0),
            lightBg: Color(0xFFF4F5F7),
            darkBg: Color(0xFF000000),
            darkCard: Color(0xFF101214),
          ),
      };

  static final Map<(AppThemePreset, Brightness), ThemeData> _cache = {};

  ThemeData buildTheme(Brightness brightness) {
    return _cache.putIfAbsent(
      (this, brightness),
      () => _buildThemeUncached(brightness),
    );
  }

  ThemeData _buildThemeUncached(Brightness brightness) {
    final t = _tokens;
    final isDark = brightness == Brightness.dark;
    final isOledDark = isDark && this == AppThemePreset.oled;

    final baseScheme = ColorScheme.fromSeed(
      seedColor: isDark ? t.darkAccent : t.lightSeed,
      brightness: brightness,
      surface: isDark ? t.darkCard : Colors.white,
    );

    final colorScheme = isDark
        ? baseScheme.copyWith(
            primary: t.darkAccent,
            onPrimary: _onColorFor(t.darkAccent),
            primaryContainer: isOledDark
                ? const Color(0xFF232830)
                : Color.alphaBlend(
                    t.darkAccent.withValues(alpha: 0.22),
                    t.darkCard,
                  ),
            onPrimaryContainer: isOledDark ? const Color(0xFFF1F5F9) : Colors.white,
            surface: t.darkCard,
            surfaceContainerLowest:
                isOledDark ? const Color(0xFF050608) : t.darkBg,
            surfaceContainerHighest: isOledDark
                ? const Color(0xFF1B1F24)
                : Color.alphaBlend(
                    Colors.white.withValues(alpha: 0.06),
                    t.darkCard,
                  ),
          )
        : baseScheme.copyWith(
            primary: this == AppThemePreset.oled
                ? const Color(0xFF1E293B)
                : t.lightSeed,
            onPrimary: Colors.white,
            surface: Colors.white,
            surfaceContainerLowest: t.lightBg,
          );

    final scaffoldBg = isDark ? t.darkBg : t.lightBg;
    final cardBg = isDark ? t.darkCard : Colors.white;
    final cardBorder = isDark
        ? (isOledDark
            ? Colors.white.withValues(alpha: 0.10)
            : t.darkAccent.withValues(alpha: 0.14))
        : Colors.black.withValues(alpha: 0.07);

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBg,
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: cardBorder),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isDark ? t.darkCard : Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colorScheme.primary.withValues(alpha: isDark ? 0.22 : 0.16),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: colorScheme.primary);
          }
          return IconThemeData(color: colorScheme.onSurfaceVariant);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: colorScheme.primary,
            );
          }
          return TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: colorScheme.onSurfaceVariant,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scaffoldBg,
        indicatorColor: colorScheme.primary.withValues(alpha: isDark ? 0.22 : 0.16),
        selectedIconTheme: IconThemeData(color: colorScheme.primary),
        unselectedIconTheme: IconThemeData(color: colorScheme.onSurfaceVariant),
        selectedLabelTextStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: colorScheme.primary,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        selectedColor: colorScheme.primary.withValues(alpha: isDark ? 0.26 : 0.18),
        side: BorderSide(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.12),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 6,
        activeTrackColor: colorScheme.primary,
        inactiveTrackColor: colorScheme.onSurface.withValues(alpha: 0.12),
        thumbColor: colorScheme.primary,
        overlayColor: colorScheme.primary.withValues(alpha: 0.18),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      dividerTheme: DividerThemeData(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.07),
      ),
    );
  }

  static Color _onColorFor(Color color) {
    return color.computeLuminance() > 0.45
        ? const Color(0xFF0A0D10)
        : Colors.white;
  }
}

class AppSemanticColors {
  const AppSemanticColors._();

  static Color stopRed(Brightness b) =>
      b == Brightness.dark ? const Color(0xFFDC2626) : const Color(0xFFC81E1E);

  static Color pauseAmber(Brightness b) =>
      b == Brightness.dark ? const Color(0xFFD97706) : const Color(0xFFB45309);

  static Color warningBanner(Brightness b) =>
      b == Brightness.dark ? Colors.amber.shade300 : Colors.amber.shade900;

  static Color warningIcon(Brightness b) =>
      b == Brightness.dark ? Colors.amber.shade400 : Colors.amber.shade800;
}

class _PaletteTokens {
  const _PaletteTokens({
    required this.lightSeed,
    required this.darkAccent,
    required this.lightBg,
    required this.darkBg,
    required this.darkCard,
  });

  final Color lightSeed;
  final Color darkAccent;
  final Color lightBg;
  final Color darkBg;
  final Color darkCard;
}
