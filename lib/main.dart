import 'dart:io';

import 'package:flutter/material.dart';

import 'core/brand.dart';
import 'core/theme.dart';
import 'data/app_controller.dart';
import 'ui/home_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = AppController();
  // 先渲染首屏，再异步容错初始化本地库与会话，避免首帧前异常导致白屏闪退
  runApp(CampusDdlApp(controller: controller));
  controller.initialize();
}

class CampusDdlApp extends StatelessWidget {
  const CampusDdlApp({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final appearance = controller.appearanceConfig;
        final bgPath = appearance.backgroundImagePath;
        final bgFile = (bgPath != null && bgPath.isNotEmpty) ? File(bgPath) : null;
        final hasExistingBg = bgFile != null && bgFile.existsSync();

        return MaterialApp(
          title: AppBrand.displayName,
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(
            appearance: hasExistingBg
                ? appearance
                : appearance.copyWith(clearBackgroundImage: true),
          ),
          builder: (context, child) {
            if (!hasExistingBg) {
              return child ?? const SizedBox.shrink();
            }
            return Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: appearance.preset.color),
                Image.file(
                  bgFile,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) =>
                      ColoredBox(color: appearance.preset.color),
                ),
                ColoredBox(
                  color: Colors.white
                      .withValues(alpha: appearance.overlayOpacity),
                ),
                if (child != null) child,
              ],
            );
          },
          home: HomeShell(controller: controller),
        );
      },
    );
  }
}
