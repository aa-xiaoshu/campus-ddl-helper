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
/// - 支持「待办（全局）」与「考试周」分别独立设置背景图或 5 款内置护眼纯色；
/// - 考试周未单独设置时默认跟随待办背景；
/// - 支持调节「背景蒙层浓度（0%~85%）」与「卡片不透明度（55%~100%）」，兼顾美观与文字清晰度。
class AppearanceConfig {
  const AppearanceConfig({
    this.backgroundImagePath,
    this.presetId = 'default',
    this.overlayOpacity = 0.35,
    this.cardOpacity = 0.90,
    this.examBackgroundImagePath,
    this.examPresetId,
    this.examOverlayOpacity,
  });

  static const List<BackgroundPreset> presets = [
    BackgroundPreset(id: 'default', label: '默认纸白', color: Color(0xFFF6F7F9)),
    BackgroundPreset(id: 'mist_blue', label: '晴空雾蓝', color: Color(0xFFEEF4FC)),
    BackgroundPreset(id: 'sage_green', label: '护眼浅绿', color: Color(0xFFEDF7F2)),
    BackgroundPreset(id: 'warm_cream', label: '暖米纸感', color: Color(0xFFFAF5EC)),
    BackgroundPreset(id: 'lavender', label: '暮色淡紫', color: Color(0xFFF4F1FC)),
  ];

  static BackgroundPreset presetById(String id) => presets.firstWhere(
        (p) => p.id == id,
        orElse: () => presets.first,
      );

  final String? backgroundImagePath;
  final String presetId;

  /// 背景图上方柔光蒙层不透明度（0.0 ~ 0.85），越高文字越清晰
  final double overlayOpacity;

  /// 卡片与顶栏/底栏的不透明度（0.55 ~ 1.0）
  final double cardOpacity;

  /// 考试周专属自定义背景图路径（null 表示未单独选图）
  final String? examBackgroundImagePath;

  /// 考试周专属纯色预设 ID（null 表示跟随待办/全局背景）
  final String? examPresetId;

  /// 考试周专属背景蒙层浓度（null 表示跟随待办 overlayOpacity）
  final double? examOverlayOpacity;

  bool get hasBackgroundImage =>
      backgroundImagePath != null && backgroundImagePath!.trim().isNotEmpty;

  bool get hasExamCustomImage =>
      examBackgroundImagePath != null &&
      examBackgroundImagePath!.trim().isNotEmpty;

  bool get hasCustomExamBackground =>
      hasExamCustomImage ||
      (examPresetId != null && examPresetId!.trim().isNotEmpty);

  BackgroundPreset get preset => presetById(presetId);

  BackgroundPreset get effectiveExamPreset =>
      (examPresetId != null && examPresetId!.trim().isNotEmpty)
          ? presetById(examPresetId!)
          : preset;

  double get effectiveExamOverlayOpacity =>
      (examOverlayOpacity ?? overlayOpacity).clamp(0.0, 0.85);

  AppearanceConfig copyWith({
    String? backgroundImagePath,
    bool clearBackgroundImage = false,
    String? presetId,
    double? overlayOpacity,
    double? cardOpacity,
    String? examBackgroundImagePath,
    bool clearExamBackgroundImage = false,
    String? examPresetId,
    bool clearExamPreset = false,
    double? examOverlayOpacity,
    bool clearExamOverlayOpacity = false,
  }) {
    final nextExamOverlay = clearExamOverlayOpacity
        ? null
        : (examOverlayOpacity ?? this.examOverlayOpacity);
    return AppearanceConfig(
      backgroundImagePath: clearBackgroundImage
          ? null
          : (backgroundImagePath ?? this.backgroundImagePath),
      presetId: presetId ?? this.presetId,
      overlayOpacity: (overlayOpacity ?? this.overlayOpacity).clamp(0.0, 0.85),
      cardOpacity: (cardOpacity ?? this.cardOpacity).clamp(0.55, 1.0),
      examBackgroundImagePath: clearExamBackgroundImage
          ? null
          : (examBackgroundImagePath ?? this.examBackgroundImagePath),
      examPresetId:
          clearExamPreset ? null : (examPresetId ?? this.examPresetId),
      examOverlayOpacity: nextExamOverlay?.clamp(0.0, 0.85),
    );
  }

  static AppearanceConfig fromPrefs(Map<String, String> prefs) {
    final bgPath = prefs['ui_bg_image_path']?.trim();
    final overlay =
        double.tryParse(prefs['ui_bg_overlay_opacity'] ?? '') ?? 0.35;
    final card = double.tryParse(prefs['ui_card_opacity'] ?? '') ?? 0.90;
    final examBgPath = prefs['appearance_exam_bg_path']?.trim();
    final examPreset = prefs['appearance_exam_preset_id']?.trim();
    final examOverlayRaw = prefs['appearance_exam_overlay_opacity']?.trim();
    final examOverlay = (examOverlayRaw != null && examOverlayRaw.isNotEmpty)
        ? double.tryParse(examOverlayRaw)?.clamp(0.0, 0.85)
        : null;
    return AppearanceConfig(
      backgroundImagePath:
          (bgPath != null && bgPath.isNotEmpty) ? bgPath : null,
      presetId: prefs['ui_bg_preset'] ?? 'default',
      overlayOpacity: overlay.clamp(0.0, 0.85),
      cardOpacity: card.clamp(0.55, 1.0),
      examBackgroundImagePath:
          (examBgPath != null && examBgPath.isNotEmpty) ? examBgPath : null,
      examPresetId:
          (examPreset != null && examPreset.isNotEmpty) ? examPreset : null,
      examOverlayOpacity: examOverlay,
    );
  }

  Map<String, String> toPrefs() => {
        'ui_bg_image_path': backgroundImagePath ?? '',
        'ui_bg_preset': presetId,
        'ui_bg_overlay_opacity': overlayOpacity.toStringAsFixed(2),
        'ui_card_opacity': cardOpacity.toStringAsFixed(2),
        'appearance_exam_bg_path': examBackgroundImagePath ?? '',
        'appearance_exam_preset_id': examPresetId ?? '',
        'appearance_exam_overlay_opacity': examOverlayOpacity != null
            ? examOverlayOpacity!.toStringAsFixed(2)
            : '',
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppearanceConfig &&
        other.backgroundImagePath == backgroundImagePath &&
        other.presetId == presetId &&
        other.overlayOpacity == overlayOpacity &&
        other.cardOpacity == cardOpacity &&
        other.examBackgroundImagePath == examBackgroundImagePath &&
        other.examPresetId == examPresetId &&
        other.examOverlayOpacity == examOverlayOpacity;
  }

  @override
  int get hashCode => Object.hash(
        backgroundImagePath,
        presetId,
        overlayOpacity,
        cardOpacity,
        examBackgroundImagePath,
        examPresetId,
        examOverlayOpacity,
      );
}
