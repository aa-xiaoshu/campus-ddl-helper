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
import 'package:campus_ddl/ui/widgets/add_task_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemDb extends LocalDatabase {
  final Map<String, String> _prefs = {};
  final List<TaskItem> savedTasks = [];

  @override
  Future<List<CourseItem>> getAllCourses() async => const [];

  @override
  Future<List<TaskItem>> getAllTasks() async => List.of(savedTasks);

  @override
  Future<void> saveTask(TaskItem task) async {
    savedTasks.removeWhere((t) => t.id == task.id);
    savedTasks.add(task);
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 2026-12-25 是周五，下周二是 2026-12-29
  final fridayDec25 = DateTime(2026, 12, 25, 13, 10);
  // 2026-12-28 是周一，下周五是 2027-01-08
  final mondayDec28 = DateTime(2026, 12, 28, 10, 0);

  const bubble1 =
      '同学们，今天最后一次作业，看完下面这个新闻后，自己选择话题，完成一篇完整的议论文，字数至少 250 词以上(一般来说，reason 至少要有两个，构成两个主体段。关于 rebuttal paragraph，建议如果是写 should or should not 那种规定性 claim 的同学都写，如果是写描述性 claim 的同学可以根据实际情况考虑写不写都可以)。';
  const bubble2 = '周二晚上8点前要交到教学秘书胡彬艳学姐的邮箱。';

  group('WeChat 多气泡与聊天时间戳解析修复', () {
    test('真实微信群《英语写作课(38)》3条气泡合并为1条作业，且截止时间为周二20:00而非12月25日或今天', () {
      const wechatChat = '''
12月25日 下午1:06
郭天骥
$bubble1
$bubble2
助教胡彬艳
大家好，请把最后一次作业按时发送到我的邮箱。
''';

      final drafts = ChineseNoticeParser.parseMultiLineText(
        wechatChat,
        now: fridayDec25,
      );

      expect(drafts, hasLength(1));
      final d = drafts.first;
      expect(d.kind, TaskKind.assignment);
      expect(d.deadline, DateTime(2026, 12, 29, 20, 0));
      expect(d.note, contains('邮箱'));
    });

    test('仅粘贴第一条气泡（含“今天最后一次作业”但无截止时间）时，不臆造今天23:59，deadline 必须为 null', () {
      final drafts = ChineseNoticeParser.parseMultiLineText(
        bubble1,
        now: fridayDec25,
      );

      expect(drafts, hasLength(1));
      expect(drafts.first.kind, TaskKind.assignment);
      expect(drafts.first.deadline, isNull);

      // 带微信时间戳头部 + 仅第一条气泡同样不能误把聊天时间或“今天”当截止时间
      const bubble1WithHeader = '''
12月25日 下午1:06
郭天骥
$bubble1
''';
      final draftsWithHeader = ChineseNoticeParser.parseMultiLineText(
        bubble1WithHeader,
        now: fridayDec25,
      );
      expect(draftsWithHeader, hasLength(1));
      expect(draftsWithHeader.first.deadline, isNull);
    });

    test('忽略“今天布置的/今天的/昨天讲的”与各类微信时间戳头，优先提取带截止意图的子句', () {
      final drafts1 = ChineseNoticeParser.parseMultiLineText(
        '今天布置的实验报告，下周五22:00前提交',
        now: mondayDec28,
      );
      expect(drafts1, hasLength(1));
      expect(drafts1.first.deadline, DateTime(2027, 1, 8, 22, 0));

      const withYesterdayHeader = '''
昨天 20:15
张老师
今天上课讲的第三章习题，本周四晚上9点前上传学习通。
''';
      final drafts2 = ChineseNoticeParser.parseMultiLineText(
        withYesterdayHeader,
        now: mondayDec28,
      );
      expect(drafts2, hasLength(1));
      expect(drafts2.first.deadline, DateTime(2026, 12, 31, 21, 0));

      const withFullDateHeader = '''
2026年12月25日 13:06
李老师
昨天布置的课程论文，请于1月10日23:59前发到助教邮箱。
''';
      final drafts3 = ChineseNoticeParser.parseMultiLineText(
        withFullDateHeader,
        now: fridayDec25,
      );
      expect(drafts3, hasLength(1));
      expect(drafts3.first.deadline, DateTime(2027, 1, 10, 23, 59));

      // 仅含非截止语境“今天的作业 / 昨天讲的”且无截止日期 -> null
      expect(
        ChineseNoticeParser.extractDateTime('请大家认真完成今天的作业，参考昨天讲的课件。', mondayDec28),
        isNull,
      );
    });

    test('回归：今晚24点前交实验报告仍解析为今天23:59', () {
      final drafts = ChineseNoticeParser.parseMultiLineText(
        '今晚24点前交实验报告',
        now: mondayDec28,
      );
      expect(drafts, hasLength(1));
      expect(drafts.first.deadline, DateTime(2026, 12, 28, 23, 59));
    });
  });

  group('AddTaskSheet Tab 2 粘贴并解析与追加下一条工作流', () {
    const remindersChannel =
        MethodChannel('io.github.aaxiaoshu.campus_ddl/reminders');
    const homeWidgetChannel = MethodChannel('home_widget');

    setUp(() {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(homeWidgetChannel, (_) async => true);
      messenger.setMockMethodCallHandler(remindersChannel, (call) async {
        if (call.method == 'syncReminders') return 0;
        return true;
      });
    });

    tearDown(() {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(homeWidgetChannel, null);
      messenger.setMockMethodCallHandler(remindersChannel, null);
    });

    testWidgets(
      '不自动读取剪贴板；依次点击「粘贴并解析」和「+ 追加下一条」合并两条分开发送的微信消息并识别第二条的截止时间',
      (WidgetTester tester) async {
        // 验证 360dp 窄屏无溢出
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var clipboardReadCount = 0;
        var currentClipboard = bubble1;

        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') {
            clipboardReadCount++;
            return <String, dynamic>{'text': currentClipboard};
          }
          return null;
        });

        final db = _MemDb();
        final controller = AppController(
          database: db,
          sessionStore: _MemSessionStore(),
        );
        await controller.initialize();

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: AddTaskSheet(
                controller: controller,
                initialTabIndex: 1,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 打开页面绝对不能自动读取剪贴板
        expect(clipboardReadCount, 0);
        expect(find.text('粘贴并解析'), findsOneWidget);
        expect(find.text('+ 追加下一条'), findsOneWidget);

        // 第一步：点击「粘贴并解析」，读入气泡 1（无截止时间）
        await tester.tap(find.text('粘贴并解析'));
        await tester.pumpAndSettle();

        expect(clipboardReadCount, 1);
        expect(find.text('本地规则解析完成，共 1 条'), findsOneWidget);
        expect(find.text('未识别到时间'), findsOneWidget);

        // 第二步：模拟用户复制气泡 2，再点「+ 追加下一条」
        currentClipboard = bubble2;
        await tester.tap(find.text('+ 追加下一条'));
        await tester.pumpAndSettle();

        expect(clipboardReadCount, 2);
        expect(find.text('本地规则解析完成，共 1 条'), findsOneWidget);
        expect(find.text('未识别到时间'), findsNothing);

        // 计算气泡 2（周二晚上8点）相对于当前日期的预期格式化时间
        final expectedDue = ChineseNoticeParser.extractDateTime(
          bubble2,
          DateTime.now(),
        )!;
        final expectedDueText =
            '${expectedDue.year}-${expectedDue.month.toString().padLeft(2, '0')}-${expectedDue.day.toString().padLeft(2, '0')} '
            '${expectedDue.hour.toString().padLeft(2, '0')}:${expectedDue.minute.toString().padLeft(2, '0')}';
        expect(find.text(expectedDueText), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
