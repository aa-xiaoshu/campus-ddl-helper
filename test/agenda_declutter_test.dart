import 'package:campus_ddl/core/models/audit_log_entry.dart';
import 'package:campus_ddl/core/models/course_file.dart';
import 'package:campus_ddl/core/models/course_item.dart';
import 'package:campus_ddl/core/models/grade_item.dart';
import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/core/theme.dart';
import 'package:campus_ddl/data/app_controller.dart';
import 'package:campus_ddl/data/local_database.dart';
import 'package:campus_ddl/data/secure_session_store.dart';
import 'package:campus_ddl/ui/pages/agenda_page.dart';
import 'package:campus_ddl/ui/pages/calendar_view_page.dart';
import 'package:campus_ddl/ui/widgets/task_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemDb extends LocalDatabase {
  _MemDb({List<TaskItem>? tasks})
      : _tasks = List<TaskItem>.from(tasks ?? const []);

  final List<TaskItem> _tasks;
  final Map<String, String> _prefs = {};

  @override
  Future<List<CourseItem>> getAllCourses() async => const [];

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

class _MemSessionStore extends SecureSessionStore {
  @override
  Future<String?> readChaoxingCookie() async => null;

  @override
  Future<String?> readYuketangCookie() async => null;

  @override
  Future<String> readYuketangHost() async => 'changjiang.yuketang.cn';

  @override
  Future<String?> readCloudAiKey() async => null;
}

