import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/models/appearance_config.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../widgets/app_toast.dart';

/// 外观与背景个性化设置页：
/// - 支持从相册挑选自定义背景图，或一键切换 5 款护眼纯色底色；
/// - 支持实时拖动「背景柔光蒙层浓度」与「卡片不透明度」，顶部卡片即时预览效果。
class AppearanceSettingsPage extends StatefulWidget {
  const AppearanceSettingsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<AppearanceSettingsPage> createState() => _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<AppearanceSettingsPage> {
  final _picker = ImagePicker();
  bool _picking = false;

  Future<void> _pickWallpaper() async {
    setState(() => _picking = true);
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        imageQuality: 90,
      );
      if (file == null || !mounted) return;
      await widget.controller.setBackgroundImageFromPickedPath(file.path);
      if (mounted) showAppToast(context, '背景图已生效');
    } catch (e) {
      if (mounted) showAppToast(context, '选择背景图失败：$e');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final cfg = widget.controller.appearanceConfig;
        final cardColor =
            Theme.of(context).cardTheme.color ?? AppPalette.surfaceCard;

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
              // 顶部实时效果预览卡片
              const Padding(
                padding: EdgeInsets.only(left: 2, bottom: 8),
                child: Text(
                  '实时预览（拖动下方滑块即时生效）',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.inkSecondary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppPalette.hairline),
                ),
                child: const Column(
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
              const SizedBox(height: 16),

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
                        '从相册选一张自己喜欢的图片做全局背景（仅保存在手机本地私有目录）。',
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
                              onPressed: _picking ? null : _pickWallpaper,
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
                                  showAppToast(context, '已清除背景图');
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
                        onChanged: cfg.hasBackgroundImage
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
                                    color: AppPalette.inkMuted
                                        .withValues(alpha: 0.4),
                                  ),
                                ),
                              ),
                            ),
                            label: Text(p.label),
                            onSelected: (_) async {
                              await widget.controller.updateAppearanceConfig(
                                cfg.copyWith(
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
            ],
          ),
        );
      },
    );
  }
}
