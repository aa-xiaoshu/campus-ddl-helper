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
import 'package:campus_ddl/services/offline_ocr_service.dart';
import 'package:campus_ddl/ui/widgets/add_task_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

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
  Future<String?> readCloudAiKey() async => 'test-free-api-key';
}

class _FakeMultiImagePicker extends ImagePicker {
  _FakeMultiImagePicker(this.batches, {this.throwUnimplementedOnMulti = false});

  final List<List<String>> batches;
  final bool throwUnimplementedOnMulti;
  int _callIdx = 0;

  @override
  Future<List<XFile>> pickMultiImage({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) async {
    if (throwUnimplementedOnMulti) {
      throw UnimplementedError('pickMultiImage not implemented');
    }
    if (_callIdx >= batches.length) return const [];
    final paths = batches[_callIdx++];
    return paths.map((p) => XFile(p)).toList();
  }

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    if (_callIdx >= batches.length || batches[_callIdx].isEmpty) return null;
    final path = batches[_callIdx++].first;
    return XFile(path);
  }
}

class _MapOfflineOcr extends OfflineOcrService {
  _MapOfflineOcr(this.rowsByPath);

  final Map<String, List<String>> rowsByPath;
  final List<String> recognizedPaths = [];

  @override
  Future<OfflineOcrResult> recognizeImageFile(
    String filePath, {
    TaskKind? defaultKind,
  }) async {
    recognizedPaths.add(filePath);
    final rows = rowsByPath[filePath] ?? const <String>[];
    final drafts = ChineseNoticeParser.parseMultiLineText(
      rows.join('\n'),
      defaultKind: defaultKind,
    );
    return OfflineOcrResult(rawRows: rows, drafts: drafts);
  }
}

class _BatchSpyCloudAi extends CloudAiService {
  _BatchSpyCloudAi(this.draftsByPath)
      : super(batchImageDelay: Duration.zero, fallbackDelay: Duration.zero);

  final Map<String, List<ParsedTaskDraft>> draftsByPath;
  final List<String> calledImagePaths = [];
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
    calledImagePaths.add(imagePath);
    return draftsByPath[imagePath] ?? const [];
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
    return const [];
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

  test('CloudAiService.extractFromImages processes sequentially, reports progress, and deduplicates overlapping drafts',
      () async {
    final spy = _BatchSpyCloudAi({
      '/tmp/img1.jpg': [
        ParsedTaskDraft(
          title: '高等代数期末考试',
          kind: TaskKind.exam,
          courseName: '高等代数',
          deadline: DateTime(2027, 1, 8, 14, 30),
        ),
        ParsedTaskDraft(
          title: '操作系统实验三',
          kind: TaskKind.assignment,
          deadline: DateTime(2027, 1, 10, 23, 59),
        ),
      ],
      '/tmp/img2.jpg': [
        // 与第一张重复的条目，但补全了考场与座位
        ParsedTaskDraft(
          title: '高等代数 期末考试',
          kind: TaskKind.exam,
          courseName: '高等代数',
          deadline: DateTime(2027, 1, 8, 14, 30),
          location: '江安一教A座302',
          seatNumber: '18号',
        ),
        ParsedTaskDraft(
          title: '计算机网络实验四',
          kind: TaskKind.assignment,
          deadline: DateTime(2027, 1, 12, 22, 0),
        ),
      ],
    });

    final progressLogs = <String>[];
    final drafts = await spy.extractFromImages(
      config: const CloudAiConfig(presetId: 'zhipu_free'),
      apiKey: 'fake-key',
      imagePaths: const ['/tmp/img1.jpg', '/tmp/img2.jpg'],
      onProgress: progressLogs.add,
    );

    expect(spy.calledImagePaths, ['/tmp/img1.jpg', '/tmp/img2.jpg']);
    expect(progressLogs, contains('正在云端识别第 1/2 张…'));
    expect(progressLogs, contains('正在云端识别第 2/2 张…'));
    expect(drafts.length, 3);
    expect(drafts[0].title, '高等代数期末考试');
    expect(drafts[0].location, '江安一教A座302');
    expect(drafts[0].seatNumber, '18号');
    expect(drafts[1].title, '操作系统实验三');
    expect(drafts[2].title, '计算机网络实验四');
  });

