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
import 'package:campus_ddl/services/exam_week_helper.dart';
import 'package:campus_ddl/services/offline_ocr_service.dart';
import 'package:campus_ddl/ui/widgets/add_task_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

class _MemDb extends LocalDatabase {
  final Map<String, String> _prefs = {'chaoxing_grade_parser_ver': '2'};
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

class _FakePicker extends ImagePicker {
  _FakePicker(this.paths);

  final List<String> paths;

  @override
  Future<List<XFile>> pickMultiImage({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) async {
    return paths.map((p) => XFile(p)).toList();
  }
}

class _FakeOfflineOcr extends OfflineOcrService {
  _FakeOfflineOcr(this.rowsByPath);

  final Map<String, List<String>> rowsByPath;

  @override
  Future<OfflineOcrResult> recognizeImageFile(
    String filePath, {
    TaskKind? defaultKind,
  }) async {
    final rows = rowsByPath[filePath] ?? const <String>[];
    final drafts = ChineseNoticeParser.parseMultiLineText(
      rows.join('\n'),
      defaultKind: defaultKind,
    );
    return OfflineOcrResult(rawRows: rows, drafts: drafts);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const remindersChannel =
      MethodChannel('io.github.aaxiaoshu.campus_ddl/reminders');
  const homeWidgetChannel = MethodChannel('home_widget');

  setUpAll(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(homeWidgetChannel, (_) async => true);
    messenger.setMockMethodCallHandler(remindersChannel, (call) async {
      if (call.method == 'syncReminders') return 0;
      return true;
    });
  });

