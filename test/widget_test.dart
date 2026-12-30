import 'package:campus_ddl/core/models/audit_log_entry.dart';
import 'package:campus_ddl/core/models/course_file.dart';
import 'package:campus_ddl/core/models/course_item.dart';
import 'package:campus_ddl/core/models/grade_item.dart';
import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/core/theme.dart';
import 'package:campus_ddl/data/app_controller.dart';
import 'package:campus_ddl/data/local_database.dart';
import 'package:campus_ddl/data/secure_session_store.dart';
import 'package:campus_ddl/services/chinese_notice_parser.dart';
import 'package:campus_ddl/services/cloud_ai_service.dart';
import 'package:campus_ddl/ui/home_shell.dart';
import 'package:campus_ddl/ui/pages/agenda_page.dart';
import 'package:campus_ddl/ui/pages/ai_settings_page.dart';
import 'package:campus_ddl/ui/pages/appearance_settings_page.dart';
import 'package:campus_ddl/ui/pages/courses_page.dart';
import 'package:campus_ddl/ui/pages/exam_week_page.dart';
import 'package:campus_ddl/ui/pages/feature_guide_page.dart';
import 'package:campus_ddl/ui/pages/grades_page.dart';
import 'package:campus_ddl/ui/pages/reminder_settings_page.dart';
import 'package:campus_ddl/ui/pages/tools_page.dart';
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
  _InMemorySessionStore({this.cloudAiKey});

  String? cloudAiKey;

  @override
  Future<String?> readChaoxingCookie() async => null;

  @override
  Future<String?> readYuketangCookie() async => null;

  @override
  Future<String> readYuketangHost() async => 'changjiang.yuketang.cn';

  @override
  Future<String?> readCloudAiKey() async => cloudAiKey;
}

class _SpyCloudAiService extends CloudAiService {
  int imageCalls = 0;
  int textCalls = 0;

  @override
  Future<List<ParsedTaskDraft>> extractFromImage({
    required CloudAiConfig config,
    required String apiKey,
    required String imagePath,
    String? fallbackOcrText,
    DateTime? now,
    void Function(String status)? onProgress,
  }) async {
    imageCalls++;
    return const [];
  }

  @override
  Future<List<ParsedTaskDraft>> extractFromText({
    required CloudAiConfig config,
    required String apiKey,
    required String text,
    DateTime? now,
    void Function(String status)? onProgress,
  }) async {
    textCalls++;
    return [
      ParsedTaskDraft(
        title: '云端整理结果',
        kind: TaskKind.assignment,
        deadline: DateTime(2027, 1, 8, 23, 59),
      ),
    ];
  }
}

