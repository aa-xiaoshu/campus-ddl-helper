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
import 'package:campus_ddl/services/share_intake_service.dart';
import 'package:campus_ddl/ui/home_shell.dart';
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