  group('CloudAiService 模糊重叠去重与字段择优合并', () {
    test('合并跨截图标题变体（军事理论 / 军事理论期末考试 / (900004020-10) 军事理论），保留最完整考场与座位', () {
      final t = DateTime(2027, 1, 5, 14, 0);
      final drafts = [
        ParsedTaskDraft(
          title: '(900004020-10) 军事理论',
          kind: TaskKind.exam,
          deadline: t,
          location: '综合楼B座B303',
        ),
        ParsedTaskDraft(
          title: '军事理论期末考试',
          kind: TaskKind.exam,
          courseName: '军事理论',
          deadline: t,
          location: '江安综合楼B座B303',
          seatNumber: '中16',
        ),
        ParsedTaskDraft(
          title: '軍事理論',
          kind: TaskKind.exam,
          deadline: t,
          seatNumber: '16',
          note: '携带学生证',
        ),
      ];

      final merged = CloudAiService.deduplicateDrafts(drafts);
      expect(merged, hasLength(1));
      final item = merged.first;
      expect(item.title, isNot(contains('900004020-10')));
      expect(item.deadline, t);
      expect(item.courseName, '军事理论');
      expect(item.location, '江安综合楼B座B303');
      expect(item.seatNumber, '中16');
      expect(item.note, '携带学生证');
    });

    test('合并含课序号与教学标签的标题（[01] / (02) / （双语） / -1 / _01）', () {
      final t = DateTime(2027, 1, 6, 9, 0);
      final drafts = [
        ParsedTaskDraft(
          title: '高等代数（双语）-1',
          kind: TaskKind.exam,
          deadline: t,
          location: '一教A座302',
        ),
        ParsedTaskDraft(
          title: '高等代数[01]',
          kind: TaskKind.exam,
          deadline: t,
          location: '江安一教A座302',
        ),
        ParsedTaskDraft(
          title: '高等代数_01(02)',
          kind: TaskKind.exam,
          deadline: t,
          seatNumber: '22号',
        ),
      ];

      final merged = CloudAiService.deduplicateDrafts(drafts);
      expect(merged, hasLength(1));
      expect(merged.first.location, '江安一教A座302');
      expect(merged.first.seatNumber, '22号');
    });

    test('合并边缘裁切丢失日期且考场较短的残缺行与完整行，保留非空时间与完整考场', () {
      final t = DateTime(2027, 1, 5, 14, 0);
      final drafts = [
        const ParsedTaskDraft(
          title: '军事理论',
          kind: TaskKind.exam,
          deadline: null,
          location: '综合楼B303',
        ),
        ParsedTaskDraft(
          title: '军事理论期末考试',
          kind: TaskKind.exam,
          deadline: t,
          location: '江安综合楼B303',
          seatNumber: '中16',
        ),
      ];

      final merged = CloudAiService.deduplicateDrafts(drafts);
      expect(merged, hasLength(1));
      expect(merged.first.deadline, t);
      expect(merged.first.location, '江安综合楼B303');
      expect(merged.first.seatNumber, '中16');

      // 反向顺序（完整行在前、残缺无时间行在后）同样合并
      final reversed = CloudAiService.deduplicateDrafts(drafts.reversed.toList());
      expect(reversed, hasLength(1));
      expect(reversed.first.deadline, t);
      expect(reversed.first.location, '江安综合楼B303');
      expect(reversed.first.seatNumber, '中16');
    });

    test('合并同时段单字 OCR 误读（高等代数-I vs 高等代数-1、高等代数I vs 高等代数1、大学英语听说 vs 大学英语视听说）及 <=15 分钟误差', () {
      final t1 = DateTime(2027, 1, 7, 14, 0);
      final t2 = DateTime(2027, 1, 8, 9, 0);
      final drafts = [
        ParsedTaskDraft(
          title: '高等代数-I',
          kind: TaskKind.exam,
          deadline: t1,
          location: '一教B101',
        ),
        ParsedTaskDraft(
          title: '高等代数-1',
          kind: TaskKind.exam,
          deadline: t1.add(const Duration(minutes: 5)),
          seatNumber: '08',
        ),
        ParsedTaskDraft(
          title: '高等代数1',
          kind: TaskKind.exam,
          deadline: t1,
        ),
        ParsedTaskDraft(
          title: '大学英语听说',
          kind: TaskKind.exam,
          deadline: t2,
        ),
        ParsedTaskDraft(
          title: '大学英语视听说',
          kind: TaskKind.exam,
          deadline: t2.add(const Duration(minutes: 10)),
          location: '江安综C204',
        ),
      ];

      final merged = CloudAiService.deduplicateDrafts(drafts);
      expect(merged, hasLength(2));
      expect(merged[0].location, '一教B101');
      expect(merged[0].seatNumber, '08');
      expect(merged[1].title, '大学英语视听说');
      expect(merged[1].location, '江安综C204');
    });

    test('同时间同考场且座位一致时，能合并截图边缘被截断的课名残片并保留完整课名', () {
      final t = DateTime(2027, 1, 5, 14, 0);
      final drafts = [
        ParsedTaskDraft(
          title: '事理论',
          kind: TaskKind.exam,
          deadline: t,
          location: '0江安综合楼B座B303',
          seatNumber: '中16',
        ),
        ParsedTaskDraft(
          title: '军事理论',
          kind: TaskKind.exam,
          deadline: t,
          location: '江安综合楼B座B303',
          seatNumber: '中16',
        ),
      ];

      final merged = CloudAiService.deduplicateDrafts(drafts);
      expect(merged, hasLength(1));
      expect(merged.first.title, '军事理论');
      expect(merged.first.location, '江安综合楼B座B303');
    });
  });

