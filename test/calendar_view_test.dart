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
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryDatabase extends LocalDatabase {
  _InMemoryDatabase({List<TaskItem>? tasks})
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
      (MethodCall methodCall) async {
        if (methodCall.method == 'syncReminders') return 0;
        return true;
      },
    );
  });

  testWidgets(
      'CalendarViewPage renders 2027年1月 grid, day selection, filters, month navigation, and Today jump on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final updatedAt = DateTime(2027, 1, 1, 10, 0);
    final controller = await _buildController(
      tasks: [
        TaskItem(
          id: 'local:exam_jan5',
          title: '高等数学期末考试',
          kind: TaskKind.exam,
          source: TaskSource.manual,
          status: TaskStatus.pending,
          courseName: '高等数学',
          deadline: DateTime(2027, 1, 5, 9, 0),
          location: '江安一教A座302',
          seatNumber: '16号',
          updatedAt: updatedAt,
        ),
        TaskItem(
          id: 'chaoxing:work:1:jan8',
          title: '操作系统实验四报告',
          kind: TaskKind.assignment,
          source: TaskSource.chaoxing,
          status: TaskStatus.pending,
          courseName: '操作系统',
          deadline: DateTime(2027, 1, 8, 23, 59),
          updatedAt: updatedAt,
        ),
        TaskItem(
          id: 'local:done_jan8',
          title: '已提交英语作文',
          kind: TaskKind.assignment,
          source: TaskSource.manual,
          status: TaskStatus.completed,
          courseName: '大学英语',
          deadline: DateTime(2027, 1, 8, 18, 0),
          updatedAt: updatedAt,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: CalendarViewPage(
          controller: controller,
          initialDate: DateTime(2027, 1, 5),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('日历视图'), findsOneWidget);
    expect(find.text('2027年1月'), findsOneWidget);
    expect(find.text('本月 1 场考试 · 1 项作业'), findsOneWidget);

    // 验证 7 个周一至周日表头
    for (final w in ['一', '二', '三', '四', '五', '六', '日']) {
      expect(find.text(w), findsOneWidget);
    }

    // 验证 2027-01-05 (周二) 默认选中并展示考试任务
    expect(find.text('1月5日 · 周二 · 共 1 项'), findsOneWidget);
    expect(find.text('高等数学期末考试'), findsOneWidget);
    expect(find.text('操作系统实验四报告'), findsNothing);

    // 点击 1 月 8 日 -> 展示作业任务（默认不含已完成）
    await tester.tap(find.byKey(const ValueKey<String>('calendar_day_2027_1_8')));
    await tester.pumpAndSettle();
    expect(find.text('1月8日 · 周五 · 共 1 项'), findsOneWidget);
    expect(find.text('操作系统实验四报告'), findsOneWidget);
    expect(find.text('已提交英语作文'), findsNothing);

    // 开启「含已完成」-> 已提交任务出现
    await tester.tap(find.widgetWithText(FilterChip, '含已完成'));
    await tester.pumpAndSettle();
    expect(find.text('1月8日 · 周五 · 共 2 项'), findsOneWidget);
    expect(find.text('已提交英语作文'), findsOneWidget);

    // 点击「仅考试」-> 过滤掉作业，1月8日显示空状态，点回1月5日仍见考试
    await tester.tap(find.widgetWithText(ChoiceChip, '仅考试'));
    await tester.pumpAndSettle();
    expect(find.text('操作系统实验四报告'), findsNothing);
    expect(find.text('已提交英语作文'), findsNothing);
    expect(find.text('当天暂无待办或考试安排'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('calendar_day_2027_1_5')));
    await tester.pumpAndSettle();
    expect(find.text('高等数学期末考试'), findsOneWidget);

    // 切换下个月 -> 2027年2月；切换两次上个月 -> 2026年12月
    await tester.tap(find.byTooltip('下个月'));
    await tester.pumpAndSettle();
    expect(find.text('2027年2月'), findsOneWidget);

    await tester.tap(find.byTooltip('上个月'));
    await tester.pumpAndSettle();
    expect(find.text('2027年1月'), findsOneWidget);

    await tester.tap(find.byTooltip('上个月'));
    await tester.pumpAndSettle();
    expect(find.text('2026年12月'), findsOneWidget);

    // 点击「今天」-> 跳转回当前月份与日期
    final now = DateTime.now();
    await tester.tap(find.text('今天'));
    await tester.pumpAndSettle();
    expect(find.text('${now.year}年${now.month}月'), findsOneWidget);
    expect(find.textContaining('${now.month}月${now.day}日 · 周'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AgendaPage 1-tap AppBar button opens CalendarViewPage cleanly on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = await _buildController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: AgendaPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('日历视图'), findsOneWidget);
    await tester.tap(find.byTooltip('日历视图'));
    await tester.pumpAndSettle();

    expect(find.byType(CalendarViewPage), findsOneWidget);
    expect(find.text('日历视图'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