Future<AppController> _buildController(List<TaskItem> tasks) async {
  final controller = AppController(
    database: _MemDb(tasks: tasks),
    sessionStore: _MemSessionStore(),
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
      (MethodCall call) async => true,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('io.github.aaxiaoshu.campus_ddl/reminders'),
      (MethodCall call) async {
        if (call.method == 'syncReminders') return 0;
        return true;
      },
    );
  });

  testWidgets(
      'AgendaPage decluttered header keeps filters on 1 compact row with generous task viewport on 360x780dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final controller = await _buildController([
      TaskItem(
        id: 'chaoxing:work:1:1',
        title: '操作系统实验二报告',
        kind: TaskKind.assignment,
        source: TaskSource.chaoxing,
        status: TaskStatus.pending,
        courseName: '操作系统',
        deadline: now.add(const Duration(hours: 6)),
        updatedAt: now,
      ),
      TaskItem(
        id: 'yuketang:work:2:2',
        title: '数据结构雨课堂测验',
        kind: TaskKind.assignment,
        source: TaskSource.yuketang,
        status: TaskStatus.pending,
        courseName: '数据结构',
        deadline: now.add(const Duration(hours: 18)),
        updatedAt: now,
      ),
      TaskItem(
        id: 'local:exam:3',
        title: '概率论期中考试',
        kind: TaskKind.exam,
        source: TaskSource.manual,
        status: TaskStatus.pending,
        courseName: '概率论',
        deadline: now.add(const Duration(days: 2)),
        location: '江安一教B座105',
        updatedAt: now,
      ),
      TaskItem(
        id: 'chaoxing:work:1:4',
        title: '已提交的线性代数作业',
        kind: TaskKind.assignment,
        source: TaskSource.chaoxing,
        status: TaskStatus.submitted,
        courseName: '线性代数',
        deadline: now.add(const Duration(days: 3)),
        updatedAt: now,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: AgendaPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    // 1. Single unified compact filter row (height <= 44dp)
    final filterBarRect =
        tester.getRect(find.byKey(const Key('agenda_filter_bar')));
    expect(filterBarRect.height, lessThanOrEqualTo(44.0));

    // Category chip & platform chip sit on the exact same horizontal row
    final assignmentRect =
        tester.getRect(find.widgetWithText(FilterChip, '作业'));
    final chaoxingRect =
        tester.getRect(find.widgetWithText(ChoiceChip, '学习通'));
    expect((assignmentRect.center.dy - chaoxingRect.center.dy).abs(),
        lessThanOrEqualTo(2.0));

    // Filter sheet button fits cleanly inside 360dp width
    final filterBtnRect =
        tester.getRect(find.byKey(const Key('agenda_filter_sheet_btn')));
    expect(filterBtnRect.right, lessThanOrEqualTo(360.0));

    // 2. Generous vertical space above the fold (even before dismissing banner)
    final firstCardTop = tester.getRect(find.byType(TaskCard).first).top;
    expect(firstCardTop, lessThan(260.0));

    // Dismiss quick guide banner -> first card moves even higher and 3 cards fit above the fold
    await tester.tap(find.byTooltip('不再显示提示'));
    await tester.pumpAndSettle();
    final afterDismissFirstTop =
        tester.getRect(find.byType(TaskCard).first).top;
    expect(afterDismissFirstTop, lessThan(215.0));

    final visibleCardsAboveFold = tester
        .widgetList<TaskCard>(find.byType(TaskCard))
        .length;
    expect(visibleCardsAboveFold, greaterThanOrEqualTo(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'AgendaPage filter bottom sheet filters platform & completed tasks with badge, 1-tap pill clear & reset',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final controller = await _buildController([
      TaskItem(
        id: 'chaoxing:work:1:10',
        title: '学习通计网作业',
        kind: TaskKind.assignment,
        source: TaskSource.chaoxing,
        status: TaskStatus.pending,
        courseName: '计算机网络',
        deadline: now.add(const Duration(hours: 8)),
        updatedAt: now,
      ),
      TaskItem(
        id: 'yuketang:work:2:20',
        title: '雨课堂微积分练习',
        kind: TaskKind.assignment,
        source: TaskSource.yuketang,
        status: TaskStatus.pending,
        courseName: '微积分',
        deadline: now.add(const Duration(hours: 12)),
        updatedAt: now,
      ),
      TaskItem(
        id: 'yuketang:work:2:21',
        title: '雨课堂已提交实验',
        kind: TaskKind.assignment,
        source: TaskSource.yuketang,
        status: TaskStatus.submitted,
        courseName: '微积分',
        deadline: now.add(const Duration(days: 2)),
        updatedAt: now,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: AgendaPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    // Completed task is hidden by default
    expect(find.text('学习通计网作业'), findsOneWidget);
    expect(find.text('雨课堂微积分练习'), findsOneWidget);
    expect(find.text('雨课堂已提交实验'), findsNothing);

    // Open filter sheet via right-side 「筛选」 button
    await tester.tap(find.byKey(const Key('agenda_filter_sheet_btn')));
    await tester.pumpAndSettle();

    final sheetFinder = find.byKey(const Key('agenda_filter_sheet'));
    expect(sheetFinder, findsOneWidget);
    expect(find.text('来源筛选'), findsOneWidget);
    expect(find.text('显示内容'), findsOneWidget);

    // Filter by 雨课堂 inside the sheet
    await tester.tap(
      find.descendant(
        of: sheetFinder,
        matching: find.widgetWithText(ChoiceChip, '雨课堂'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('查看 1 条待办'), findsOneWidget);

    // Toggle 含已提交 inside the sheet -> now 2 Yuketang tasks match
    await tester.tap(
      find.descendant(
        of: sheetFinder,
        matching: find.widgetWithText(FilterChip, '含已提交'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('查看 2 条待办'), findsOneWidget);

    // Close sheet via confirm button
    await tester.tap(find.text('查看 2 条待办'));
    await tester.pumpAndSettle();

    // Verify filtered tasks, active count badge (2), and 1-tap clear pills
    expect(find.text('雨课堂微积分练习'), findsOneWidget);
    expect(find.text('雨课堂已提交实验'), findsOneWidget);
    expect(find.text('学习通计网作业'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('agenda_filter_sheet_btn')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('agenda_active_platform_pill')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('agenda_active_completed_pill')),
      findsOneWidget,
    );

    // 1-tap clear active platform pill -> Chaoxing task reappears, badge drops to 1
    await tester.tap(find.byKey(const Key('agenda_active_platform_pill')));
    await tester.pumpAndSettle();
    expect(find.text('学习通计网作业'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('agenda_filter_sheet_btn')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );

    // Open filter sheet again and tap 「一键重置筛选」 -> resets everything
    await tester.tap(find.byKey(const Key('agenda_filter_sheet_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('agenda_filter_reset_btn')));
    await tester.pumpAndSettle();
    expect(find.text('查看 2 条待办'), findsOneWidget);

    await tester.tap(find.text('查看 2 条待办'));
    await tester.pumpAndSettle();
    expect(find.text('学习通计网作业'), findsOneWidget);
    expect(find.text('雨课堂微积分练习'), findsOneWidget);
    expect(find.text('雨课堂已提交实验'), findsNothing);
    expect(
      find.byKey(const Key('agenda_active_completed_pill')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'AgendaPage AppBar calendar button opens CalendarViewPage with agendaOnly scope excluding exams',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final today10 = DateTime(now.year, now.month, now.day, 10, 0);
    final controller = await _buildController([
      TaskItem(
        id: 'chaoxing:work:cal:1',
        title: '算法设计与分析作业',
        kind: TaskKind.assignment,
        source: TaskSource.chaoxing,
        status: TaskStatus.pending,
        courseName: '算法设计与分析',
        deadline: today10,
        updatedAt: now,
      ),
      TaskItem(
        id: 'local:exam:cal:2',
        title: '期末考试不应出现在待办周历',
        kind: TaskKind.exam,
        source: TaskSource.manual,
        status: TaskStatus.pending,
        courseName: '高等数学',
        deadline: today10,
        updatedAt: now,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: AgendaPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    final calBtn = find.byKey(const Key('agenda_appbar_calendar'));
    expect(calBtn, findsOneWidget);
    expect(find.byTooltip('待办周表 / 月历'), findsOneWidget);

    await tester.tap(calBtn);
    await tester.pumpAndSettle();

    final calPageFinder = find.byType(CalendarViewPage);
    expect(calPageFinder, findsOneWidget);
    final calPage = tester.widget<CalendarViewPage>(calPageFinder);
    expect(calPage.scope, CalendarViewScope.agendaOnly);
    expect(find.text('待办周历'), findsOneWidget);
    expect(find.text('算法设计与分析作业'), findsOneWidget);
    expect(find.text('期末考试不应出现在待办周历'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
