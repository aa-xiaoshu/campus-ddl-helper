import 'package:flutter/material.dart';

import 'core/brand.dart';
import 'core/theme.dart';
import 'data/app_controller.dart';
import 'ui/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = AppController();
  await controller.initialize();
  runApp(CampusDdlApp(controller: controller));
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
