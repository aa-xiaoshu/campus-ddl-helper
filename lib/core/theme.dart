import 'package:flutter/material.dart';

/// 克制的学术看板配色体系：冷白纸感底色 + 1px 细线卡片 + 仅在紧急 DDL 处使用高亮警示色。
class AppPalette {
  AppPalette._();

  static const Color paperCanvas = Color(0xFFF6F7F9);
  static const Color surfaceCard = Color(0xFFFFFFFF);
  static const Color hairline = Color(0xFFE5E9F0);
  static const Color inkPrimary = Color(0xFF131B26);
  static const Color inkSecondary = Color(0xFF5B6778);
  static const Color inkMuted = Color(0xFF8C97A8);

  static const Color cobaltBrand = Color(0xFF1D5BD6);
  static const Color cobaltSoft = Color(0xFFEBF2FF);

  static const Color urgencyRed = Color(0xFFDC2626);
  static const Color urgencyRedSoft = Color(0xFFFEF2F2);
  static const Color urgencyAmber = Color(0xFFD97706);
  static const Color urgencyAmberSoft = Color(0xFFFFFBEB);
  static const Color calmTeal = Color(0xFF0D9488);
  static const Color calmTealSoft = Color(0xFFF0FDFA);
  static const Color examViolet = Color(0xFF6D28D9);
  static const Color examVioletSoft = Color(0xFFF5F3FF);
}

ThemeData buildAppTheme() {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: AppPalette.cobaltBrand,
    brightness: Brightness.light,
    surface: AppPalette.surfaceCard,
    primary: AppPalette.cobaltBrand,
    error: AppPalette.urgencyRed,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: AppPalette.paperCanvas,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppPalette.paperCanvas,
      foregroundColor: AppPalette.inkPrimary,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: AppPalette.inkPrimary,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
    ),
    cardTheme: CardThemeData(
      color: AppPalette.surfaceCard,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppPalette.hairline, width: 1),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppPalette.surfaceCard,
      indicatorColor: AppPalette.cobaltSoft,
      elevation: 0,
      height: 66,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? AppPalette.cobaltBrand : AppPalette.inkSecondary,
        );
      }),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppPalette.surfaceCard,
      selectedColor: AppPalette.cobaltSoft,
      side: const BorderSide(color: AppPalette.hairline),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      labelStyle: const TextStyle(fontSize: 13, color: AppPalette.inkPrimary),
    ),
    dividerTheme: const DividerThemeData(
      color: AppPalette.hairline,
      thickness: 1,
      space: 1,
    ),
  );
}
