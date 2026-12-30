import 'package:flutter/material.dart';

class BackgroundPreset {
  const BackgroundPreset({
    required this.id,
    required this.label,
    required this.color,
  });

  final String id;
  final String label;
  final Color color;
}

/// 全局外观与背景个性化配置：
/// - 支持相册自定义背景图（复制到应用私有目录，相册删图不影响）或 5 款内置护眼纯色；
/// - 支持独立调节「背景蒙层浓度（0%~85%）」与「卡片不透明度（55%~100%）」，兼顾美观与文字清晰度。
class AppearanceConfig {
  const AppearanceConfig({
    this.backgroundImagePath,
    this.presetId = 'default',
    this.overlayOpacity = 0.35,
    this.cardOpacity = 0.90,
  });

  static const List<BackgroundPreset> presets = [
    BackgroundPreset(id: 'default', label: '默认纸白', color: Color(0xFFF6F7F9)),
    BackgroundPreset(id: 'mist_blue', label: '晴空雾蓝', color: Color(0xFFEEF4FC)),
    BackgroundPreset(id: 'sage_green', label: '护眼浅绿', color: Color(0xFFEDF7F2)),
    BackgroundPreset(id: 'warm_cream', label: '暖米纸感', color: Color(0xFFFAF5EC)),
    BackgroundPreset(id: 'lavender', label: '暮色淡紫', color: Color(0xFFF4F1FC)),
  ];

  final String? backgroundImagePath;
  final String presetId;

  /// 背景图上方柔光蒙层不透明度（0.0 ~ 0.85），越高文字越清晰
  final double overlayOpacity;

  /// 卡片与顶栏/底栏的不透明度（0.55 ~ 1.0）
  final double cardOpacity;

  bool get hasBackgroundImage =>
      backgroundImagePath != null && backgroundImagePath!.trim().isNotEmpty;

  BackgroundPreset get preset => presets.firstWhere(
        (p) => p.id == presetId,
        orElse: () => presets.first,
      );

  AppearanceConfig copyWith({
    String? backgroundImagePath,
    bool clearBackgroundImage = false,
    String? presetId,
    double? overlayOpacity,
    double? cardOpacity,
  }) {
    return AppearanceConfig(
      backgroundImagePath: clearBackgroundImage
          ? null
          : (backgroundImagePath ?? this.backgroundImagePath),
      presetId: presetId ?? this.presetId,
      overlayOpacity: (overlayOpacity ?? this.overlayOpacity).clamp(0.0, 0.85),
      cardOpacity: (cardOpacity ?? this.cardOpacity).clamp(0.55, 1.0),
    );
  }

  static AppearanceConfig fromPrefs(Map<String, String> prefs) {
    final bgPath = prefs['ui_bg_image_path']?.trim();
    final overlay =
        double.tryParse(prefs['ui_bg_overlay_opacity'] ?? '') ?? 0.35;
    final card = double.tryParse(prefs['ui_card_opacity'] ?? '') ?? 0.90;
    return AppearanceConfig(
      backgroundImagePath: (bgPath != null && bgPath.isNotEmpty) ? bgPath : null,
      presetId: prefs['ui_bg_preset'] ?? 'default',
      overlayOpacity: overlay.clamp(0.0, 0.85),
      cardOpacity: card.clamp(0.55, 1.0),
    );
  }

  Map<String, String> toPrefs() => {
        'ui_bg_image_path': backgroundImagePath ?? '',
        'ui_bg_preset': presetId,
        'ui_bg_overlay_opacity': overlayOpacity.toStringAsFixed(2),
        'ui_card_opacity': cardOpacity.toStringAsFixed(2),
      };
}