  group('关键负向守卫：严禁误合并真实考试冲突或不同任务', () {
    test('同一时间、不同考场、不同学科的两门真实冲突考试必须保留为 2 条', () {
      final t = DateTime(2027, 1, 5, 14, 0);
      final drafts = [
        ParsedTaskDraft(
          title: '高等代数',
          kind: TaskKind.exam,
          deadline: t,
          location: '一教B101',
        ),
        ParsedTaskDraft(
          title: '大学英语',
          kind: TaskKind.exam,
          deadline: t,
          location: '综B205',
        ),
      ];

      final merged = CloudAiService.deduplicateDrafts(drafts);
      expect(merged, hasLength(2));
      expect(merged.map((d) => d.title), ['高等代数', '大学英语']);
    });

    test('同一时间、无考场的近似学科（高等数学 vs 高等代数）不误合并', () {
      final t = DateTime(2027, 1, 5, 14, 0);
      final drafts = [
        ParsedTaskDraft(title: '高等数学', kind: TaskKind.exam, deadline: t),
        ParsedTaskDraft(title: '高等代数', kind: TaskKind.exam, deadline: t),
      ];

      final merged = CloudAiService.deduplicateDrafts(drafts);
      expect(merged, hasLength(2));
    });

    test('双方都有完全不同考场且标题非核心相等时保守不合并', () {
      final t = DateTime(2027, 1, 5, 14, 0);
      final drafts = [
        ParsedTaskDraft(
          title: '大学英语听说',
          kind: TaskKind.exam,
          deadline: t,
          location: '一教B101',
        ),
        ParsedTaskDraft(
          title: '大学英语视听说',
          kind: TaskKind.exam,
          deadline: t,
          location: '综B205',
        ),
      ];

      final merged = CloudAiService.deduplicateDrafts(drafts);
      expect(merged, hasLength(2));
    });

    test('泛化标题「期末考试」分属不同课程或不同考场时不误合并', () {
      final t = DateTime(2027, 1, 5, 14, 0);
      final drafts = [
        ParsedTaskDraft(
          title: '期末考试',
          kind: TaskKind.exam,
          courseName: '高等代数',
          deadline: t,
          location: '一教B101',
        ),
        ParsedTaskDraft(
          title: '期末考试',
          kind: TaskKind.exam,
          courseName: '大学英语',
          deadline: t,
          location: '综B205',
        ),
      ];

      final merged = CloudAiService.deduplicateDrafts(drafts);
      expect(merged, hasLength(2));
    });

    test('同课程不同场次（时间差 > 15 分钟）与同截止不同序号作业不误合并', () {
      final drafts = [
        ParsedTaskDraft(
          title: '大学英语',
          kind: TaskKind.exam,
          deadline: DateTime(2027, 1, 5, 9, 0),
        ),
        ParsedTaskDraft(
          title: '大学英语',
          kind: TaskKind.exam,
          deadline: DateTime(2027, 1, 5, 14, 0),
        ),
        ParsedTaskDraft(
          title: '操作系统实验三',
          kind: TaskKind.assignment,
          courseName: '操作系统',
          deadline: DateTime(2027, 1, 10, 23, 59),
        ),
        ParsedTaskDraft(
          title: '操作系统实验四',
          kind: TaskKind.assignment,
          courseName: '操作系统',
          deadline: DateTime(2027, 1, 10, 23, 59),
        ),
      ];

      final merged = CloudAiService.deduplicateDrafts(drafts);
      expect(merged, hasLength(4));
    });

    test('期中考试与缺日期的期末考试不误合并', () {
      final drafts = [
        ParsedTaskDraft(
          title: '高等代数期中考试',
          kind: TaskKind.exam,
          deadline: DateTime(2026, 11, 10, 9, 0),
        ),
        const ParsedTaskDraft(
          title: '高等代数期末考试',
          kind: TaskKind.exam,
          deadline: null,
        ),
      ];

      final merged = CloudAiService.deduplicateDrafts(drafts);
      expect(merged, hasLength(2));
    });
  });

