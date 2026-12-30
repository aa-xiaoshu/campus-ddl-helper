import 'dart:io';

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
import 'package:campus_ddl/services/document_import_service.dart';
import 'package:campus_ddl/services/offline_ocr_service.dart';
import 'package:campus_ddl/services/share_intake_service.dart';
import 'package:campus_ddl/ui/home_shell.dart';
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
  Future<String?> readCloudAiKey() async => 'key-must-never-auto-upload';
}

class _SpyCloudAi extends CloudAiService {
  int calls = 0;

  @override
  Future<List<ParsedTaskDraft>> extractFromImage({
    required CloudAiConfig config,
    required String apiKey,
    required String imagePath,
    String? fallbackOcrText,
    DateTime? now,
    void Function(String)? onProgress,
  }) async {
    calls++;
    return const [];
  }

  @override
  Future<List<ParsedTaskDraft>> extractFromText({
    required CloudAiConfig config,
    required String apiKey,
    required String text,
    DateTime? now,
    void Function(String)? onProgress,
  }) async {
    calls++;
    return const [];
  }
}

class _FakeOfflineOcr extends OfflineOcrService {
  _FakeOfflineOcr(this.rows);

  final List<String> rows;
  final List<String> recognizedPaths = [];

  @override
  Future<OfflineOcrResult> recognizeImageFile(
    String filePath, {
    TaskKind? defaultKind,
  }) async {
    recognizedPaths.add(filePath);
    final drafts = ChineseNoticeParser.parseMultiLineText(
      rows.join('\n'),
      defaultKind: defaultKind,
    );
    return OfflineOcrResult(rawRows: rows, drafts: drafts);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const attachmentChannel =
      MethodChannel('io.github.aaxiaoshu.campus_ddl/attachments');
  const shareChannel =
      MethodChannel('io.github.aaxiaoshu.campus_ddl/share_intake');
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

  tearDown(() {
    ShareIntakeService.clearListener();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(attachmentChannel, null);
    messenger.setMockMethodCallHandler(shareChannel, null);
  });

  group('DocumentImportService XML & filename parsing', () {
    test('docxXmlToText preserves paragraphs, table rows and decodes XML entities', () {
      const sampleXml = '''
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>2026秋季期末考试安排 &amp; 注意事项</w:t></w:r></w:p>
    <w:tbl>
      <w:tr>
        <w:tc><w:p><w:r><w:t>高等代数</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>2027-01-08 14:30-16:30</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>江安一教A座302</w:t></w:r></w:p></w:tc>
      </w:tr>
      <w:tr>
        <w:tc><w:p><w:r><w:t>军事理论</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>2027-01-05 14:00-15:30</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>江安综合楼B座B303</w:t></w:r></w:p></w:tc>
      </w:tr>
    </w:tbl>
  </w:body>
</w:document>
''';

      final text = DocumentImportService.docxXmlToText(sampleXml);
      expect(text, contains('2026秋季期末考试安排 & 注意事项'));
      expect(text, contains('高等代数 2027-01-08 14:30-16:30 江安一教A座302'));
      expect(text, contains('军事理论 2027-01-05 14:00-15:30 江安综合楼B座B303'));

      final drafts = DocumentImportService.buildDrafts(
        rawText: text,
        fileName: '期末考试安排.docx',
        now: DateTime(2026, 12, 30),
      );
      expect(drafts.length, 2);
      expect(drafts[0].title, '高等代数');
      expect(drafts[0].kind, TaskKind.exam);
      expect(drafts[0].location, '江安一教A座302');
      expect(drafts[1].title, '军事理论');
      expect(drafts[1].location, '江安综合楼B座B303');
    });

    test('titleFromFileName cleans extension, timestamp prefix and copy suffix', () {
      expect(
        DocumentImportService.titleFromFileName('1798630000123_操作系统实验三(1).docx'),
        '操作系统实验三',
      );
      expect(
        DocumentImportService.titleFromFileName('期末复习大纲.pdf'),
        '期末复习大纲',
      );
    });
  });

  group('DocumentImportService.extract end-to-end', () {
    test('extracts .docx locally via MethodChannel without network', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(attachmentChannel, (call) async {
        if (call.method == 'extractDocxXml') {
          return '<w:document><w:body><w:p><w:r><w:t>操作系统实验三报告请于2027年1月10日23:59前提交PDF版本</w:t></w:r></w:p></w:body></w:document>';
        }
        return null;
      });

      final service = DocumentImportService();
      final res = await service.extract(
        path: '/app/attachments/exp3.docx',
        name: '操作系统实验三.docx',
        now: DateTime(2026, 12, 30),
      );

      expect(res.kind, ImportDocKind.docx);
      expect(res.warning, isNull);
      expect(res.drafts.length, 1);
      expect(res.drafts.first.deadline, DateTime(2027, 1, 10, 23, 59));
    });

    test('extracts .pdf pages via PdfRenderer + offline OCR and notes truncation', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(attachmentChannel, (call) async {
        if (call.method == 'renderPdfPages') {
          return {
            'pages': ['/cache/pdf_p1.jpg', '/cache/pdf_p2.jpg'],
            'pageCount': 6,
          };
        }
        return null;
      });

      final service = DocumentImportService(
        ocrPage: (img) async {
          if (img.endsWith('p1.jpg')) {
            return ['《计算机网络》实验报告 2027-01-12 22:00 截止'];
          }
          return ['提交PDF格式至学习通'];
        },
      );

      final res = await service.extract(
        path: '/app/attachments/net_lab.pdf',
        name: '计网实验指导书.pdf',
        now: DateTime(2026, 12, 30),
      );

      expect(res.kind, ImportDocKind.pdf);
      expect(res.pdfTruncated, isTrue);
      expect(res.firstPageImage, '/cache/pdf_p1.jpg');
      expect(res.drafts.length, 1);
      expect(res.drafts.first.deadline, DateTime(2027, 1, 12, 22, 0));
    });

    test('handles encrypted PDF and legacy .doc gracefully with filename fallback', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(attachmentChannel, (call) async {
        if (call.method == 'renderPdfPages') {
          throw PlatformException(code: 'PDF_ENCRYPTED', message: '该 PDF 已加密');
        }
        return null;
      });

      final service = DocumentImportService();
      final pdfRes = await service.extract(
        path: '/app/attachments/secret.pdf',
        name: '期末保密样卷.pdf',
      );
      expect(pdfRes.usedFallbackTitle, isTrue);
      expect(pdfRes.warning, contains('已加密'));
      expect(pdfRes.drafts.first.title, '期末保密样卷');

      final docRes = await service.extract(
        path: '/app/attachments/old.doc',
        name: '数据结构作业1.doc',
      );
      expect(docRes.usedFallbackTitle, isTrue);
      expect(docRes.warning, contains('.doc'));
      expect(docRes.drafts.first.title, '数据结构作业1');
    });
  });

  test('IncomingSharePayload.fromMap parses document payload cleanly', () {
    final p = IncomingSharePayload.fromMap({
      'type': 'document',
      'path': '/data/user/0/app/files/attachments/1798_lab3.docx',
      'name': '实验三要求.docx',
      'source': 'view',
    });
    expect(p, isNotNull);
    expect(p!.type, IncomingShareType.document);
    expect(p.documentPath, '/data/user/0/app/files/attachments/1798_lab3.docx');
    expect(p.documentName, '实验三要求.docx');
    expect(p.source, 'view');
  });

  testWidgets(
      'HomeShell routes shared .docx from WeChat/QQ to local extraction, attaches original file and makes 0 cloud calls',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      if (call.method == 'getInitialShare') {
        return {
          'type': 'document',
          'path': '/data/user/0/app/files/attachments/1798_exam.docx',
          'name': '期末考试通知.docx',
          'source': 'view',
        };
      }
      return null;
    });
    messenger.setMockMethodCallHandler(attachmentChannel, (call) async {
      if (call.method == 'extractDocxXml') {
        return '<w:document><w:body><w:p><w:r><w:t>《离散数学》期末考试 2027-01-12 14:30 江安综合楼C座104</w:t></w:r></w:p></w:body></w:document>';
      }
      return null;
    });

    final db = _MemDb();
    final spyAi = _SpyCloudAi();
    final controller = AppController(
      database: db,
      sessionStore: _MemSessionStore(),
      cloudAiService: spyAi,
    );
    await controller.initialize();

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomeShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('期末考试通知.docx'), findsOneWidget);
    expect(find.text('2027-01-12 14:30'), findsOneWidget);
    expect(spyAi.calls, 0);

    // 点击导入并验证原 .docx 附件被自动挂载到新建的待办卡片上
    final importBtn = find.textContaining('一键导入选中的 1 条卡片（含附件）');
    final ocrListScrollable = find.descendant(
      of: find.byType(ListView).last,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      importBtn,
      200,
      scrollable: ocrListScrollable.first,
    );
    await tester.tap(importBtn);
    await tester.pumpAndSettle();
    // 让 showAppToast 的 2.55s 自动隐藏定时器自然结束
    await tester.pump(const Duration(seconds: 3));

    expect(db.savedTasks.length, 1);
    expect(
      db.savedTasks.first.attachmentPath,
      '/data/user/0/app/files/attachments/1798_exam.docx',
    );
    expect(db.savedTasks.first.attachmentName, '期末考试通知.docx');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Opening a shared .pdf via HomeShell still lets user switch to Tab 2 (粘贴文字) and Tab 1 (手动新建) while keeping the .pdf attached',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const pdfPath = '/data/user/0/app/files/attachments/1798_lab3.pdf';
    const pdfName = '实验三要求.pdf';
    final deletedPaths = <String>[];

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      if (call.method == 'getInitialShare') {
        return {
          'type': 'document',
          'path': pdfPath,
          'name': pdfName,
          'source': 'view',
        };
      }
      return null;
    });
    messenger.setMockMethodCallHandler(attachmentChannel, (call) async {
      if (call.method == 'renderPdfPages') {
        return {'pages': const <String>[], 'pageCount': 1};
      }
      if (call.method == 'deletePrivateFile') {
        final p = (call.arguments as Map?)?['path']?.toString();
        if (p != null) deletedPaths.add(p);
        return true;
      }
      return null;
    });

    // 1) 打开 PDF 后自由切到「粘贴文字」页签解析微信群通知，并附带原 PDF 导入
    final dbPaste = _MemDb();
    final ctrlPaste = AppController(
      database: dbPaste,
      sessionStore: _MemSessionStore(),
      cloudAiService: _SpyCloudAi(),
    );
    await ctrlPaste.initialize();

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomeShell(controller: ctrlPaste),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('已带入文件：$pdfName'), findsOneWidget);

    // 切换到 Tab 2「粘贴文字」
    await tester.tap(find.text('粘贴文字'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已带入文件：$pdfName'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '周二晚上8点前交实验三报告');
    await tester.tap(find.text('本地规则解析'));
    await tester.pumpAndSettle();

    final pasteImportBtn = find.text('导入选中的 1 条待办（含附件）');
    final pasteScrollable = find.descendant(
      of: find.byType(ListView).last,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      pasteImportBtn,
      200,
      scrollable: pasteScrollable.first,
    );
    await tester.tap(pasteImportBtn);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));

    expect(dbPaste.savedTasks.length, 1);
    expect(dbPaste.savedTasks.first.source, TaskSource.textParse);
    expect(dbPaste.savedTasks.first.deadline, isNotNull);
    expect(dbPaste.savedTasks.first.deadline!.hour, 20);
    expect(dbPaste.savedTasks.first.deadline!.minute, 0);
    expect(dbPaste.savedTasks.first.attachmentPath, pdfPath);
    expect(dbPaste.savedTasks.first.attachmentName, pdfName);
    expect(deletedPaths, isEmpty);
    expect(tester.takeException(), isNull);

    // 2) 打开 PDF 后自由切到「手动新建」页签，标题已按文件名预填且原 PDF 已附带
    final dbManual = _MemDb();
    final ctrlManual = AppController(
      database: dbManual,
      sessionStore: _MemSessionStore(),
      cloudAiService: _SpyCloudAi(),
    );
    await ctrlManual.initialize();

    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('manual-pdf-flow'),
        theme: buildAppTheme(),
        home: HomeShell(controller: ctrlManual),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('手动新建'));
    await tester.pumpAndSettle();

    expect(find.text('已带入文件：$pdfName（任意页签保存均附带）'), findsOneWidget);
    expect(find.text('实验三要求'), findsOneWidget);
    expect(find.text('将附带已带入文件：$pdfName'), findsOneWidget);

    // 切换「不附带」/「附带」开关正常工作
    await tester.tap(find.text('不附带'));
    await tester.pumpAndSettle();
    expect(find.text('已暂停附带：$pdfName'), findsOneWidget);
    expect(find.text('保存到看板'), findsOneWidget);
    await tester.tap(find.text('附带'));
    await tester.pumpAndSettle();
    expect(find.text('已带入文件：$pdfName（任意页签保存均附带）'), findsOneWidget);

    final saveBtn = find.text('保存到看板（含附件）');
    final manualScrollable = find.descendant(
      of: find.byType(ListView).last,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      saveBtn,
      200,
      scrollable: manualScrollable.first,
    );
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    expect(dbManual.savedTasks.length, 1);
    expect(dbManual.savedTasks.first.title, '实验三要求');
    expect(dbManual.savedTasks.first.attachmentPath, pdfPath);
    expect(dbManual.savedTasks.first.attachmentName, pdfName);
    expect(deletedPaths, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Picking a screenshot for OCR on Tab 3 preserves an already-attached .pdf document',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const pdfPath = '/data/user/0/app/files/attachments/1798_guide.pdf';
    const pdfName = '计网实验指导书.pdf';
    final deletedPaths = <String>[];

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(attachmentChannel, (call) async {
      if (call.method == 'renderPdfPages') {
        return {'pages': const <String>[], 'pageCount': 1};
      }
      if (call.method == 'deletePrivateFile') {
        final p = (call.arguments as Map?)?['path']?.toString();
        if (p != null) deletedPaths.add(p);
        return true;
      }
      return null;
    });

    final db = _MemDb();
    final controller = AppController(
      database: db,
      sessionStore: _MemSessionStore(),
      cloudAiService: _SpyCloudAi(),
    );
    await controller.initialize();

    final fakeOcr = _FakeOfflineOcr(
      ['《计算机网络》实验三报告 2027-01-15 23:59 截止'],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: AddTaskSheet(
            controller: controller,
            initialTabIndex: 2,
            initialSharedDocumentPath: pdfPath,
            initialSharedDocumentName: pdfName,
            ocrService: fakeOcr,
            imagePickerOverride: (_) async => '/tmp/teacher_notice.jpg',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('已带入文件：$pdfName'), findsOneWidget);

    // 在 Tab 3 继续从相册选截图识图，不能清除已带入的 PDF
    await tester.tap(find.text('从相册选截图'));
    await tester.pumpAndSettle();

    expect(fakeOcr.recognizedPaths, ['/tmp/teacher_notice.jpg']);
    expect(deletedPaths, isEmpty);
    expect(find.textContaining('已带入文件：$pdfName'), findsOneWidget);
    expect(find.text('2027-01-15 23:59'), findsOneWidget);

    final importBtn = find.text('一键导入选中的 1 条卡片（含附件）');
    final ocrScrollable = find.descendant(
      of: find.byType(ListView).last,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      importBtn,
      200,
      scrollable: ocrScrollable.first,
    );
    await tester.tap(importBtn);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));

    expect(db.savedTasks.length, 1);
    expect(db.savedTasks.first.source, TaskSource.ocrImport);
    expect(db.savedTasks.first.deadline, DateTime(2027, 1, 15, 23, 59));
    expect(db.savedTasks.first.attachmentPath, pdfPath);
    expect(db.savedTasks.first.attachmentName, pdfName);
    expect(deletedPaths, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Opening a shared .pdf via HomeShell lets user attach it directly to an existing synced task without creating a duplicate task',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const pdfPath = '/data/user/0/app/files/attachments/1798_review.pdf';
    const pdfName = '计网实验补充要求.pdf';
    final deletedPaths = <String>[];

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      if (call.method == 'getInitialShare') {
        return {
          'type': 'document',
          'path': pdfPath,
          'name': pdfName,
          'source': 'view',
        };
      }
      return null;
    });
    messenger.setMockMethodCallHandler(attachmentChannel, (call) async {
      if (call.method == 'renderPdfPages') {
        return {'pages': const <String>[], 'pageCount': 1};
      }
      if (call.method == 'deletePrivateFile') {
        final p = (call.arguments as Map?)?['path']?.toString();
        if (p != null) deletedPaths.add(p);
        return true;
      }
      return null;
    });

    final now = DateTime.now();
    final db = _MemDb();
    db.savedTasks.addAll([
      TaskItem(
        id: 'chaoxing:work:101:202',
        title: '计算机网络实验三报告',
        kind: TaskKind.assignment,
        source: TaskSource.chaoxing,
        status: TaskStatus.pending,
        courseName: '计算机网络',
        deadline: now.add(const Duration(days: 2)),
        updatedAt: now,
      ),
      TaskItem(
        id: 'local:exam_1',
        title: '线性代数期末考试',
        kind: TaskKind.exam,
        source: TaskSource.manual,
        status: TaskStatus.pending,
        courseName: '线性代数',
        deadline: now.add(const Duration(days: 5)),
        attachmentPath: '/old/existing.pdf',
        attachmentName: '旧提纲.pdf',
        updatedAt: now,
      ),
    ]);

    final controller = AppController(
      database: db,
      sessionStore: _MemSessionStore(),
      cloudAiService: _SpyCloudAi(),
    );
    await controller.initialize();

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomeShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('已带入文件：$pdfName'), findsOneWidget);
    expect(find.text('挂到已有'), findsOneWidget);

    await tester.tap(find.text('挂到已有'));
    await tester.pumpAndSettle();

    expect(find.text('选择要挂载附件的待办'), findsOneWidget);
    expect(find.text('已有附件，点击替换'), findsOneWidget);

    // 搜索过滤并点选学习通同步的已有任务（限定在顶部选择弹窗内查找，避免与底层待办页卡片重名）
    final pickerSheet = find.byType(BottomSheet).last;
    await tester.enterText(
      find.descendant(
        of: pickerSheet,
        matching: find.byType(TextField),
      ),
      '计算机网络',
    );
    await tester.pumpAndSettle();
    final matchedInPicker = find.descendant(
      of: pickerSheet,
      matching: find.text('计算机网络实验三报告'),
    );
    expect(matchedInPicker, findsOneWidget);
    expect(
      find.descendant(
        of: pickerSheet,
        matching: find.text('线性代数期末考试'),
      ),
      findsNothing,
    );

    await tester.tap(matchedInPicker);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));

    // 原任务获得附件，且未新建任何重复任务，原文件未被清理
    expect(db.savedTasks.length, 2);
    final updated = db.savedTasks
        .firstWhere((t) => t.id == 'chaoxing:work:101:202');
    expect(updated.attachmentPath, pdfPath);
    expect(updated.attachmentName, pdfName);
    expect(deletedPaths, isEmpty);
    expect(tester.takeException(), isNull);
  });

  test('AndroidManifest registers PDF and Word MIME types for SEND and VIEW', () {
    final xml =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(xml, contains('application/pdf'));
    expect(
      xml,
      contains(
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      ),
    );
    expect(xml, contains('application/msword'));
  });
}
