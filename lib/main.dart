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
    return MaterialApp(
      title: AppBrand.displayName,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: HomeShell(controller: controller),
    );
  }
}
