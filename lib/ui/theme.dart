import 'package:material_ui/material_ui.dart';

/// 可选主题配色。
enum AppThemeOption {
  dark(
    id: 'dark',
    label: '深蓝',
    isDark: true,
    swatch: Color(0xFF8AB4FF),
    background: Color(0xFF0B0D10),
  ),
  pureBlack(
    id: 'pureBlack',
    label: '纯黑',
    isDark: true,
    swatch: Color(0xFFD6D6D6),
    background: Color(0xFF000000),
  ),
  warmDark(
    id: 'warmDark',
    label: '深棕',
    isDark: true,
    swatch: Color(0xFFEFC09A),
    background: Color(0xFF1B130D),
  ),
  light(
    id: 'light',
    label: '浅蓝',
    isDark: false,
    swatch: Color(0xFF2C5FB8),
    background: Color(0xFFF7F8FA),
  ),
  pureWhite(
    id: 'pureWhite',
    label: '纯白',
    isDark: false,
    swatch: Color(0xFF1A1A1A),
    background: Color(0xFFFFFFFF),
  ),
  warmLight(
    id: 'warmLight',
    label: '浅棕',
    isDark: false,
    swatch: Color(0xFF7A4A2F),
    background: Color(0xFFFAF6EE),
  ),
  lightOrange(
    id: 'lightOrange',
    label: '浅橙',
    isDark: false,
    swatch: Color(0xFFE07B3F),
    background: Color(0xFFFFF3E6),
  ),
  softGreen(
    id: 'softGreen',
    label: '豆沙绿',
    isDark: false,
    swatch: Color(0xFF4A7B5A),
    background: Color(0xFFC7EDCC),
  ),
  bluePink(
    id: 'bluePink',
    label: '蓝粉渐变',
    isDark: false,
    swatch: Color(0xFF6B7FE8),
    background: Color(0xFFFAF0F6),
  ),
  lightBlueGreen(
    id: 'lightBlueGreen',
    label: '浅蓝浅绿',
    isDark: false,
    swatch: Color(0xFF5B9CC4),
    background: Color(0xFFF1F8F5),
  );

  final String id;
  final String label;
  final bool isDark;
  final Color swatch;
  final Color background;

  const AppThemeOption({
    required this.id,
    required this.label,
    required this.isDark,
    required this.swatch,
    required this.background,
  });

  static AppThemeOption of(String? id) {
    for (final t in values) {
      if (t.id == id) return t;
    }
    return AppThemeOption.dark;
  }
}

/// 兼容旧调用：dark 为 true 用默认深蓝，false 用默认浅蓝。
ThemeData buildMangaKuTheme({required bool dark}) =>
    buildMangaKuThemeFor(dark ? AppThemeOption.dark.id : AppThemeOption.light.id);

ThemeData buildMangaKuThemeFor(String themeId) {
  final option = AppThemeOption.of(themeId);
  return _themeFor(option);
}

