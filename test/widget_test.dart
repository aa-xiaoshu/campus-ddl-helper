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
import 'package:campus_ddl/ui/pages/ai_settings_page.dart';
import 'package:campus_ddl/ui/pages/courses_page.dart';
import 'package:campus_ddl/ui/pages/grades_page.dart';
import 'package:campus_ddl/ui/widgets/add_task_sheet.dart';
import 'package:campus_ddl/ui/widgets/task_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryDatabase extends LocalDatabase {
  _InMemoryDatabase({
    List<CourseItem>? courses,
    List<TaskItem>? tasks,
    List<GradeItem>? grades,
  })  : _courses = List<CourseItem>.from(courses ?? const []),
        _tasks = List<TaskItem>.from(tasks ?? const []),
        _grades = List<GradeItem>.from(grades ?? const []);

  final List<CourseItem> _courses;
  final List<TaskItem> _tasks;
  final List<GradeItem> _grades;
  final Map<String, String> _prefs = {};

  @override
  Future<List<CourseItem>> getAllCourses() async => List.of(_courses);

  @override
  Future<void> updateCourse(CourseItem course) async {
    _courses.removeWhere((c) => c.id == course.id);
    _courses.add(course);
  }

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
  Future<List<GradeItem>> getAllGrades() async => List.of(_grades);

  @override
  Future<void> saveGrade(GradeItem grade) async {
    _grades.removeWhere((g) => g.taskId == grade.taskId);
    _grades.add(grade);
  }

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

