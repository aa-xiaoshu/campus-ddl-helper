import 'dart:convert';
import 'dart:io';

import 'package:campus_ddl/core/models/appearance_config.dart';
import 'package:campus_ddl/core/models/audit_log_entry.dart';
import 'package:campus_ddl/core/models/course_file.dart';
import 'package:campus_ddl/core/models/course_item.dart';
import 'package:campus_ddl/core/models/grade_item.dart';
import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/core/theme.dart';
import 'package:campus_ddl/data/app_controller.dart';
import 'package:campus_ddl/data/local_database.dart';
import 'package:campus_ddl/data/secure_session_store.dart';
import 'package:campus_ddl/services/backup_service.dart';
import 'package:campus_ddl/ui/pages/appearance_settings_page.dart';
import 'package:campus_ddl/ui/pages/exam_week_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemDb extends LocalDatabase {
  _MemDb({List<TaskItem>? tasks})
      : _tasks = List<TaskItem>.from(tasks ?? const []);

  final List<TaskItem> _tasks;
  final Map<String, String> prefs = {'chaoxing_grade_parser_ver': '2'};

  @override
  Future<List<CourseItem>> getAllCourses() async => const [];

  @override
  Future<List<TaskItem>> getAllTasks() async => List.of(_tasks);

  @override
  Future<List<GradeItem>> getAllGrades() async => const [];

  @override
  Future<List<CourseFileItem>> getCourseFiles(String courseId) async =>
      const [];

  @override
  Future<List<AuditLogEntry>> getRecentAuditLogs({int limit = 80}) async =>
      const [];

  @override
  Future<Map<String, String>> getAllPrefs() async => Map.of(prefs);

  @override
  Future<void> setPref(String key, String value) async {
    prefs[key] = value;
  }

  @override
  Future<void> clearChaoxingCachedScores() async {}
}

class _MemSession extends SecureSessionStore {
  @override
  Future<String?> readChaoxingCookie() async => null;

  @override
  Future<String?> readYuketangCookie() async => null;

  @override
  Future<String> readYuketangHost() async => 'changjiang.yuketang.cn';

  @override
  Future<String?> readCloudAiKey() async => null;
}