ThemeData _themeFor(AppThemeOption option) {
  final ColorScheme scheme;
  final Color scaffold;
  switch (option) {
    case AppThemeOption.dark:
      scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF2C5FB8),
        brightness: Brightness.dark,
      ).copyWith(
        primary: const Color(0xFF8AB4FF),
        onPrimary: const Color(0xFF06142E),
        primaryContainer: const Color(0xFF223252),
        onPrimaryContainer: const Color(0xFFD7E3FF),
        secondary: const Color(0xFFBFC6D6),
        onSecondary: const Color(0xFF1A1E26),
        error: const Color(0xFFFFB4AB),
        surface: const Color(0xFF11141A),
        onSurface: const Color(0xFFE7EAF0),
        surfaceContainerHighest: const Color(0xFF1B1F27),
        surfaceContainerHigh: const Color(0xFF171B22),
        onSurfaceVariant: const Color(0xFFA9B2C1),
        outline: const Color(0xFF39424F),
      );
      scaffold = const Color(0xFF0B0D10);
    case AppThemeOption.light:
      scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF2C5FB8),
        brightness: Brightness.light,
      ).copyWith(
        primary: const Color(0xFF2C5FB8),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFD7E3FF),
        onPrimaryContainer: const Color(0xFF001B3E),
        secondary: const Color(0xFF545F70),
        onSecondary: Colors.white,
        error: const Color(0xFFB3261E),
        surface: Colors.white,
        onSurface: const Color(0xFF14171C),
        surfaceContainerHighest: const Color(0xFFEDEFF4),
        surfaceContainerHigh: const Color(0xFFF1F3F7),
        onSurfaceVariant: const Color(0xFF4A5260),
        outline: const Color(0xFFC3C9D4),
      );
      scaffold = const Color(0xFFF7F8FA);
    case AppThemeOption.pureBlack:
      scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFFFFFFFF),
        brightness: Brightness.dark,
      ).copyWith(
        primary: const Color(0xFFD6D6D6),
        onPrimary: const Color(0xFF141414),
        primaryContainer: const Color(0xFF2E2E2E),
        onPrimaryContainer: const Color(0xFFECECEC),
        secondary: const Color(0xFFADADAD),
        onSecondary: const Color(0xFF141414),
        secondaryContainer: const Color(0xFF333333),
        onSecondaryContainer: const Color(0xFFECECEC),
        tertiary: const Color(0xFF8C8C8C),
        tertiaryContainer: const Color(0xFF292929),
        onTertiaryContainer: const Color(0xFFECECEC),
        error: const Color(0xFFFFB4AB),
        surface: const Color(0xFF000000),
        surfaceContainerLowest: const Color(0xFF000000),
        surfaceContainerLow: const Color(0xFF080808),
        surfaceContainer: const Color(0xFF101010),
        surfaceContainerHigh: const Color(0xFF181818),
        surfaceContainerHighest: const Color(0xFF242424),
        outline: const Color(0xFF5A5A5A),
        outlineVariant: const Color(0xFF363636),
        onSurface: const Color(0xFFFFFFFF),
        onSurfaceVariant: const Color(0xFFB8B8B8),
      );
      scaffold = const Color(0xFF000000);
    case AppThemeOption.warmDark:
      scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF7A4A2F),
        brightness: Brightness.dark,
      ).copyWith(
        primary: const Color(0xFFEFC09A),
        onPrimary: const Color(0xFF44260D),
        primaryContainer: const Color(0xFF6A4426),
        onPrimaryContainer: const Color(0xFFFBDFC5),
        secondary: const Color(0xFFFF7A3D),
        onSecondary: const Color(0xFF401600),
        secondaryContainer: const Color(0xFF7A3411),
        onSecondaryContainer: const Color(0xFFFFE0CC),
        tertiary: const Color(0xFFDCB98B),
        error: const Color(0xFFFFB4AB),
        surface: const Color(0xFF1B130D),
        surfaceContainerLowest: const Color(0xFF140D08),
        surfaceContainerLow: const Color(0xFF20160F),
        surfaceContainer: const Color(0xFF281C14),
        surfaceContainerHigh: const Color(0xFF33251B),
        surfaceContainerHighest: const Color(0xFF3F2F23),
        outline: const Color(0xFF6E5C4B),
        outlineVariant: const Color(0xFF463A2D),
        onSurface: const Color(0xFFF3E9DD),
        onSurfaceVariant: const Color(0xFFC5B4A1),
      );
      scaffold = const Color(0xFF1B130D);
    case AppThemeOption.pureWhite:
      scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF1A1A1A),
        brightness: Brightness.light,
      ).copyWith(
        primary: const Color(0xFF1A1A1A),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFE8E8E8),
        onPrimaryContainer: const Color(0xFF1A1A1A),
        secondary: const Color(0xFF404040),
        onSecondary: Colors.white,
        secondaryContainer: const Color(0xFFEEEEEE),
        onSecondaryContainer: const Color(0xFF1A1A1A),
        tertiary: const Color(0xFF555555),
        error: const Color(0xFFB3261E),
        surface: const Color(0xFFFFFFFF),
        surfaceContainerLowest: const Color(0xFFFFFFFF),
        surfaceContainerLow: const Color(0xFFFAFAFA),
        surfaceContainer: const Color(0xFFF4F4F4),
        surfaceContainerHigh: const Color(0xFFEDEDED),
        surfaceContainerHighest: const Color(0xFFE5E5E5),
        outline: const Color(0xFFBDBDBD),
        outlineVariant: const Color(0xFFE0E0E0),
        onSurface: const Color(0xFF1A1A1A),
        onSurfaceVariant: const Color(0xFF666666),
      );
      scaffold = const Color(0xFFFFFFFF);
    case AppThemeOption.warmLight:
      scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF7A4A2F),
        brightness: Brightness.light,
      ).copyWith(
        primary: const Color(0xFF7A4A2F),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFF2DCC4),
        onPrimaryContainer: const Color(0xFF3F2412),
        secondary: const Color(0xFFFF7A3D),
        onSecondary: Colors.white,
        secondaryContainer: const Color(0xFFFFE2CB),
        onSecondaryContainer: const Color(0xFF6B2A05),
        tertiary: const Color(0xFF9A6F3F),
        error: const Color(0xFFB3261E),
        surface: const Color(0xFFFAF6EE),
        surfaceContainerLowest: const Color(0xFFFFFCF4),
        surfaceContainerLow: const Color(0xFFF4ECDB),
        surfaceContainer: const Color(0xFFEDE3CD),
        surfaceContainerHigh: const Color(0xFFE5D9BE),
        surfaceContainerHighest: const Color(0xFFDBCCAB),
        outline: const Color(0xFFB0A48E),
        outlineVariant: const Color(0xFFDFD4BB),
        onSurface: const Color(0xFF2A211A),
        onSurfaceVariant: const Color(0xFF6B5C4B),
      );
      scaffold = const Color(0xFFFAF6EE);
    case AppThemeOption.lightOrange:
      scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFFE07B3F),
        brightness: Brightness.light,
      ).copyWith(
        primary: const Color(0xFFE07B3F),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFFFE0C4),
        onPrimaryContainer: const Color(0xFF5C2A0C),
        secondary: const Color(0xFFD96A38),
        onSecondary: Colors.white,
        secondaryContainer: const Color(0xFFFFD7BC),
        onSecondaryContainer: const Color(0xFF5C2A0C),
        tertiary: const Color(0xFFB07852),
        error: const Color(0xFFB3261E),
        surface: const Color(0xFFFFF3E6),
        surfaceContainerLowest: const Color(0xFFFFFAF3),
        surfaceContainerLow: const Color(0xFFFCEEDD),
        surfaceContainer: const Color(0xFFFFF3E6),
        surfaceContainerHigh: const Color(0xFFF6DEC4),
        surfaceContainerHighest: const Color(0xFFEFCFAB),
        outline: const Color(0xFFC19E83),
        outlineVariant: const Color(0xFFE8D2BD),
        onSurface: const Color(0xFF2C1A0E),
        onSurfaceVariant: const Color(0xFF6E5340),
      );
      scaffold = const Color(0xFFFFF3E6);
    case AppThemeOption.softGreen:
      scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF4A7B5A),
        brightness: Brightness.light,
      ).copyWith(
        primary: const Color(0xFF4A7B5A),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFD4EDD9),
        onPrimaryContainer: const Color(0xFF1F4530),
        secondary: const Color(0xFF7DB48A),
        onSecondary: Colors.white,
        secondaryContainer: const Color(0xFFDDF0E2),
        onSecondaryContainer: const Color(0xFF234735),
        tertiary: const Color(0xFF9F8B5C),
        error: const Color(0xFFB3261E),
        surface: const Color(0xFFC7EDCC),
        surfaceContainerLowest: const Color(0xFFE8F5EB),
        surfaceContainerLow: const Color(0xFFD6EFDA),
        surfaceContainer: const Color(0xFFC7EDCC),
        surfaceContainerHigh: const Color(0xFFB9DEBE),
        surfaceContainerHighest: const Color(0xFFA8CFAD),
        outline: const Color(0xFF87A88E),
        outlineVariant: const Color(0xFFB0CCB5),
        onSurface: const Color(0xFF1F2D24),
        onSurfaceVariant: const Color(0xFF4A6552),
      );
      scaffold = const Color(0xFFC7EDCC);
    case AppThemeOption.bluePink:
      scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF6B7FE8),
        brightness: Brightness.light,
      ).copyWith(
        primary: const Color(0xFF6B7FE8),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFDDE2FF),
        onPrimaryContainer: const Color(0xFF1F2D7A),
        secondary: const Color(0xFFE85F95),
        onSecondary: Colors.white,
        secondaryContainer: const Color(0xFFFFD9E8),
        onSecondaryContainer: const Color(0xFF7A1F47),
        tertiary: const Color(0xFFA875D6),
        error: const Color(0xFFB3261E),
        surface: const Color(0xFFFAF0F6),
        surfaceContainerLowest: const Color(0xFFFFFFFF),
        surfaceContainerLow: const Color(0xFFF8EDF4),
        surfaceContainer: const Color(0xFFF1E4ED),
        surfaceContainerHigh: const Color(0xFFEAD9E5),
        surfaceContainerHighest: const Color(0xFFE2CDDD),
        outline: const Color(0xFFB69EAD),
        outlineVariant: const Color(0xFFE5D2DC),
        onSurface: const Color(0xFF2D1F2A),
        onSurfaceVariant: const Color(0xFF6E5566),
      );
      scaffold = const Color(0xFFFAF0F6);
    case AppThemeOption.lightBlueGreen:
      scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF5B9CC4),
        brightness: Brightness.light,
      ).copyWith(
        primary: const Color(0xFF5B9CC4),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFD3EAFB),
        onPrimaryContainer: const Color(0xFF103E5E),
        secondary: const Color(0xFF5FB48A),
        onSecondary: Colors.white,
        secondaryContainer: const Color(0xFFD2EFDF),
        onSecondaryContainer: const Color(0xFF124430),
        tertiary: const Color(0xFF6EB4B0),
        error: const Color(0xFFB3261E),
        surface: const Color(0xFFF1F8F5),
        surfaceContainerLowest: const Color(0xFFFFFFFF),
        surfaceContainerLow: const Color(0xFFEAF4F1),
        surfaceContainer: const Color(0xFFE0EEEB),
        surfaceContainerHigh: const Color(0xFFD2E6E2),
        surfaceContainerHighest: const Color(0xFFC1DBD7),
        outline: const Color(0xFF94B5AD),
        outlineVariant: const Color(0xFFCFE0DA),
        onSurface: const Color(0xFF1B2C28),
        onSurfaceVariant: const Color(0xFF53685F),
      );
      scaffold = const Color(0xFFF1F8F5);
  }
  return ThemeData(
    useMaterial3: true,
    brightness: option.isDark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: scaffold,
    visualDensity: VisualDensity.standard,
  );
}
