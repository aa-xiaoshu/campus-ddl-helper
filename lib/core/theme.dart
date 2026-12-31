import 'package:flutter/material.dart';

import 'models/appearance_config.dart';

/// 克制的学术看板配色体系：冷白纸感底色 + 1px 细线卡片 + 仅在紧急 DDL 处使用高亮警示色。
class AppPalette {
  AppPalette._();

  static const Color paperCanvas = Color(0xFFF6F7F9);
  static const Color surfaceCard = Color(0xFFFFFFFF);
  static const Color hairline = Color(0xFFE7ECF2);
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

  /// 极克制的物理卡片弥散阴影（浅墨低透明度，避免灰重 SaaS 投影）
  static const List<BoxShadow> cardShadow = [
    BoxShadow(
      color: Color(0x0A0F172A),
      blurRadius: 14,
      offset: Offset(0, 4),
    ),
  ];

  /// 等宽数字特性：用于倒计时、日期时刻与统计数字，避免数字跳动错位
  static const List<FontFeature> tabularFigures = [
    FontFeature.tabularFigures(),
  ];

  static Color platformFg(String platform) {
    switch (platform) {
      case 'chaoxing':
        return cobaltBrand;
      case 'yuketang':
        return calmTeal;
      case 'zhihuishu':
        return examViolet;
      case 'ocr_import':
        return urgencyAmber;
      default:
        return inkSecondary;
    }
  }

  static Color platformBg(String platform) {
    switch (platform) {
      case 'chaoxing':
        return cobaltSoft;
      case 'yuketang':
        return calmTealSoft;
      case 'zhihuishu':
        return examVioletSoft;
      case 'ocr_import':
        return urgencyAmberSoft;
      default:
        return paperCanvas;
    }
  }

  static String platformName(String platform) {
    switch (platform) {
      case 'chaoxing':
        return '学习通';
      case 'yuketang':
        return '雨课堂';
      case 'zhihuishu':
        return '知到';
      case 'ocr_import':
        return '识图';
      case 'text_parse':
        return '文字';
      default:
        return '手动';
    }
  }
}

ThemeData buildAppTheme({
  AppearanceConfig appearance = const AppearanceConfig(),
}) {
  final hasBg = appearance.hasBackgroundImage;
  final cardAlpha = hasBg ? appearance.cardOpacity : 1.0;
  final barAlpha = hasBg ? appearance.cardOpacity.clamp(0.75, 0.96) : 1.0;
  final cardColor = AppPalette.surfaceCard.withValues(alpha: cardAlpha);
  final barColor = hasBg
      ? AppPalette.surfaceCard.withValues(alpha: barAlpha)
      : appearance.preset.color;
  final navColor = hasBg
      ? AppPalette.surfaceCard.withValues(alpha: barAlpha)
      : AppPalette.surfaceCard;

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
    scaffoldBackgroundColor: hasBg ? Colors.transparent : appearance.preset.color,
    appBarTheme: AppBarTheme(
      backgroundColor: barColor,
      foregroundColor: AppPalette.inkPrimary,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      surfaceTintColor: Colors.transparent,
      titleSpacing: 16,
      titleTextStyle: const TextStyle(
        color: AppPalette.inkPrimary,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
    ),
    cardTheme: CardThemeData(
      color: cardColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppPalette.hairline, width: 1),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: navColor,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppPalette.cobaltBrand.withValues(alpha: 0.10),
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      elevation: 0,
      height: 60,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: selected ? 22 : 21.5,
          color: selected ? AppPalette.cobaltBrand : AppPalette.inkSecondary,
        );
      }),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 11.5,
          height: 1.15,
          letterSpacing: -0.1,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? AppPalette.cobaltBrand : AppPalette.inkSecondary,
        );
      }),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: cardColor,
      selectedColor: AppPalette.cobaltSoft,
      checkmarkColor: AppPalette.cobaltBrand,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      selectedShadowColor: Colors.transparent,
      elevation: 0,
      pressElevation: 0,
      side: const BorderSide(color: AppPalette.hairline, width: 1),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
      labelPadding: const EdgeInsets.symmetric(horizontal: 3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      labelStyle: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        color: AppPalette.inkPrimary,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppPalette.surfaceCard,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      shadowColor: const Color(0x180F172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppPalette.hairline),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppPalette.surfaceCard,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppPalette.surfaceCard,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppPalette.hairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppPalette.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppPalette.cobaltBrand, width: 1.4),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    dividerTheme: const DividerThemeData(
      color: AppPalette.hairline,
      thickness: 1,
      space: 1,
    ),
  );
}