Future<AppController> _buildTestController({
  List<CourseItem>? courses,
  List<TaskItem>? tasks,
  List<GradeItem>? grades,
}) async {
  final controller = AppController(
    database: _InMemoryDatabase(
      courses: courses,
      tasks: tasks,
      grades: grades,
    ),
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
  });

  testWidgets(
      'TaskCard renders exam badge, source pill, location/seat, edit tap, and hide menu',
      (WidgetTester tester) async {
    var hidden = false;
    var edited = false;
    var openedAttachment = false;
    final now = DateTime(2026, 12, 29, 12, 0);
    final task = TaskItem(
      id: 'local:exam_1',
      title: '数学分析-1 期末考试',
      kind: TaskKind.exam,
      source: TaskSource.ocrImport,
      status: TaskStatus.pending,
      courseName: '数学分析-1',
      deadline: DateTime(2026, 12, 30, 8, 30),
      location: '江安一教A座302',
      seatNumber: '18号',
      attachmentPath: '/data/user/0/app/files/attachments/exp3.pdf',
      attachmentName: '实验三要求.pdf',
      updatedAt: now,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: TaskCard(
            task: task,
            now: now,
            onHide: () => hidden = true,
            onTogglePin: () {},
            onToggleDone: () {},
            onEditLocal: () => edited = true,
            onOpenAttachment: () => openedAttachment = true,
          ),
        ),
      ),
    );

    expect(find.text('数学分析-1 期末考试'), findsOneWidget);
    expect(find.text('考试'), findsOneWidget);
    expect(find.text('识图'), findsOneWidget);
    expect(find.text('江安一教A座302'), findsOneWidget);
    expect(find.text('座位 18号'), findsOneWidget);
    expect(find.text('实验三要求.pdf'), findsOneWidget);

    await tester.tap(find.text('实验三要求.pdf'));
    await tester.pumpAndSettle();
    expect(openedAttachment, isTrue);

    // 点击本地卡片主体 -> 触发编辑回调
    await tester.tap(find.text('数学分析-1 期末考试'));
    await tester.pumpAndSettle();
    expect(edited, isTrue);

    // 点右侧菜单 -> 不展示此条
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不展示此条'));
    await tester.pumpAndSettle();
    expect(hidden, isTrue);
  });

  testWidgets(
      'AgendaPage renders on compact 360dp width without overflow, unclipped chips, search & platform filters',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final controller = await _buildTestController(
      tasks: [
        TaskItem(
          id: 'chaoxing:work:1:101',
          title: '计算机网络实验三报告',
          kind: TaskKind.assignment,
          source: TaskSource.chaoxing,
          status: TaskStatus.pending,
          courseName: '计算机网络',
          deadline: now.add(const Duration(hours: 10)),
          updatedAt: now,
        ),
        TaskItem(
          id: 'local:exam_2',
          title: '线性代数期末考试',
          kind: TaskKind.exam,
          source: TaskSource.manual,
          status: TaskStatus.pending,
          courseName: '线性代数',
          deadline: now.add(const Duration(days: 2)),
          location: '江安综合楼B座204',
          seatNumber: '12号',
          updatedAt: now,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: AgendaPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('待完成'), findsOneWidget);
    expect(find.text('24h 紧急'), findsOneWidget);
    expect(find.text('近期考试'), findsOneWidget);

    // 验证首枚「作业」FilterChip 左侧留白 >= 16，绝不贴边裁切
    final assignmentChipRect =
        tester.getRect(find.widgetWithText(FilterChip, '作业'));
    expect(assignmentChipRect.left, greaterThanOrEqualTo(16.0));

    // 来源筛选：只看学习通
    await tester.tap(find.widgetWithText(ChoiceChip, '学习通'));
    await tester.pumpAndSettle();
    expect(find.text('计算机网络实验三报告'), findsOneWidget);
    expect(find.text('线性代数期末考试'), findsNothing);

    // 切回全部来源 + 打开搜索条按地点搜索
    await tester.tap(find.widgetWithText(ChoiceChip, '全部来源'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('搜索待办'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '综合楼B座');
    await tester.pumpAndSettle();
    expect(find.text('线性代数期末考试'), findsOneWidget);
    expect(find.text('计算机网络实验三报告'), findsNothing);

    // 点击本地任务弹出编辑弹窗
    await tester.tap(find.text('线性代数期末考试'));
    await tester.pumpAndSettle();
    expect(find.text('编辑本地待办'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'GradesPage renders on compact 360dp width with score tiers, search, and collapsible long teacher comment',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    const longComment =
        '第一部分推导严谨、公式书写规范；第二部分边界条件分析完整，但在实验误差讨论环节还可以补充不同采样频率下的对比曲线，并在结论处增加与理论值的相对误差表格说明，整体表现优秀，继续保持。';

    final controller = await _buildTestController(
      grades: [
        GradeItem(
          taskId: 'chaoxing:work:1:201',
          courseId: 'chaoxing:1:1',
          courseName: '大学物理',
          title: '光学干涉实验报告',
          statusLabel: '已完成',
          score: 92,
          fullScore: 100,
          teacherComment: longComment,
          cachedAt: now,
        ),
        GradeItem(
          taskId: 'chaoxing:work:1:202',
          courseId: 'chaoxing:1:1',
          courseName: '大学物理',
          title: '电磁学课后习题五',
          statusLabel: '已完成',
          score: 78,
          fullScore: 100,
          cachedAt: now,
        ),
        GradeItem(
          taskId: 'chaoxing:work:2:203',
          courseId: 'chaoxing:2:2',
          courseName: '数据结构',
          title: '图算法上机实验',
          statusLabel: '待批阅',
          cachedAt: now,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: GradesPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('优秀'), findsOneWidget);
    expect(find.text('良好'), findsOneWidget);
    expect(find.text('待批阅'), findsAtLeastNWidgets(1));

    // 长教师批语默认折叠，点击展开全部 -> 显示收起
    expect(find.text('展开全部'), findsOneWidget);
    await tester.tap(find.text('展开全部'));
    await tester.pumpAndSettle();
    expect(find.text('收起'), findsOneWidget);

    // 搜索过滤
    await tester.tap(find.byTooltip('搜索作业或批语'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '图算法');
    await tester.pumpAndSettle();
    expect(find.text('图算法上机实验'), findsOneWidget);
    expect(find.text('光学干涉实验报告'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CoursesPage renders summary and colored platform pills on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = await _buildTestController(
      courses: const [
        CourseItem(
          id: 'chaoxing:1:1',
          platform: 'chaoxing',
          courseId: '1',
          clazzId: '1',
          cpi: '10',
          name: '操作系统原理',
          teacher: '张老师',
          completedTasks: 8,
          totalTasks: 10,
          trackingMode: CourseTrackingMode.full,
        ),
        CourseItem(
          id: 'yuketang:2:2',
          platform: 'yuketang',
          courseId: '2',
          clazzId: '2',
          cpi: 'changjiang.yuketang.cn',
          name: '数字逻辑设计',
          teacher: '李老师',
          trackingMode: CourseTrackingMode.ddlOnly,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: CoursesPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('共 2 门 · 完整追踪 1 门'), findsOneWidget);
    expect(find.text('学习通'), findsOneWidget);
    expect(find.text('雨课堂'), findsOneWidget);
    expect(find.text('完整追踪'), findsOneWidget);
    expect(find.text('仅看 DDL'), findsOneWidget);
  });

  testWidgets('AddTaskSheet OCR tab lets user tweak raw text and reparse cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = await _buildTestController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: AddTaskSheet(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    // 切到「识图建卡」页签
    await tester.tap(find.text('识图建卡'));
    await tester.pumpAndSettle();

    expect(find.text('重新解析文本'), findsOneWidget);
    expect(find.text('免费 AI 看图'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField),
      '《概率论与数理统计》期末考试 2027-01-09 09:00-11:00 江安一教B座201 座位22号',
    );
    await tester.tap(find.text('重新解析文本'));
    await tester.pumpAndSettle();

    expect(find.text('2027-01-09 09:00'), findsOneWidget);
    expect(find.text('江安一教B座201'), findsOneWidget);
    expect(find.text('座 22号'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AiSettingsPage renders free API guide cleanly on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = await _buildTestController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: AiSettingsPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AI 整理与识图引擎'), findsOneWidget);
    expect(find.text('3 步免费获取 Key 教程'), findsOneWidget);
    expect(find.text('打开智谱官网免费领 Key'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