  testWidgets(
      'Multi-photo gallery pick runs offline OCR on all images, supports append & remove, zero cloud auto-calls, and zero overflow on 360dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = _MemDb();
    final spyAi = _BatchSpyCloudAi({
      '/tmp/p1.jpg': [
        ParsedTaskDraft(
          title: '数学分析期末考试',
          kind: TaskKind.exam,
          deadline: DateTime(2027, 1, 8, 9, 0),
          location: '江安一教A座302',
        ),
      ],
      '/tmp/p2.jpg': [
        // 重复项 + 新增项
        ParsedTaskDraft(
          title: '数学分析期末考试',
          kind: TaskKind.exam,
          deadline: DateTime(2027, 1, 8, 9, 0),
        ),
        ParsedTaskDraft(
          title: '离散数学实验二',
          kind: TaskKind.assignment,
          deadline: DateTime(2027, 1, 11, 23, 59),
        ),
      ],
    });
    final controller = AppController(
      database: db,
      sessionStore: _MemSessionStore(),
      cloudAiService: spyAi,
    );
    await controller.initialize();

    final fakePicker = _FakeMultiImagePicker([
      ['/tmp/p1.jpg', '/tmp/p2.jpg'],
      ['/tmp/p3.jpg'],
    ]);
    final fakeOcr = _MapOfflineOcr({
      '/tmp/p1.jpg': ['《数学分析》期末考试 2027-01-08 09:00 江安一教A座302'],
      '/tmp/p2.jpg': ['《离散数学》实验二报告 2027-01-11 23:59 截止'],
      '/tmp/p3.jpg': ['《大学物理》光学实验报告 2027-01-15 18:00 截止'],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: AddTaskSheet(
            controller: controller,
            initialTabIndex: 2,
            ocrService: fakeOcr,
            imagePicker: fakePicker,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1) 从相册一次选 2 张图：全部本地离线 OCR，绝不自动调云端
    await tester.tap(find.text('从相册选截图'));
    await tester.pumpAndSettle();

    expect(fakeOcr.recognizedPaths, ['/tmp/p1.jpg', '/tmp/p2.jpg']);
    expect(spyAi.calledImagePaths, isEmpty);
    expect(spyAi.textCalls, 0);
    expect(find.text('已选 2 张截图'), findsOneWidget);
    expect(find.text('2027-01-08 09:00'), findsOneWidget);
    expect(find.text('2027-01-11 23:59'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2) 点击「+ 追加」再加 1 张图，只对新图做离线 OCR，总数变为 3 张
    await tester.tap(find.text('+ 追加'));
    await tester.pumpAndSettle();

    expect(
      fakeOcr.recognizedPaths,
      ['/tmp/p1.jpg', '/tmp/p2.jpg', '/tmp/p3.jpg'],
    );
    expect(find.text('已选 3 张截图'), findsOneWidget);
    final ocrScrollable = find.descendant(
      of: find.byType(ListView).last,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('2027-01-15 18:00'),
      150,
      scrollable: ocrScrollable.first,
    );
    expect(find.text('2027-01-15 18:00'), findsOneWidget);
    expect(spyAi.calledImagePaths, isEmpty);

    // 滚回顶部后移除第 3 张图，回到 2 张截图
    await tester.scrollUntilVisible(
      find.text('已选 3 张截图'),
      -150,
      scrollable: ocrScrollable.first,
    );
    await tester.tap(find.bySemanticsLabel('移除第 3 张截图'));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 张截图'), findsOneWidget);
    expect(find.text('2027-01-15 18:00'), findsNothing);

    // 4) 手动点「云端识别」：弹出单次批量确认窗，写明张数与域名
    await tester.tap(find.text('云端识别'));
    await tester.pumpAndSettle();
    expect(find.text('将内容发给云端模型？'), findsOneWidget);
    expect(find.textContaining('2 张图片及识别文字'), findsOneWidget);
    expect(find.textContaining('open.bigmodel.cn'), findsOneWidget);

    await tester.tap(find.text('仅发送本次'));
    await tester.pumpAndSettle();

    expect(spyAi.calledImagePaths, ['/tmp/p1.jpg', '/tmp/p2.jpg']);
    expect(find.textContaining('AI 批量视觉整理完成（2 张'), findsOneWidget);
    expect(find.text('数学分析期末考试'), findsOneWidget);
    expect(find.text('离散数学实验二'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Gallery picker falls back to pickImage when pickMultiImage throws UnimplementedError',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = AppController(
      database: _MemDb(),
      sessionStore: _MemSessionStore(),
      cloudAiService: _BatchSpyCloudAi(const {}),
    );
    await controller.initialize();

    final fallbackPicker = _FakeMultiImagePicker(
      [
        ['/tmp/fallback_only.jpg'],
      ],
      throwUnimplementedOnMulti: true,
    );
    final fakeOcr = _MapOfflineOcr({
      '/tmp/fallback_only.jpg': ['《计算机网络》实验一 2027-01-09 20:00 截止'],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: AddTaskSheet(
            controller: controller,
            initialTabIndex: 2,
            ocrService: fakeOcr,
            imagePicker: fallbackPicker,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('从相册选截图'));
    await tester.pumpAndSettle();

    expect(fakeOcr.recognizedPaths, ['/tmp/fallback_only.jpg']);
    expect(find.text('已选 1 张截图'), findsOneWidget);
    expect(find.text('2027-01-09 20:00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'AddTaskSheet runs local offline OCR on initialSharedImagePaths from multi-photo share without calling cloud AI',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final spyAi = _BatchSpyCloudAi(const {});
    final controller = AppController(
      database: _MemDb(),
      sessionStore: _MemSessionStore(),
      cloudAiService: spyAi,
    );
    await controller.initialize();

    final fakeOcr = _MapOfflineOcr({
      '/cache/shared_inbox/s1.jpg': ['《高等数学》作业一 2027-01-05 22:00 截止'],
      '/cache/shared_inbox/s2.jpg': ['《线性代数》作业二 2027-01-06 22:00 截止'],
      '/cache/shared_inbox/s3.jpg': ['《概率论》期末考试 2027-01-10 09:00 江安一教B座201'],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: AddTaskSheet(
            controller: controller,
            initialTabIndex: 2,
            initialSharedImagePaths: const [
              '/cache/shared_inbox/s1.jpg',
              '/cache/shared_inbox/s2.jpg',
              '/cache/shared_inbox/s3.jpg',
            ],
            ocrService: fakeOcr,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(fakeOcr.recognizedPaths, [
      '/cache/shared_inbox/s1.jpg',
      '/cache/shared_inbox/s2.jpg',
      '/cache/shared_inbox/s3.jpg',
    ]);
    expect(spyAi.calledImagePaths, isEmpty);
    expect(spyAi.textCalls, 0);
    expect(find.text('已选 3 张截图'), findsOneWidget);
    expect(find.text('2027-01-05 22:00'), findsOneWidget);
    expect(find.text('2027-01-06 22:00'), findsOneWidget);
    final ocrScrollable = find.descendant(
      of: find.byType(ListView).last,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('2027-01-10 09:00'),
      150,
      scrollable: ocrScrollable.first,
    );
    expect(find.text('2027-01-10 09:00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
