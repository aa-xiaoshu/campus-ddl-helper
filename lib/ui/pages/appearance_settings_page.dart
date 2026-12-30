import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/models/appearance_config.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../widgets/app_toast.dart';

enum _AppearanceTarget { agenda, examWeek }

/// 外观与背景个性化设置页：
/// - 支持「待办背景（全局）」与「考试周背景」分别独立设置自定义图片或 5 款护眼纯色；
/// - 考试周默认跟随待办背景，也可随时单独挑选或一键恢复跟随；
/// - 支持实时拖动「背景柔光蒙层浓度」与「卡片不透明度」，顶部卡片即时预览效果。
class AppearanceSettingsPage extends StatefulWidget {
  const AppearanceSettingsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<AppearanceSettingsPage> createState() => _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<AppearanceSettingsPage> {
  final _picker = ImagePicker();
  _AppearanceTarget _target = _AppearanceTarget.agenda;
  bool _picking = false;

  Future<void> _pickWallpaper({required bool forExamWeek}) async {
    setState(() => _picking = true);
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        imageQuality: 90,
      );
      if (file == null || !mounted) return;
      if (forExamWeek) {
        await widget.controller.setExamBackgroundImageFromPickedPath(file.path);
        if (mounted) showAppToast(context, '考试周背景图已生效');
      } else {
        await widget.controller.setBackgroundImageFromPickedPath(file.path);
        if (mounted) showAppToast(context, '待办背景图已生效');
      }
    } catch (e) {
      if (mounted) showAppToast(context, '选择背景图失败：$e');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Widget _buildPreviewStage({
    required AppearanceConfig cfg,
    required bool isExamTab,
  }) {
    final activePath = isExamTab
        ? (cfg.hasCustomExamBackground
            ? cfg.examBackgroundImagePath
            : cfg.backgroundImagePath)
        : cfg.backgroundImagePath;
    final bgFile =
        (activePath != null && activePath.isNotEmpty) ? File(activePath) : null;
    final hasExistingBg = bgFile != null && bgFile.existsSync();
    final bgColor =
        isExamTab ? cfg.effectiveExamPreset.color : cfg.preset.color;
    final veilOpacity =
        isExamTab ? cfg.effectiveExamOverlayOpacity : cfg.overlayOpacity;
    final previewCardAlpha = hasExistingBg ? cfg.cardOpacity : 1.0;
    final previewCardColor =
        AppPalette.surfaceCard.withValues(alpha: previewCardAlpha);

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppPalette.hairline),
        ),
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: bgColor)),
            if (hasExistingBg) ...[
              Positioned.fill(
                child: Image.file(
                  bgFile,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => ColoredBox(color: bgColor),
                ),
              ),
              Positioned.fill(
                child: ColoredBox(
                  color: Colors.white.withValues(alpha: veilOpacity),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.all(12),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: previewCardColor,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppPalette.hairline),
                ),
                child: isExamTab
                    ? const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.event_note_outlined,
                                size: 16,
                                color: AppPalette.examViolet,
                              ),
                              SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '高代期末考试 · 江安一教A座302',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppPalette.inkPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 6),
                          Text(
                            '考试周预览 · 09:00 开考 · 座位 18号',
                            style: TextStyle(
                              fontSize: 12.2,
                              color: AppPalette.inkSecondary,
                            ),
                          ),
                        ],
                      )
                    : const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.schedule,
                                size: 16,
                                color: AppPalette.cobaltBrand,
                              ),
                              SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '高等代数 · 第八次作业（预览卡片）',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppPalette.inkPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 6),
                          Text(
                            '学习通 · 剩 2 天 5 小时 · 01-10 23:59',
                            style: TextStyle(
                              fontSize: 12.2,
                              color: AppPalette.inkSecondary,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildAgendaSection(BuildContext context, AppearanceConfig cfg) {
    final canAdjustCardOpacity =
        cfg.hasBackgroundImage || cfg.hasExamCustomImage;

    return [
      // 1. 自定义背景图
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '自定义背景图片',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppPalette.inkPrimary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '从相册选一张自己喜欢的图片做待办及全局背景（仅保存在手机本地私有目录）。',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppPalette.inkSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _picking
                          ? null
                          : () => _pickWallpaper(forExamWeek: false),
                      icon: const Icon(
                        Icons.photo_library_outlined,
                        size: 18,
                      ),
                      label: Text(
                        cfg.hasBackgroundImage ? '更换背景图' : '从相册选背景图',
                      ),
                    ),
                  ),
                  if (cfg.hasBackgroundImage) ...[
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: () async {
                        await widget.controller.clearBackgroundImage();
                        if (context.mounted) {
                          showAppToast(context, '已清除待办背景图');
                        }
                      },
                      child: const Text(
                        '清除',
                        style: TextStyle(color: AppPalette.urgencyRed),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),

      // 2. 透明度调节（背景蒙层 + 卡片不透明度）
      Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '背景柔光蒙层',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${(cfg.overlayOpacity * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.cobaltBrand,
                    ),
                  ),
                ],
              ),
              const Text(
                '数值越高，背景图越柔和、页面文字越清晰',
                style: TextStyle(
                  fontSize: 12,
                  color: AppPalette.inkMuted,
                ),
              ),
              Slider(
                value: cfg.overlayOpacity,
                min: 0.0,
                max: 0.85,
                divisions: 17,
                onChanged: cfg.hasBackgroundImage
                    ? (v) => widget.controller.updateAppearanceConfig(
                          cfg.copyWith(overlayOpacity: v),
                        )
                    : null,
              ),
              const Divider(),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '卡片不透明度',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${(cfg.cardOpacity * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.cobaltBrand,
                    ),
                  ),
                ],
              ),
              const Text(
                '调低可让背景图从待办卡片下微微透出（需先选背景图）',
                style: TextStyle(
                  fontSize: 12,
                  color: AppPalette.inkMuted,
                ),
              ),
              Slider(
                value: cfg.cardOpacity,
                min: 0.55,
                max: 1.0,
                divisions: 9,
                onChanged: canAdjustCardOpacity
                    ? (v) => widget.controller.updateAppearanceConfig(
                          cfg.copyWith(cardOpacity: v),
                        )
                    : null,
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),

      // 3. 护眼纯色底色预设
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '纯色护眼底色',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: AppearanceConfig.presets.map((p) {
                  final selected =
                      !cfg.hasBackgroundImage && cfg.presetId == p.id;
                  return ChoiceChip(
                    selected: selected,
                    showCheckmark: false,
                    avatar: CircleAvatar(
                      backgroundColor: p.color,
                      radius: 9,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppPalette.inkMuted.withValues(alpha: 0.4),
                          ),
                        ),
                      ),
                    ),
                    label: Text(p.label),
                    onSelected: (_) async {
                      if (cfg.hasBackgroundImage) {
                        await widget.controller.clearBackgroundImage();
                      }
                      await widget.controller.updateAppearanceConfig(
                        widget.controller.appearanceConfig.copyWith(
                          presetId: p.id,
                          clearBackgroundImage: true,
                        ),
                      );
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildExamWeekSection(
    BuildContext context,
    AppearanceConfig cfg,
  ) {
    final canAdjustCardOpacity =
        cfg.hasExamCustomImage || cfg.hasBackgroundImage;
    final hasAnyExamCustomization =
        cfg.hasCustomExamBackground || cfg.examOverlayOpacity != null;

    return [
      // 1. 考试周独立背景图
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '考试周自定义背景图片',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppPalette.inkPrimary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '单独为「考试周」挑选背景图（如备考励志壁纸或清爽纯图），不影响待办页背景。',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppPalette.inkSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _picking
                          ? null
                          : () => _pickWallpaper(forExamWeek: true),
                      icon: const Icon(
                        Icons.photo_library_outlined,
                        size: 18,
                      ),
                      label: Text(
                        cfg.hasExamCustomImage ? '更换考试周背景图' : '从相册选考试周背景图',
                      ),
                    ),
                  ),
                  if (cfg.hasExamCustomImage) ...[
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: () async {
                        await widget.controller.clearExamBackgroundImage();
                        if (context.mounted) {
                          showAppToast(context, '已清除考试周背景图');
                        }
                      },
                      child: const Text(
                        '清除',
                        style: TextStyle(color: AppPalette.urgencyRed),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),

      // 2. 考试周专属背景蒙层 + 共享卡片不透明度
      Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '背景柔光蒙层',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${(cfg.effectiveExamOverlayOpacity * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.examViolet,
                    ),
                  ),
                ],
              ),
              const Text(
                '仅作用于考试周背景图，数值越高考场与倒计时越清晰',
                style: TextStyle(
                  fontSize: 12,
                  color: AppPalette.inkMuted,
                ),
              ),
              Slider(
                value: cfg.effectiveExamOverlayOpacity,
                min: 0.0,
                max: 0.85,
                divisions: 17,
                onChanged: cfg.hasExamCustomImage
                    ? (v) => widget.controller.updateAppearanceConfig(
                          cfg.copyWith(examOverlayOpacity: v),
                        )
                    : null,
              ),
              const Divider(),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '卡片不透明度',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${(cfg.cardOpacity * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.examViolet,
                    ),
                  ),
                ],
              ),
              const Text(
                '全局通用，调低可让背景图从卡片下微微透出（需先选背景图）',
                style: TextStyle(
                  fontSize: 12,
                  color: AppPalette.inkMuted,
                ),
              ),
              Slider(
                value: cfg.cardOpacity,
                min: 0.55,
                max: 1.0,
                divisions: 9,
                onChanged: canAdjustCardOpacity
                    ? (v) => widget.controller.updateAppearanceConfig(
                          cfg.copyWith(cardOpacity: v),
                        )
                    : null,
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),

      // 3. 考试周纯色底色预设（含「跟随待办」）
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '考试周纯色底色',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ChoiceChip(
                    selected: !cfg.hasCustomExamBackground,
                    showCheckmark: false,
                    avatar: const Icon(
                      Icons.link_outlined,
                      size: 16,
                      color: AppPalette.inkSecondary,
                    ),
                    label: const Text('跟随待办'),
                    onSelected: (_) async {
                      await widget.controller.resetExamAppearance();
                    },
                  ),
                  ...AppearanceConfig.presets.map((p) {
                    final selected =
                        !cfg.hasExamCustomImage && cfg.examPresetId == p.id;
                    return ChoiceChip(
                      selected: selected,
                      showCheckmark: false,
                      avatar: CircleAvatar(
                        backgroundColor: p.color,
                        radius: 9,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppPalette.inkMuted.withValues(alpha: 0.4),
                            ),
                          ),
                        ),
                      ),
                      label: Text(p.label),
                      onSelected: (_) async {
                        if (cfg.hasExamCustomImage) {
                          await widget.controller.clearExamBackgroundImage();
                        }
                        await widget.controller.updateAppearanceConfig(
                          widget.controller.appearanceConfig.copyWith(
                            examPresetId: p.id,
                            clearExamBackgroundImage: true,
                          ),
                        );
                      },
                    );
                  }),
                ],
              ),
            ],
          ),
        ),
      ),
      if (hasAnyExamCustomization) ...[
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () async {
              await widget.controller.resetExamAppearance();
              if (context.mounted) {
                showAppToast(context, '考试周已恢复跟随待办背景');
              }
            },
            icon: const Icon(Icons.link_outlined, size: 18),
            label: const Text('恢复跟随待办背景'),
          ),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final cfg = widget.controller.appearanceConfig;
        final isExamTab = _target == _AppearanceTarget.examWeek;

        return Scaffold(
          appBar: AppBar(
            title: const Text('外观与背景设置'),
            actions: [
              TextButton(
                onPressed: () async {
                  await widget.controller.resetAppearance();
                  if (context.mounted) showAppToast(context, '已恢复默认外观');
                },
                child: const Text('恢复默认'),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
            children: [
              SegmentedButton<_AppearanceTarget>(
                segments: const [
                  ButtonSegment<_AppearanceTarget>(
                    value: _AppearanceTarget.agenda,
                    icon: Icon(Icons.checklist_rounded, size: 17),
                    label: Text('待办背景'),
                  ),
                  ButtonSegment<_AppearanceTarget>(
                    value: _AppearanceTarget.examWeek,
                    icon: Icon(Icons.event_note_outlined, size: 17),
                    label: Text('考试周背景'),
                  ),
                ],
                selected: {_target},
                showSelectedIcon: false,
                onSelectionChanged: (next) {
                  if (next.isEmpty) return;
                  setState(() => _target = next.first);
                },
              ),
              const SizedBox(height: 14),

              // 顶部实时效果预览卡片
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 8),
                child: Text(
                  isExamTab
                      ? '考试周实时预览（未单独设置时默认跟随待办）'
                      : '实时预览（拖动下方滑块即时生效）',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.inkSecondary,
                  ),
                ),
              ),
              _buildPreviewStage(cfg: cfg, isExamTab: isExamTab),
              const SizedBox(height: 16),
              if (isExamTab)
                ..._buildExamWeekSection(context, cfg)
              else
                ..._buildAgendaSection(context, cfg),
            ],
          ),
        );
      },
    );
  }
}