Future<AppController> _createController({List<TaskItem>? tasks}) async {
  final controller = AppController(
    database: _MemDb(tasks: tasks),
    sessionStore: _MemSession(),
  );
  await controller.initialize();
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (MethodCall methodCall) async => true,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('io.github.aaxiaoshu.campus_ddl/reminders'),
      (MethodCall methodCall) async => 0,
    );
  });

  group('AppearanceConfig exam week separation', () {
    test('defaults fall back to agenda preset and overlay opacity', () {
      const cfg = AppearanceConfig(
        presetId: 'mist_blue',
        overlayOpacity: 0.45,
        cardOpacity: 0.85,
      );

      expect(cfg.hasExamCustomImage, isFalse);
      expect(cfg.hasCustomExamBackground, isFalse);
      expect(cfg.effectiveExamPreset.id, 'mist_blue');
      expect(cfg.effectiveExamOverlayOpacity, closeTo(0.45, 0.0001));
    });

    test('serialization round-trip, copyWith clear flags, and equality', () {
      const custom = AppearanceConfig(
        backgroundImagePath: '/data/wallpapers/bg_1.jpg',
        presetId: 'mist_blue',
        overlayOpacity: 0.30,
        cardOpacity: 0.85,
        examBackgroundImagePath: '/data/wallpapers/exam_bg_2.png',
        examPresetId: 'sage_green',
        examOverlayOpacity: 0.55,
      );

      expect(custom.hasExamCustomImage, isTrue);
      expect(custom.hasCustomExamBackground, isTrue);
      expect(custom.effectiveExamPreset.id, 'sage_green');
      expect(custom.effectiveExamOverlayOpacity, closeTo(0.55, 0.0001));

      final prefs = custom.toPrefs();
      expect(prefs['ui_bg_image_path'], '/data/wallpapers/bg_1.jpg');
      expect(prefs['ui_bg_preset'], 'mist_blue');
      expect(prefs['appearance_exam_bg_path'], '/data/wallpapers/exam_bg_2.png');
      expect(prefs['appearance_exam_preset_id'], 'sage_green');
      expect(prefs['appearance_exam_overlay_opacity'], '0.55');

      final restored = AppearanceConfig.fromPrefs(prefs);
      expect(restored, equals(custom));
      expect(restored.hashCode, equals(custom.hashCode));

      final clearedExam = restored.copyWith(
        clearExamBackgroundImage: true,
        clearExamPreset: true,
        clearExamOverlayOpacity: true,
      );
      expect(clearedExam.hasExamCustomImage, isFalse);
      expect(clearedExam.hasCustomExamBackground, isFalse);
      expect(clearedExam.examPresetId, isNull);
      expect(clearedExam.examOverlayOpacity, isNull);
      expect(clearedExam.presetId, 'mist_blue');
      expect(clearedExam.backgroundImagePath, '/data/wallpapers/bg_1.jpg');
      expect(clearedExam.effectiveExamPreset.id, 'mist_blue');
      expect(clearedExam.effectiveExamOverlayOpacity, closeTo(0.30, 0.0001));
    });

    test('BackupService preserves exam preset/overlay prefs and excludes image paths', () {
      const cfg = AppearanceConfig(
        backgroundImagePath: '/data/wallpapers/bg_secret.jpg',
        presetId: 'mist_blue',
        overlayOpacity: 0.35,
        cardOpacity: 0.90,
        examBackgroundImagePath: '/data/wallpapers/exam_bg_secret.png',
        examPresetId: 'lavender',
        examOverlayOpacity: 0.60,
      );

      final raw = BackupService.encodeBackupJson(
        courses: const [],
        tasks: const [],
        grades: const [],
        prefs: cfg.toPrefs(),
        exportedAt: DateTime(2026, 12, 30, 15, 30),
      );

      expect(raw, isNot(contains('bg_secret.jpg')));
      expect(raw, isNot(contains('exam_bg_secret.png')));
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final prefsMap = (decoded['prefs'] as Map).cast<String, dynamic>();
      expect(prefsMap.containsKey('ui_bg_image_path'), isFalse);
      expect(prefsMap.containsKey('appearance_exam_bg_path'), isFalse);
      expect(prefsMap['ui_bg_preset'], 'mist_blue');
      expect(prefsMap['appearance_exam_preset_id'], 'lavender');
      expect(prefsMap['appearance_exam_overlay_opacity'], '0.60');

      final restoredPayload = BackupService.decodeBackupJson(raw);
      final restoredCfg = AppearanceConfig.fromPrefs(restoredPayload.prefs);
      expect(restoredCfg.presetId, 'mist_blue');
      expect(restoredCfg.examPresetId, 'lavender');
      expect(restoredCfg.examOverlayOpacity, closeTo(0.60, 0.0001));
      expect(restoredCfg.backgroundImagePath, isNull);
      expect(restoredCfg.examBackgroundImagePath, isNull);
    });
  });

  group('AppearanceSettingsPage & ExamWeekPage widgets', () {
    testWidgets(
        'AppearanceSettingsPage configures Exam Week independently without modifying Agenda preset on 360dp',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = await _createController();
      await controller.updateAppearanceConfig(
        const AppearanceConfig(presetId: 'mist_blue'),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(appearance: controller.appearanceConfig),
          home: AppearanceSettingsPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('待办背景'), findsOneWidget);
      expect(find.text('考试周背景'), findsOneWidget);

      // 切换到「考试周背景」分段
      await tester.tap(find.text('考试周背景'));
      await tester.pumpAndSettle();

      expect(find.text('高代期末考试 · 江安一教A座302'), findsOneWidget);
      expect(find.text('从相册选考试周背景图'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.widgetWithText(ChoiceChip, '护眼浅绿'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '护眼浅绿'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '护眼浅绿'));
      await tester.pumpAndSettle();

      expect(controller.appearanceConfig.presetId, 'mist_blue');
      expect(controller.appearanceConfig.examPresetId, 'sage_green');
      expect(controller.appearanceConfig.hasCustomExamBackground, isTrue);
      expect(controller.appearanceSummary, '待办与考试周已分别自定义背景');

      // 一键恢复跟随待办背景
      await tester.scrollUntilVisible(
        find.text('恢复跟随待办背景'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('恢复跟随待办背景'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('恢复跟随待办背景'));
      await tester.pumpAndSettle();
      // 等待顶部 showAppToast 的 2.55s 自动收起计时器结束
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(controller.appearanceConfig.presetId, 'mist_blue');
      expect(controller.appearanceConfig.examPresetId, isNull);
      expect(controller.appearanceConfig.hasCustomExamBackground, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'ExamWeekPage renders dedicated preset backdrop cleanly on 360dp',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final now = DateTime.now();
      final controller = await _createController(
        tasks: [
          TaskItem(
            id: 'local:exam_bg_test',
            title: '高等代数期末考试',
            kind: TaskKind.exam,
            source: TaskSource.manual,
            status: TaskStatus.pending,
            deadline: now.add(const Duration(days: 3)),
            location: '江安一教A座302',
            seatNumber: '18号',
            updatedAt: now,
          ),
        ],
      );

      await controller.updateAppearanceConfig(
        const AppearanceConfig(
          presetId: 'mist_blue',
          examPresetId: 'sage_green',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(appearance: controller.appearanceConfig),
          home: ExamWeekPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('考试周'), findsOneWidget);
      expect(find.text('高等代数期末考试'), findsOneWidget);

      // 验证 ExamWeekPage 使用了独立背景层（护眼浅绿）且 Scaffold 背景透明
      final examScaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
      expect(examScaffold.backgroundColor, Colors.transparent);
      final coloredBoxes = tester.widgetList<ColoredBox>(find.byType(ColoredBox));
      expect(
        coloredBoxes.any((b) => b.color == const Color(0xFFEDF7F2)),
        isTrue,
      );
      expect(tester.takeException(), isNull);

      // 测试恢复跟随待办背景后，ExamWeekPage 取消独立背景层
      await controller.resetExamAppearance();
      await tester.pumpAndSettle();
      final inheritedScaffold =
          tester.widget<Scaffold>(find.byType(Scaffold).last);
      expect(inheritedScaffold.backgroundColor, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'ExamWeekPage renders custom exam image with white overlay veil cleanly',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 写入一个 1x1 合法 PNG 到临时目录用于验证 Image.file + 蒙层渲染（使用同步 IO 避免 FakeAsync 阻塞）
      final tmpDir = Directory.systemTemp.createTempSync('exam_bg_test_');
      addTearDown(() {
        if (tmpDir.existsSync()) {
          tmpDir.deleteSync(recursive: true);
        }
      });
      final pngBytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=',
      );
      final imgFile = File('${tmpDir.path}/exam_bg.png');
      imgFile.writeAsBytesSync(pngBytes);

      final controller = await _createController();
      await controller.updateAppearanceConfig(
        AppearanceConfig(
          presetId: 'default',
          examBackgroundImagePath: imgFile.path,
          examOverlayOpacity: 0.40,
          cardOpacity: 0.85,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(appearance: controller.appearanceConfig),
          home: ExamWeekPage(controller: controller),
        ),
      );
      await tester.pump();

      expect(find.byType(Image), findsOneWidget);
      final coloredBoxes = tester.widgetList<ColoredBox>(find.byType(ColoredBox));
      expect(
        coloredBoxes.any(
          (b) => b.color == Colors.white.withValues(alpha: 0.40),
        ),
        isTrue,
      );
      expect(controller.appearanceSummary, '考试周已独立设置背景（自定义背景图）');
      expect(tester.takeException(), isNull);
    });
  });
}