Future<AppController> _buildTestController({
  List<CourseItem>? courses,
  List<TaskItem>? tasks,
  List<GradeItem>? grades,
  String? cloudAiKey,
  CloudAiService? cloudAiService,
}) async {
  final controller = AppController(
    database: _InMemoryDatabase(
      courses: courses,
      tasks: tasks,
      grades: grades,
    ),
    sessionStore: _InMemorySessionStore(cloudAiKey: cloudAiKey),
    cloudAiService: cloudAiService,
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
        switch (methodCall.method) {
          case 'syncReminders':
            return 0;
          case 'getStatus':
            return <String, Object>{
              'notificationsEnabled': true,
              'exactAlarmAllowed': true,
              'ignoringBatteryOptimizations': false,
              'scheduledCount': 2,
              'manufacturer': 'HUAWEI',
              'sdkInt': 33,
            };
          default:
            return true;
        }
      },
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
    expect(find.text('考试周 ›'), findsOneWidget);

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
    expect(find.text('配置云端识别'), findsOneWidget);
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

  testWidgets(
      'AddTaskSheet OCR cloud upload requires explicit consent even when API key is configured',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final spyAi = _SpyCloudAiService();
    final controller = await _buildTestController(
      cloudAiKey: 'test-free-key',
      cloudAiService: spyAi,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: AddTaskSheet(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('识图建卡'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      '明晚8:00交计算机网络实验报告',
    );
    await tester.tap(find.text('重新解析文本'));
    await tester.pumpAndSettle();
    // 本地解析绝不触发云端调用
    expect(spyAi.imageCalls, 0);
    expect(spyAi.textCalls, 0);

    // 点「云端识别」必须弹出确认对话框并显示目标域名，点「取消」产生 0 次云端调用
    await tester.tap(find.text('云端识别'));
    await tester.pumpAndSettle();
    expect(find.text('将内容发给云端模型？'), findsOneWidget);
    expect(find.textContaining('open.bigmodel.cn'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(spyAi.imageCalls, 0);
    expect(spyAi.textCalls, 0);

    // 再次点击并明确点「仅发送本次」后才允许调用云端接口
    await tester.tap(find.text('云端识别'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仅发送本次'));
    await tester.pumpAndSettle();
    expect(spyAi.textCalls, 1);
    expect(find.text('云端整理结果'), findsOneWidget);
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

  testWidgets('ReminderSettingsPage renders schedule toggles and self-check on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = await _buildTestController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: ReminderSettingsPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('定时提醒与自检'), findsOneWidget);
    expect(find.text('开启本地定时提醒'), findsOneWidget);
    // 默认关闭，展开前不展示提前量勾选；手动开启后再展示提前 3 天等选项
    expect(controller.reminderConfig.enabled, isFalse);
    expect(find.text('截止 / 开考前 3 天'), findsNothing);
    await tester.tap(find.text('开启本地定时提醒'));
    await tester.pumpAndSettle();
    expect(controller.reminderConfig.enabled, isTrue);
    expect(find.text('截止 / 开考前 3 天'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('发送一条 5 秒测试提醒（实测弹窗响铃）'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('发送一条 5 秒测试提醒（实测弹窗响铃）'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ExamWeekPage renders conflict banner, review progress, and attachments on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final controller = await _buildTestController(
      tasks: [
        TaskItem(
          id: 'local:exam_a',
          title: '高等代数期末',
          kind: TaskKind.exam,
          source: TaskSource.manual,
          status: TaskStatus.pending,
          deadline: now.add(const Duration(days: 5, hours: 2)),
          location: '江安一教A座302',
          seatNumber: '18号',
          attachmentPath: '/tmp/attachments/gaodai.pdf',
          attachmentName: '高代复习提纲.pdf',
          updatedAt: now,
        ),
        TaskItem(
          id: 'local:exam_b',
          title: '离散数学期末',
          kind: TaskKind.exam,
          source: TaskSource.manual,
          status: TaskStatus.pending,
          deadline: now.add(const Duration(days: 5, hours: 3)),
          location: '江安一教B座101',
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

    expect(find.text('考试周'), findsOneWidget);
    expect(find.text('检测到考试时间冲突，请立即核对教务安排'), findsOneWidget);
    expect(find.text('高代复习提纲.pdf'), findsOneWidget);

    await tester.tap(find.text('50%').first);
    await tester.pumpAndSettle();
    expect(controller.examReviewProgressFor('local:exam_a'), 50);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AddTaskSheet auto-parses shared text from WeChat/QQ on tab 1',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = await _buildTestController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: AddTaskSheet(
            controller: controller,
            initialTabIndex: 1,
            initialSharedText: '《高等代数》期末考试 2027-01-08 14:30 江安一教A座302 座位18号',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2027-01-08 14:30'), findsOneWidget);
    expect(find.text('江安一教A座302'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppearanceSettingsPage lets user switch background preset cleanly on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = await _buildTestController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: AppearanceSettingsPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('外观与背景设置'), findsOneWidget);
    expect(find.text('背景柔光蒙层'), findsOneWidget);
    expect(find.text('卡片不透明度'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.widgetWithText(ChoiceChip, '晴空雾蓝'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.widgetWithText(ChoiceChip, '晴空雾蓝'));
    await tester.pumpAndSettle();
    expect(controller.appearanceConfig.presetId, 'mist_blue');
    expect(tester.takeException(), isNull);
  });

  testWidgets('ToolsPage renders Check Update entry cleanly on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = await _buildTestController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: ToolsPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('检查更新'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('检查更新'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HomeShell exposes Exam Week as a first-class bottom tab cleanly on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = await _buildTestController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomeShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('待办'), findsOneWidget);
    expect(find.text('考试周'), findsWidgets);
    expect(find.text('课程'), findsOneWidget);
    expect(find.text('成绩'), findsOneWidget);
    expect(find.text('工具'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('考试周'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('识图导考表'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FeatureGuidePage renders concisely on 360dp and quick guide banner dismisses cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = await _buildTestController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: AgendaPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('30 秒指南'), findsOneWidget);
    await tester.tap(find.textContaining('30 秒指南'));
    await tester.pumpAndSettle();

    expect(find.byType(FeatureGuidePage), findsOneWidget);
    expect(find.text('30 秒上手指南'), findsOneWidget);
    expect(find.textContaining('导入高校DDL'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('不再显示提示'));
    await tester.pumpAndSettle();
    expect(controller.showQuickGuideBanner, isFalse);
    expect(find.textContaining('30 秒指南'), findsNothing);
  });
}
