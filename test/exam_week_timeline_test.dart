import 'package:campus_ddl/core/models/audit_log_entry.dart';
import 'package:campus_ddl/core/models/course_file.dart';
import 'package:campus_ddl/core/models/course_item.dart';
import 'package:campus_ddl/core/models/grade_item.dart';
import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/core/theme.dart';
import 'package:campus_ddl/data/app_controller.dart';
import 'package:campus_ddl/data/local_database.dart';
import 'package:campus_ddl/data/secure_session_store.dart';
import 'package:campus_ddl/ui/pages/calendar_view_page.dart';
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

  group('ExamWeekPage Finals Campaign Hero & Vertical Timeline on 360dp', () {
    testWidgets(
      'renders Next-Exam Hero Card and vertical timeline for 2 upcoming + 1 completed exams without overflow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final now = DateTime.now();
        final nextDeadline = DateTime(
          now.year,
          now.month,
          now.day + 2,
          14,
          0,
        );
        final laterDeadline = DateTime(
          now.year,
          now.month,
          now.day + 5,
          9,
          30,
        );
        final doneDeadline = DateTime(
          now.year,
          now.month,
          now.day - 1,
          10,
          0,
        );

        final controller = await _createController(
          tasks: [
            TaskItem(
              id: 'local:exam_later',
              title: '计算机组成原理期末',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.pending,
              deadline: laterDeadline,
              location: '江安一教D座201',
              seatNumber: '08号',
              updatedAt: now,
            ),
            TaskItem(
              id: 'local:exam_next',
              title: '数据结构与算法期末',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.pending,
              deadline: nextDeadline,
              location: '江安综合楼B座B303',
              seatNumber: '中16',
              updatedAt: now,
            ),
            TaskItem(
              id: 'local:exam_done',
              title: '大学英语四级模拟考',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.completed,
              deadline: doneDeadline,
              location: '江安一教A座101',
              updatedAt: now,
            ),
          ],
        );
        await controller.setExamReviewProgress('local:exam_next', 50);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: ExamWeekPage(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        // 1. 顶部 Hero 卡片展示最近一场待考：标题、下一场考试、统计、考场、座位、复习进度
        final heroFinder = find.byKey(const Key('exam_week_next_hero'));
        expect(heroFinder, findsOneWidget);
        expect(
          find.descendant(of: heroFinder, matching: find.text('下一场考试')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: heroFinder,
            matching: find.text('数据结构与算法期末', findRichText: true),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: heroFinder,
            matching: find.text('待考 2 场 · 已考 1 场'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: heroFinder,
            matching: find.text('江安综合楼B座B303'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: heroFinder, matching: find.text('座位 中16')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: heroFinder, matching: find.text('复习进度 50%')),
          findsOneWidget,
        );

        // 点击 75% 进度芯片后，Hero 卡片进度同步更新
        await tester.tap(find.widgetWithText(ChoiceChip, '75%').first);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: heroFinder, matching: find.text('复习进度 75%')),
          findsOneWidget,
        );
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();

        // 2. 纵向时间轴展示全部日期分组与卡片（待考卡片不展示独立的「已考完」按钮）
        expect(find.widgetWithText(TextButton, '已考完'), findsNothing);
        expect(find.text('数据结构与算法期末'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('计算机组成原理期末'),
          220,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('计算机组成原理期末'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('大学英语四级模拟考'),
          220,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('已考完（1）'), findsOneWidget);
        expect(find.text('大学英语四级模拟考'), findsOneWidget);
        expect(find.byIcon(Icons.check_rounded), findsOneWidget);

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders conflict pair + completed exam cleanly with conflict banner and timeline count badge on 360dp',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final now = DateTime.now();
        final day = DateTime(now.year, now.month, now.day + 3, 14, 0);
        final conflictTime = day.add(const Duration(minutes: 60));

        final controller = await _createController(
          tasks: [
            TaskItem(
              id: 'local:conflict_1',
              title: '高等代数期末',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.pending,
              deadline: day,
              location: '江安综合楼B座B303',
              seatNumber: '中16',
              updatedAt: now,
            ),
            TaskItem(
              id: 'local:conflict_2',
              title: '离散数学期末',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.pending,
              deadline: conflictTime,
              location: '江安一教B座204',
              seatNumber: '09号',
              updatedAt: now,
            ),
            TaskItem(
              id: 'local:done_3',
              title: '形势与政策考查',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.completed,
              deadline: now.subtract(const Duration(days: 2)),
              updatedAt: now,
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: ExamWeekPage(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        final heroFinder = find.byKey(const Key('exam_week_next_hero'));
        expect(heroFinder, findsOneWidget);
        expect(
          find.descendant(
            of: heroFinder,
            matching: find.text('高等代数期末', findRichText: true),
          ),
          findsOneWidget,
        );
        expect(find.text('检测到考试时间冲突，请立即核对教务安排'), findsOneWidget);
        expect(find.text('时间冲突'), findsAtLeastNWidgets(2));
        expect(find.text('2 场'), findsOneWidget);
        expect(find.text('高等代数期末'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('离散数学期末'),
          220,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('离散数学期末'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('形势与政策考查'),
          220,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('形势与政策考查'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'falls back to clean 3-metric summary strip when empty or all exams are completed',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // 场景 A：空列表
        final emptyCtrl = await _createController();
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: ExamWeekPage(controller: emptyCtrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('exam_week_next_hero')), findsNothing);
        expect(find.text('待考场次'), findsOneWidget);
        expect(find.text('距下一场'), findsOneWidget);
        expect(find.text('时间冲突'), findsOneWidget);
        expect(find.text('还没有考试安排'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 场景 B：全部已考完
        final now = DateTime.now();
        final allDoneCtrl = await _createController(
          tasks: [
            TaskItem(
              id: 'local:all_done_1',
              title: '线性代数期末',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.completed,
              deadline: now.subtract(const Duration(days: 1)),
              updatedAt: now,
            ),
          ],
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: ExamWeekPage(controller: allDoneCtrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('exam_week_next_hero')), findsNothing);
        expect(find.text('待考场次'), findsOneWidget);
        expect(find.text('已考完（1）'), findsOneWidget);
        expect(find.text('线性代数期末'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AppBar stays overflow-free at 360dp with undo + hidden + calendar + scan actions and opens Exams-Only Calendar',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final now = DateTime.now();
        final today10 = DateTime(now.year, now.month, now.day, 10, 0);
        final today14 = DateTime(now.year, now.month, now.day, 14, 0);

        final controller = await _createController(
          tasks: [
            TaskItem(
              id: 'local:exam_visible',
              title: '编译原理期末考试',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.pending,
              deadline: today10,
              location: '江安一教C座102',
              seatNumber: '12号',
              updatedAt: now,
            ),
            TaskItem(
              id: 'local:exam_to_hide',
              title: '毛概结课测验',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.pending,
              deadline: today14,
              location: '江安综合楼C座204',
              updatedAt: now,
            ),
            TaskItem(
              id: 'chaoxing:work:non_exam',
              title: '非考试作业不应出现在考试日历',
              kind: TaskKind.assignment,
              source: TaskSource.chaoxing,
              status: TaskStatus.pending,
              deadline: today10,
              updatedAt: now,
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: ExamWeekPage(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        // Hide the second exam so _undoStack.isNotEmpty AND hiddenExamCount > 0 simultaneously
        await tester.scrollUntilVisible(
          find.text('毛概结课测验'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        final moreMenus = find.byTooltip('更多操作');
        await tester.tap(moreMenus.last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('隐藏此考试'));
        await tester.pumpAndSettle();

        // Dismiss toast timer cleanly
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();

        // All 4 AppBar actions are visible simultaneously on 360dp with zero overflow
        final undoFinder = find.byKey(const Key('exam_week_appbar_undo'));
        final hiddenFinder = find.byKey(const Key('exam_week_appbar_hidden'));
        final calFinder = find.byKey(const Key('exam_week_appbar_calendar'));
        final scanFinder = find.text('识图导考表');

        expect(undoFinder, findsOneWidget);
        expect(hiddenFinder, findsOneWidget);
        expect(calFinder, findsOneWidget);
        expect(scanFinder, findsOneWidget);
        expect(tester.getRect(undoFinder).left, greaterThanOrEqualTo(0.0));
        expect(tester.getRect(scanFinder).right, lessThanOrEqualTo(360.0));
        expect(tester.takeException(), isNull);

        // Tap calendar icon -> navigates to CalendarViewPage(scope: examsOnly)
        await tester.tap(calFinder);
        await tester.pumpAndSettle();

        final calPageFinder = find.byType(CalendarViewPage);
        expect(calPageFinder, findsOneWidget);
        final calPage = tester.widget<CalendarViewPage>(calPageFinder);
        expect(calPage.scope, CalendarViewScope.examsOnly);
        expect(find.text('考试周日历'), findsOneWidget);
        expect(find.text('编译原理期末考试'), findsOneWidget);
        expect(find.text('非考试作业不应出现在考试日历'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
