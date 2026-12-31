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
import 'package:campus_ddl/ui/home_shell.dart';
import 'package:campus_ddl/ui/widgets/task_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryDatabase extends LocalDatabase {
  _InMemoryDatabase({
    List<TaskItem>? tasks,
  }) : _tasks = List<TaskItem>.from(tasks ?? const []);

  final List<TaskItem> _tasks;
  final Map<String, String> _prefs = {};

  @override
  Future<List<CourseItem>> getAllCourses() async => const [];

  @override
  Future<void> updateCourse(CourseItem course) async {}

  @override
  Future<List<TaskItem>> getAllTasks() async => List.of(_tasks);

  @override
  Future<void> saveTask(TaskItem task) async {
    _tasks.removeWhere((t) => t.id == task.id);
    _tasks.add(task);
  }

  @override
  Future<void> deleteTask(String id) async {
    _tasks.removeWhere((t) => t.id == id);
  }

  @override
  Future<List<GradeItem>> getAllGrades() async => const [];

  @override
  Future<void> saveGrade(GradeItem grade) async {}

  @override
  Future<void> clearChaoxingCachedScores() async {}

  @override
  Future<List<CourseFileItem>> getCourseFiles(String courseId) async =>
      const [];

  @override
  Future<List<AuditLogEntry>> getRecentAuditLogs({int limit = 80}) async =>
      const [];

  @override
  Future<Map<String, String>> getAllPrefs() async => Map.of(_prefs);

  @override
  Future<void> setPref(String key, String value) async {
    _prefs[key] = value;
  }
}

class _InMemorySessionStore extends SecureSessionStore {
  @override
  Future<String?> readChaoxingCookie() async => null;

  @override
  Future<String?> readYuketangCookie() async => null;

  @override
  Future<String> readYuketangHost() async => 'changjiang.yuketang.cn';

  @override
  Future<String?> readCloudAiKey() async => null;
}

Future<AppController> _buildController({List<TaskItem>? tasks}) async {
  final controller = AppController(
    database: _InMemoryDatabase(tasks: tasks),
    sessionStore: _InMemorySessionStore(),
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

  testWidgets(
      'TaskCard left circular checkbox toggles completion with 1 tap and renders checked/unchecked cleanly on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime(2026, 12, 29, 12, 0);
    var toggleCount = 0;
    var isDone = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: StatefulBuilder(
              builder: (context, setState) {
                final task = TaskItem(
                  id: 'chaoxing:work:1:42',
                  title: '计算机网络实验四：TCP 拥塞控制仿真分析报告',
                  kind: TaskKind.assignment,
                  source: TaskSource.chaoxing,
                  status: isDone ? TaskStatus.completed : TaskStatus.pending,
                  courseName: '计算机网络',
                  deadline: now.add(const Duration(hours: 6, minutes: 30)),
                  isPinned: true,
                  updatedAt: now,
                );
                return TaskCard(
                  task: task,
                  now: now,
                  onHide: () {},
                  onTogglePin: () {},
                  onToggleDone: () {
                    toggleCount++;
                    setState(() => isDone = !isDone);
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final checkboxFinder = find.byKey(const Key('task_card_checkbox'));
    expect(checkboxFinder, findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    expect(tester.takeException(), isNull);

    // 1 tap on the left circular checkbox triggers onToggleDone and switches to checked state
    await tester.tap(checkboxFinder);
    await tester.pumpAndSettle();
    expect(toggleCount, 1);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tapping again unchecks cleanly
    await tester.tap(checkboxFinder);
    await tester.pumpAndSettle();
    expect(toggleCount, 2);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'TaskCard applies BackdropFilter frosted surface when translucent wallpaper card color is active',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime(2026, 12, 29, 12, 0);
    final task = TaskItem(
      id: 'local:exam_frosted',
      title: '概率论与数理统计期末考试',
      kind: TaskKind.exam,
      source: TaskSource.ocrImport,
      status: TaskStatus.pending,
      courseName: '概率论',
      deadline: now.add(const Duration(days: 3)),
      location: '江安一教A座302',
      seatNumber: '08号',
      updatedAt: now,
    );

    // Translucent theme (custom wallpaper active)
    final translucentTheme = buildAppTheme(
      appearance: const AppearanceConfig(
        backgroundImagePath: '/mock/wallpaper.jpg',
        cardOpacity: 0.82,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: translucentTheme,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TaskCard(
              task: task,
              now: now,
              onHide: () {},
              onTogglePin: () {},
              onToggleDone: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.byKey(const Key('task_card_checkbox')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Opaque default theme omits BackdropFilter for zero overhead
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TaskCard(
              task: task,
              now: now,
              onHide: () {},
              onTogglePin: () {},
              onToggleDone: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BackdropFilter), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'HomeShell sleek bottom NavigationBar switches tabs cleanly on 360dp with zero overflow and supports frosted wallpaper',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final controller = await _buildController(
      tasks: [
        TaskItem(
          id: 'local:exam_nav_1',
          title: '高等数学期末',
          kind: TaskKind.exam,
          source: TaskSource.manual,
          status: TaskStatus.pending,
          deadline: now.add(const Duration(days: 4)),
          updatedAt: now,
        ),
      ],
    );

    final frostedTheme = buildAppTheme(
      appearance: const AppearanceConfig(
        backgroundImagePath: '/mock/wallpaper.jpg',
        cardOpacity: 0.85,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: frostedTheme,
        home: HomeShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(HomeShell),
        matching: find.byType(BackdropFilter),
      ),
      findsAtLeastNWidgets(1),
    );
    expect(find.text('记一条'), findsOneWidget);
    expect(tester.takeException(), isNull);

    for (final label in ['考试周', '课程', '成绩', '工具', '待办']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    // Returning to 待办 tab restores the 记一条 FAB
    expect(find.text('记一条'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
