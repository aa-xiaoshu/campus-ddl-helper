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
import 'package:campus_ddl/ui/pages/calendar_view_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryDatabase extends LocalDatabase {
  _InMemoryDatabase({
    List<TaskItem>? tasks,
    Map<String, String>? initialPrefs,
  })  : _tasks = List<TaskItem>.from(tasks ?? const []),
        _prefs = Map<String, String>.from(initialPrefs ?? const {});

  final List<TaskItem> _tasks;
  final Map<String, String> _prefs;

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

Future<AppController> _buildController({
  List<TaskItem>? tasks,
  Map<String, String>? initialPrefs,
}) async {
  final controller = AppController(
    database: _InMemoryDatabase(tasks: tasks, initialPrefs: initialPrefs),
    sessionStore: _InMemorySessionStore(),
  );
  await controller.initialize();
  return controller;
}

DateTime _mondayOf(DateTime dt) {
  final norm = DateTime(dt.year, dt.month, dt.day);
  return DateTime(norm.year, norm.month, norm.day - (norm.weekday - 1));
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
      'examsOnly defaults to paper-craft weekly grid, auto-jumps to upcoming exam week, hides assignments, and opens detail sheet on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 构造距今 2 周后的考试周（确保本周无考试，触发智能跳转到最近一场待考所在周）
    final now = DateTime.now();
    final examWeekMonday = _mondayOf(now).add(const Duration(days: 14));
    final examTuesday = examWeekMonday.add(const Duration(days: 1));
    final examThursday = examWeekMonday.add(const Duration(days: 3));
    final examSunday = examWeekMonday.add(const Duration(days: 6));

    final controller = await _buildController(
      tasks: [
        TaskItem(
          id: 'local:exam_math',
          title: '高等数学期末考试',
          kind: TaskKind.exam,
          source: TaskSource.ocrImport,
          status: TaskStatus.pending,
          courseName: '高等数学',
          deadline: DateTime(
            examTuesday.year,
            examTuesday.month,
            examTuesday.day,
            9,
            0,
          ),
          location: '综合楼B座B303',
          seatNumber: '中16',
          note: '携带计算器与学生证',
          updatedAt: now,
        ),
        TaskItem(
          id: 'local:exam_overlap',
          title: '线性代数机考',
          kind: TaskKind.exam,
          source: TaskSource.manual,
          status: TaskStatus.pending,
          courseName: '线性代数',
          deadline: DateTime(
            examTuesday.year,
            examTuesday.month,
            examTuesday.day,
            10,
            0,
          ),
          location: '一教A201',
          seatNumber: '08号',
          updatedAt: now,
        ),
        TaskItem(
          id: 'local:exam_physics',
          title: '大学物理期末',
          kind: TaskKind.exam,
          source: TaskSource.manual,
          status: TaskStatus.pending,
          courseName: '大学物理',
          deadline: DateTime(
            examThursday.year,
            examThursday.month,
            examThursday.day,
            14,
            30,
          ),
          location: '综合楼C座C105',
          updatedAt: now,
        ),
        TaskItem(
          id: 'chaoxing:work:1:hidden_in_exam',
          title: '操作系统实验四报告',
          kind: TaskKind.assignment,
          source: TaskSource.chaoxing,
          status: TaskStatus.pending,
          courseName: '操作系统',
          deadline: DateTime(
            examSunday.year,
            examSunday.month,
            examSunday.day,
            23,
            59,
          ),
          updatedAt: now,
        ),
      ],
      initialPrefs: const AppearanceConfig(
        examPresetId: 'lavender',
      ).toPrefs(),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: CalendarViewPage(
          controller: controller,
          scope: CalendarViewScope.examsOnly,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('考试周日历'), findsOneWidget);
    expect(find.text('本周 3 场考试'), findsOneWidget);

    // 确认已自动跳转至 2 周后的考试周范围（使用 en-dash 排版）
    expect(
      find.text(
        '${examWeekMonday.month}月${examWeekMonday.day}日 – ${examSunday.month}月${examSunday.day}日',
      ),
      findsOneWidget,
    );

    // 星期列头采用克制单字表头（一 ～ 日）
    for (final w in ['一', '二', '三', '四', '五', '六', '日']) {
      expect(find.text(w), findsOneWidget);
    }

    // 仅展示考试，严格过滤作业
    expect(find.text('高等数学期末考试'), findsOneWidget);
    expect(find.text('线性代数机考'), findsOneWidget);
    expect(find.text('大学物理期末'), findsOneWidget);
    expect(find.text('操作系统实验四报告'), findsNothing);

    // 验证纸感卡片美学：高明度浅底 + 深色墨感正文（非白字饱和霓虹块）
    final mathTitleText = tester.widget<Text>(find.text('高等数学期末考试'));
    expect(mathTitleText.style?.color, AppPalette.inkPrimary);

    // 验证时间冲突的两场周二考试具备珊瑚红左侧警示条（AppPalette.urgencyRed）
    final mathBlock =
        find.byKey(const ValueKey<String>('calendar_block_local:exam_math'));
    final conflictRails = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: mathBlock, matching: find.byType(DecoratedBox)),
        )
        .where((box) {
      final dec = box.decoration;
      return dec is BoxDecoration && dec.color == AppPalette.urgencyRed;
    });
    expect(conflictRails, isNotEmpty);

    // 验证独立考试周预设背景已生效（lavender 色块存在）
    final lavenderBoxes = tester
        .widgetList<ColoredBox>(find.byType(ColoredBox))
        .where((b) => b.color == const Color(0xFFF4F1FC));
    expect(lavenderBoxes, isNotEmpty);

    // 点击「高等数学期末考试」时间块 -> 弹出详情底栏，核对考场座位与备注，并标记已考完
    await tester.ensureVisible(mathBlock);
    await tester.tap(mathBlock);
    await tester.pumpAndSettle();

    expect(find.text('综合楼B座B303 · 座位 中16'), findsOneWidget);
    expect(find.text('携带计算器与学生证'), findsOneWidget);
    expect(find.text('标记已考完'), findsOneWidget);

    await tester.tap(find.byKey(const Key('calendar_detail_toggle_done_btn')));
    await tester.pumpAndSettle();
    expect(find.text('恢复待考'), findsOneWidget);

    // 关闭详情底栏后验证无异常
    Navigator.of(tester.element(find.text('恢复待考'))).pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'agendaOnly shows ONLY assignments/todos, supports week shift, 本周 jump, 5天/7天 toggle, and 含已完成 on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 2027-01-04 是周一，2027-01-10 是周日
    final updatedAt = DateTime(2027, 1, 1, 10, 0);
    final controller = await _buildController(
      tasks: [
        TaskItem(
          id: 'local:exam_hidden',
          title: '高等数学期末考试',
          kind: TaskKind.exam,
          source: TaskSource.manual,
          status: TaskStatus.pending,
          courseName: '高等数学',
          deadline: DateTime(2027, 1, 5, 9, 0),
          location: '江安一教A座302',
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
          id: 'local:todo_overlap_jan8',
          title: '提交组会PPT',
          kind: TaskKind.manual,
          source: TaskSource.manual,
          status: TaskStatus.pending,
          courseName: '科研训练',
          deadline: DateTime(2027, 1, 8, 23, 59),
          updatedAt: updatedAt,
        ),
        TaskItem(
          id: 'local:early_jan6',
          title: '早读打卡任务',
          kind: TaskKind.manual,
          source: TaskSource.manual,
          status: TaskStatus.pending,
          deadline: DateTime(2027, 1, 6, 7, 30),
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
        TaskItem(
          id: 'local:next_week_hw',
          title: '下周算法作业',
          kind: TaskKind.assignment,
          source: TaskSource.yuketang,
          status: TaskStatus.pending,
          courseName: '算法设计',
          deadline: DateTime(2027, 1, 13, 20, 0),
          updatedAt: updatedAt,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: CalendarViewPage(
          controller: controller,
          scope: CalendarViewScope.agendaOnly,
          initialDate: DateTime(2027, 1, 5),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('待办周历'), findsOneWidget);
    expect(find.text('1月4日 – 1月10日'), findsOneWidget);
    expect(find.text('本周 3 项待办'), findsOneWidget);

    // 仅展示作业/手动待办（含早于 08:00 的早读打卡），严格隐藏考试
    expect(find.text('高等数学期末考试'), findsNothing);
    expect(find.text('操作系统实验四报告'), findsOneWidget);
    expect(find.text('提交组会PPT'), findsOneWidget);
    expect(find.text('早读打卡任务'), findsOneWidget);
    expect(find.text('已提交英语作文'), findsNothing);

    // 点击「含已完成」-> 已提交英语作文显现，带柔和删除线与微小勾选图标
    await tester.tap(find.byKey(const Key('calendar_completed_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('本周 4 项待办'), findsOneWidget);
    expect(find.text('已提交英语作文'), findsOneWidget);
    final doneText = tester.widget<Text>(find.text('已提交英语作文'));
    expect(doneText.style?.decoration, TextDecoration.lineThrough);
    expect(doneText.style?.color, AppPalette.inkMuted);

    // 切换 5天 / 7天 视图无溢出
    await tester.tap(find.text('5天'));
    await tester.pumpAndSettle();
    expect(find.text('六'), findsNothing);
    expect(find.text('1月4日 – 1月8日'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('7天'));
    await tester.pumpAndSettle();
    expect(find.text('日'), findsOneWidget);

    // 点击「下一周」-> 切换到 1月11日 – 1月17日 并显示下周算法作业
    await tester.tap(find.byKey(const Key('calendar_next_week_btn')));
    await tester.pumpAndSettle();
    expect(find.text('1月11日 – 1月17日'), findsOneWidget);
    expect(find.text('下周算法作业'), findsOneWidget);

    // 点击「上一周」-> 回到 1月4日 – 1月10日
    await tester.tap(find.byKey(const Key('calendar_prev_week_btn')));
    await tester.pumpAndSettle();
    expect(find.text('1月4日 – 1月10日'), findsOneWidget);

    // 点击「本周」-> 跳回包含当前日期的周，且周标微章切换为「本周」
    final todayMonday = _mondayOf(DateTime.now());
    final todaySunday = todayMonday.add(const Duration(days: 6));
    await tester.tap(find.byKey(const Key('calendar_jump_today_btn')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        '${todayMonday.month}月${todayMonday.day}日 – ${todaySunday.month}月${todaySunday.day}日',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Switching 周表 ↔ 月历 preserves scope separation with zero overflow on 360dp',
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
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: CalendarViewPage(
          controller: controller,
          scope: CalendarViewScope.agendaOnly,
          initialDate: DateTime(2027, 1, 8),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 默认在周表模式
    expect(find.text('操作系统实验四报告'), findsOneWidget);
    expect(find.text('高等数学期末考试'), findsNothing);

    // 切换到「月历」模式
    await tester.tap(find.text('月历'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('2027年1月'), findsOneWidget);
    expect(find.text('本月 1 项待办 · 未完成 1 项'), findsOneWidget);
    expect(find.text('1月8日 · 周五 · 共 1 项'), findsOneWidget);
    expect(find.text('操作系统实验四报告'), findsOneWidget);

    // 点击 1 月 5 日（该日只有考试）-> agendaOnly 下应显示当天无待办
    await tester.tap(find.byKey(const ValueKey<String>('calendar_day_2027_1_5')));
    await tester.pumpAndSettle();
    expect(find.text('当天暂无待办安排'), findsOneWidget);
    expect(find.text('高等数学期末考试'), findsNothing);

    // 切换月历上/下月
    await tester.tap(find.byTooltip('下个月'));
    await tester.pumpAndSettle();
    expect(find.text('2027年2月'), findsOneWidget);

    await tester.tap(find.byTooltip('上个月'));
    await tester.pumpAndSettle();
    expect(find.text('2027年1月'), findsOneWidget);

    // 切回「周表」模式，依然无异常无溢出
    await tester.tap(find.text('周表'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendar_week_headline')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'examsOnly respects explicit initialDate, monthly switch, and 1.25x text scale with zero overflow on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final updatedAt = DateTime(2027, 1, 1, 10, 0);
    final controller = await _buildController(
      tasks: [
        TaskItem(
          id: 'local:exam_a',
          title: '计算机网络原理期末闭卷考试',
          kind: TaskKind.exam,
          source: TaskSource.manual,
          status: TaskStatus.pending,
          courseName: '计算机网络',
          deadline: DateTime(2027, 1, 6, 14, 0),
          location: '综合楼B座B303',
          seatNumber: '中16',
          updatedAt: updatedAt,
        ),
        TaskItem(
          id: 'local:exam_b',
          title: '数据库系统概论期末考试',
          kind: TaskKind.exam,
          source: TaskSource.manual,
          status: TaskStatus.completed,
          courseName: '数据库系统',
          deadline: DateTime(2027, 1, 6, 14, 30),
          location: '一教B204',
          seatNumber: '22号',
          updatedAt: updatedAt,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.25),
          ),
          child: child!,
        ),
        home: CalendarViewPage(
          controller: controller,
          scope: CalendarViewScope.examsOnly,
          initialDate: DateTime(2027, 1, 6),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('1月4日 – 1月10日'), findsOneWidget);
    expect(find.text('本周 2 场考试'), findsOneWidget);

    // 关闭「含已完成」-> 已考完科目隐藏
    await tester.tap(find.byKey(const Key('calendar_completed_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('本周 1 场考试'), findsOneWidget);

    // 切换到月历 -> 正确显示考试周月历总览
    await tester.tap(find.text('月历'));
    await tester.pumpAndSettle();
    expect(find.text('考试周月历总览'), findsOneWidget);
    expect(find.text('本月 1 场考试 · 待考 1 场'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