  group('AppController.importDrafts 分批导入重叠截图去重与静默补全', () {
    test('分两批导入重叠截图：零重复、自动补全更完整考场与座位、且不触发误报考试冲突', () async {
      final db = _MemDb();
      final ctrl = AppController(
        database: db,
        sessionStore: _MemSessionStore(),
      );
      await ctrl.initialize();

      // 第一批（截图 1）：包含完整数学分析 + 信息较简的军事理论
      final batch1 = await ctrl.importDrafts(
        [
          ParsedTaskDraft(
            title: '数学分析期末考试',
            kind: TaskKind.exam,
            deadline: DateTime(2027, 1, 4, 8, 30),
            location: '江安一教A座302',
            seatNumber: '左08',
          ),
          ParsedTaskDraft(
            title: '(900004020-10) 军事理论',
            kind: TaskKind.exam,
            deadline: DateTime(2027, 1, 5, 14, 0),
            location: '综合楼B座B303',
          ),
        ],
        source: TaskSource.ocrImport,
      );
      expect(batch1.added, 2);
      expect(batch1.skippedDuplicates, 0);

      // 第二批（截图 2）：与截图 1 重叠的军事理论（含更全考场与座位） + 新考试大学英语
      final batch2 = await ctrl.importDrafts(
        [
          ParsedTaskDraft(
            title: '军事理论期末考试',
            kind: TaskKind.exam,
            courseName: '军事理论',
            deadline: DateTime(2027, 1, 5, 14, 0),
            location: '江安综合楼B座B303',
            seatNumber: '中16',
          ),
          ParsedTaskDraft(
            title: '大学英语',
            kind: TaskKind.exam,
            deadline: DateTime(2027, 1, 6, 9, 0),
            location: '江安一教B座201',
          ),
        ],
        source: TaskSource.ocrImport,
      );
      expect(batch2.added, 1);
      expect(batch2.skippedDuplicates, 1);

      final exams = ctrl.visibleExamTasks;
      expect(exams, hasLength(3));
      expect(ExamWeekHelper.detectConflicts(exams), isEmpty);

      final military = exams.firstWhere((e) => e.title.contains('军事理论'));
      expect(military.title, '军事理论期末考试');
      expect(military.courseName, '军事理论');
      expect(military.location, '江安综合楼B座B303');
      expect(military.seatNumber, '中16');
    });

    test('真实同时间两门不同考试通过 importDrafts 导入后均保留且仍正确检测出冲突', () async {
      final db = _MemDb();
      final ctrl = AppController(
        database: db,
        sessionStore: _MemSessionStore(),
      );
      await ctrl.initialize();

      final t = DateTime(2027, 1, 5, 14, 0);
      final res = await ctrl.importDrafts(
        [
          ParsedTaskDraft(
            title: '高等代数',
            kind: TaskKind.exam,
            deadline: t,
            location: '一教B101',
          ),
          ParsedTaskDraft(
            title: '大学英语',
            kind: TaskKind.exam,
            deadline: t,
            location: '综B205',
          ),
        ],
        source: TaskSource.ocrImport,
      );
      expect(res.added, 2);
      expect(res.skippedDuplicates, 0);
      expect(ctrl.visibleExamTasks, hasLength(2));
      expect(ExamWeekHelper.detectConflicts(ctrl.visibleExamTasks), hasLength(1));
    });
  });

  testWidgets('AddTaskSheet 离线多图 OCR 自动去重重叠考表行，不产生重复草稿卡片',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = _MemDb();
    final ctrl = AppController(
      database: db,
      sessionStore: _MemSessionStore(),
    );
    await ctrl.initialize();

    final fakePicker = _FakePicker(['/tmp/overlap1.jpg', '/tmp/overlap2.jpg']);
    final fakeOcr = _FakeOfflineOcr({
      '/tmp/overlap1.jpg': [
        '《高等数学》期末考试 2027-01-04 08:30 江安一教A座302',
        '《军事理论》 2027-01-05 14:00 综合楼B座B303',
      ],
      '/tmp/overlap2.jpg': [
        '《军事理论》期末考试 2027-01-05 14:00 江安综合楼B座B303 中16',
        '《大学英语》期末考试 2027-01-06 09:00 江安一教B座201',
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: AddTaskSheet(
            controller: ctrl,
            initialTabIndex: 2,
            initialKind: TaskKind.exam,
            ocrService: fakeOcr,
            imagePicker: fakePicker,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('从相册选截图'));
    await tester.pumpAndSettle();

    expect(find.textContaining('共 3 条'), findsOneWidget);
    expect(find.text('2027-01-05 14:00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
