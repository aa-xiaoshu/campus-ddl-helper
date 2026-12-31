import 'package:campus_ddl/core/models/audit_log_entry.dart';
import 'package:campus_ddl/core/models/course_file.dart';
import 'package:campus_ddl/core/models/course_item.dart';
import 'package:campus_ddl/core/models/grade_item.dart';
import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/core/theme.dart';
import 'package:campus_ddl/data/app_controller.dart';
import 'package:campus_ddl/data/local_database.dart';
import 'package:campus_ddl/data/secure_session_store.dart';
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

  group('ExamWeekPage undo support on 360dp', () {
    testWidgets(
      'card menu 标记已考完 marks done, shows AppBar & toast 撤销, tapping AppBar 撤销 restores pending',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final now = DateTime.now();
        final controller = await _createController(
          tasks: [
            TaskItem(
              id: 'local:exam_done_test',
              title: '高等数学期末考试',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.pending,
              deadline: now.add(const Duration(days: 2, hours: 3)),
              location: '江安一教A座302',
              seatNumber: '15号',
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

        // 初始无撤销记录，AppBar 不显示撤销按钮，待考卡片不直接裸露「已考完」按钮
        expect(find.byKey(const Key('exam_week_appbar_undo')), findsNothing);
        expect(find.text('已考完'), findsNothing);
        expect(controller.visibleExamTasks.single.status.isDone, isFalse);

        // 通过卡片 ⋯ 菜单点击「标记已考完」
        await tester.tap(
          find.byKey(const Key('exam_card_more_local:exam_done_test')),
        );
        await tester.pumpAndSettle();
        expect(find.text('标记已考完'), findsOneWidget);
        await tester.tap(find.text('标记已考完'));
        await tester.pumpAndSettle();

        expect(controller.visibleExamTasks.single.status.isDone, isTrue);
        // 卡片上不再裸露独立「恢复待考」按钮，需通过 ⋯ 菜单操作
        expect(find.widgetWithText(TextButton, '恢复待考'), findsNothing);
        // AppBar 和底部 Toast 均展示「撤销」
        expect(find.byKey(const Key('exam_week_appbar_undo')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.text('撤销'),
          ),
          findsOneWidget,
        );

        // 验证 ⋯ 菜单中提供「恢复待考」选项，点击后可关闭或恢复；此处验证 AppBar 撤销恢复待考
        await tester.tap(
          find.byKey(const Key('exam_card_more_local:exam_done_test')),
        );
        await tester.pumpAndSettle();
        expect(find.text('恢复待考'), findsOneWidget);
        // 关闭菜单后点击 AppBar「撤销」恢复待考
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('exam_week_appbar_undo')));
        await tester.pumpAndSettle();

        expect(controller.visibleExamTasks.single.status.isDone, isFalse);
        expect(find.byKey(const Key('exam_week_appbar_undo')), findsNothing);
        expect(find.text('已考完'), findsNothing);

        // 再通过 ⋯ 菜单标记已考完后，通过 ⋯ 菜单的「恢复待考」也能恢复待考
        await tester.tap(
          find.byKey(const Key('exam_card_more_local:exam_done_test')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('标记已考完'));
        await tester.pumpAndSettle();
        expect(controller.visibleExamTasks.single.status.isDone, isTrue);

        await tester.tap(
          find.byKey(const Key('exam_card_more_local:exam_done_test')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('恢复待考'));
        await tester.pumpAndSettle();
        expect(controller.visibleExamTasks.single.status.isDone, isFalse);

        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'changing review progress 0% -> 50% and tapping 撤销 restores 0%',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final now = DateTime.now();
        final controller = await _createController(
          tasks: [
            TaskItem(
              id: 'local:exam_prog_test',
              title: '数据结构期末',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.pending,
              deadline: now.add(const Duration(days: 3)),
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

        expect(controller.examReviewProgressFor('local:exam_prog_test'), 0);

        await tester.tap(find.widgetWithText(ChoiceChip, '50%'));
        await tester.pumpAndSettle();
        expect(controller.examReviewProgressFor('local:exam_prog_test'), 50);

        // 通过 Toast 右侧「撤销」按钮恢复为 0%
        final toastUndo = find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('撤销'),
        );
        expect(toastUndo, findsOneWidget);
        await tester.tap(toastUndo);
        await tester.pumpAndSettle();

        expect(controller.examReviewProgressFor('local:exam_prog_test'), 0);
        expect(find.byKey(const Key('exam_week_appbar_undo')), findsNothing);

        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'card menu 隐藏此考试 hides exam, shows 已隐藏(1), tapping 撤销 restores it',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final now = DateTime.now();
        final controller = await _createController(
          tasks: [
            TaskItem(
              id: 'chaoxing:exam:1:99',
              title: '大学物理机考',
              kind: TaskKind.exam,
              source: TaskSource.chaoxing,
              status: TaskStatus.pending,
              deadline: now.add(const Duration(days: 4)),
              location: '综合楼C座104',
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

        expect(find.text('大学物理机考'), findsOneWidget);

        // 打开卡片更多菜单：非本地考试展示「标记已考完」与「隐藏此考试」
        await tester.tap(find.byTooltip('更多操作'));
        await tester.pumpAndSettle();
        expect(find.text('标记已考完'), findsOneWidget);
        expect(find.text('隐藏此考试'), findsOneWidget);
        expect(find.text('编辑考试'), findsNothing);
        expect(find.text('删除此考试'), findsNothing);

        await tester.tap(find.text('隐藏此考试'));
        await tester.pumpAndSettle();

        expect(controller.visibleExamTasks, isEmpty);
        expect(controller.hiddenTasks.length, 1);
        expect(find.text('已隐藏(1)'), findsOneWidget);
        expect(find.byKey(const Key('exam_week_appbar_undo')), findsOneWidget);

        // 点击 AppBar 撤销恢复显示
        await tester.tap(find.byKey(const Key('exam_week_appbar_undo')));
        await tester.pumpAndSettle();

        expect(controller.visibleExamTasks.length, 1);
        expect(controller.visibleExamTasks.single.title, '大学物理机考');
        expect(find.text('大学物理机考'), findsOneWidget);
        expect(find.text('已隐藏(1)'), findsNothing);

        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'card menu 删除此考试 deletes local exam and 撤销 restores it cleanly with progress',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final now = DateTime.now();
        final controller = await _createController(
          tasks: [
            TaskItem(
              id: 'local:exam_del_test',
              title: '概率论与数理统计期末',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.pending,
              courseName: '概率论',
              deadline: now.add(const Duration(days: 6)),
              location: '江安一教B座201',
              seatNumber: '22号',
              note: '带计算器',
              updatedAt: now,
            ),
          ],
        );
        await controller.setExamReviewProgress('local:exam_del_test', 75);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: ExamWeekPage(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('概率论与数理统计期末'), findsOneWidget);

        // 打开卡片更多菜单 -> 删除此考试
        await tester.tap(find.byTooltip('更多操作'));
        await tester.pumpAndSettle();
        expect(find.text('编辑考试'), findsOneWidget);
        expect(find.text('隐藏此考试'), findsOneWidget);
        expect(find.text('删除此考试'), findsOneWidget);

        await tester.tap(find.text('删除此考试'));
        await tester.pumpAndSettle();

        expect(controller.visibleExamTasks, isEmpty);
        expect(find.text('概率论与数理统计期末'), findsNothing);

        // 点 AppBar 撤销恢复本地考试与进度
        await tester.tap(find.byKey(const Key('exam_week_appbar_undo')));
        await tester.pumpAndSettle();

        expect(controller.visibleExamTasks.length, 1);
        final restored = controller.visibleExamTasks.single;
        expect(restored.title, '概率论与数理统计期末');
        expect(restored.courseName, '概率论');
        expect(restored.location, '江安一教B座201');
        expect(restored.seatNumber, '22号');
        expect(restored.note, '带计算器');
        expect(controller.examReviewProgressFor(restored.id), 75);

        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'removing attachment and editing local exam are both undoable in LIFO order',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final now = DateTime.now();
        final controller = await _createController(
          tasks: [
            TaskItem(
              id: 'local:exam_edit_att',
              title: '计算机网络期末',
              kind: TaskKind.exam,
              source: TaskSource.manual,
              status: TaskStatus.pending,
              deadline: now.add(const Duration(days: 5)),
              location: '江安一教D座105',
              attachmentPath: '/tmp/net_review.pdf',
              attachmentName: '计网重点总结.pdf',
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

        // 第 1 步：移除资料
        expect(find.text('计网重点总结.pdf'), findsOneWidget);
        await tester.tap(find.byTooltip('移除资料'));
        await tester.pumpAndSettle();
        expect(controller.visibleExamTasks.single.hasAttachment, isFalse);

        // 第 2 步：编辑考试名称
        await tester.tap(find.byTooltip('更多操作'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('编辑考试'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, '考试名称'),
          '计算机网络（闭卷）',
        );
        await tester.tap(find.text('保存修改'));
        await tester.pumpAndSettle();
        expect(controller.visibleExamTasks.single.title, '计算机网络（闭卷）');

        // 撤销第 2 步 -> 恢复原名称
        await tester.tap(find.byKey(const Key('exam_week_appbar_undo')));
        await tester.pumpAndSettle();
        expect(controller.visibleExamTasks.single.title, '计算机网络期末');
        // 仍有第 1 步待撤销
        expect(find.byKey(const Key('exam_week_appbar_undo')), findsOneWidget);

        // 撤销第 1 步 -> 恢复附件
        await tester.tap(find.byKey(const Key('exam_week_appbar_undo')));
        await tester.pumpAndSettle();
        expect(controller.visibleExamTasks.single.hasAttachment, isTrue);
        expect(
          controller.visibleExamTasks.single.attachmentName,
          '计网重点总结.pdf',
        );
        expect(find.byKey(const Key('exam_week_appbar_undo')), findsNothing);

        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
