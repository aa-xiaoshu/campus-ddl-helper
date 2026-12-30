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
import 'package:campus_ddl/services/local_attachment_service.dart';
import 'package:campus_ddl/services/share_intake_service.dart';
import 'package:campus_ddl/ui/home_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemDb extends LocalDatabase {
  final Map<String, String> _prefs = {};

  @override
  Future<List<CourseItem>> getAllCourses() async => const [];

  @override
  Future<List<TaskItem>> getAllTasks() async => const [];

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
  Future<String?> readCloudAiKey() async => 'configured-key-should-not-auto-call';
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
    void Function(String)? onProgress,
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
    void Function(String)? onProgress,
  }) async {
    textCalls++;
    return const [];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const shareChannel = MethodChannel('io.github.aaxiaoshu.campus_ddl/share_intake');
  const remindersChannel = MethodChannel('io.github.aaxiaoshu.campus_ddl/reminders');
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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(shareChannel, null);
  });

  group('IncomingSharePayload.fromMap', () {
    test('parses text payloads from process_text and send', () {
      final p1 = IncomingSharePayload.fromMap({
        'type': 'text',
        'text': '  明晚22:00前交计算机网络实验三  ',
        'source': 'process_text',
      });
      expect(p1, isNotNull);
      expect(p1!.type, IncomingShareType.text);
      expect(p1.text, '明晚22:00前交计算机网络实验三');
      expect(p1.imagePath, isNull);
      expect(p1.source, 'process_text');

      final p2 = IncomingSharePayload.fromMap({
        'type': 'text',
        'text': '作业通知',
      });
      expect(p2, isNotNull);
      expect(p2!.source, isNull);
    });

    test('parses image payloads from view, send, and send_multiple', () {
      for (final src in const ['view', 'send', 'send_multiple']) {
        final payload = IncomingSharePayload.fromMap({
          'type': 'image',
          'path': '/data/user/0/app/cache/shared_inbox/share_1.png',
          'source': src,
        });
        expect(payload, isNotNull);
        expect(payload!.type, IncomingShareType.image);
        expect(payload.imagePath, '/data/user/0/app/cache/shared_inbox/share_1.png');
        expect(payload.imagePaths, ['/data/user/0/app/cache/shared_inbox/share_1.png']);
        expect(payload.text, isNull);
        expect(payload.source, src);
      }
    });

    test('parses multi-image payloads (type: images) with backward-compatible imagePath', () {
      final payload = IncomingSharePayload.fromMap({
        'type': 'images',
        'paths': [
          ' /cache/shared_inbox/share_1.jpg ',
          '',
          '/cache/shared_inbox/share_2.png',
          '/cache/shared_inbox/share_3.webp',
        ],
        'source': 'send_multiple',
      });
      expect(payload, isNotNull);
      expect(payload!.type, IncomingShareType.image);
      expect(payload.imagePaths, [
        '/cache/shared_inbox/share_1.jpg',
        '/cache/shared_inbox/share_2.png',
        '/cache/shared_inbox/share_3.webp',
      ]);
      expect(payload.imagePath, '/cache/shared_inbox/share_1.jpg');
      expect(payload.source, 'send_multiple');

      expect(
        IncomingSharePayload.fromMap({'type': 'images', 'paths': <String>[]}),
        isNull,
      );
      expect(
        IncomingSharePayload.fromMap({'type': 'images', 'paths': ['  ']}),
        isNull,
      );
    });

    test('rejects blank or unknown payloads', () {
      expect(IncomingSharePayload.fromMap(null), isNull);
      expect(IncomingSharePayload.fromMap({'type': 'text', 'text': '   '}), isNull);
      expect(IncomingSharePayload.fromMap({'type': 'image', 'path': ''}), isNull);
      expect(IncomingSharePayload.fromMap({'type': 'other', 'text': 'x'}), isNull);
    });
  });

  test('ShareIntakeService.consumeInitialShare reads initial channel payload',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(shareChannel, (call) async {
      if (call.method == 'getInitialShare') {
        return {
          'type': 'image',
          'path': '/cache/shared_inbox/wechat_open.png',
          'source': 'view',
        };
      }
      return null;
    });

    final payload = await ShareIntakeService.consumeInitialShare();
    expect(payload, isNotNull);
    expect(payload!.type, IncomingShareType.image);
    expect(payload.imagePath, '/cache/shared_inbox/wechat_open.png');
    expect(payload.source, 'view');
  });

  testWidgets(
      'HomeShell routes initial process_text share to Tab 1 without calling cloud AI',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(shareChannel, (call) async {
      if (call.method == 'getInitialShare') {
        return {
          'type': 'text',
          'text': '《离散数学》期末考试 2027-01-12 14:30 江安综合楼C座104 座位9号',
          'source': 'process_text',
        };
      }
      return null;
    });

    final spyAi = _SpyCloudAiService();
    final controller = AppController(
      database: _MemDb(),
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

    expect(find.text('2027-01-12 14:30'), findsOneWidget);
    expect(find.text('江安综合楼C座104'), findsOneWidget);
    expect(spyAi.textCalls, 0);
    expect(spyAi.imageCalls, 0);
    expect(tester.takeException(), isNull);
  });

  test('LocalAttachmentService.pickDocument passes documentsOnly while pickAttachment stays backward-compatible',
      () async {
    const attachmentChannel =
        MethodChannel('io.github.aaxiaoshu.campus_ddl/attachments');
    final recordedArgs = <Object?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(attachmentChannel, (call) async {
      if (call.method == 'pickFile') {
        recordedArgs.add(call.arguments);
        return {
          'path': '/data/user/0/app/files/attachments/1_hw.pdf',
          'name': 'hw.pdf',
        };
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(attachmentChannel, null);
    });

    final anyFile = await LocalAttachmentService.pickAttachment();
    final docFile = await LocalAttachmentService.pickDocument();

    expect(anyFile?.name, 'hw.pdf');
    expect(docFile?.name, 'hw.pdf');
    expect(recordedArgs, [
      null,
      {'documentsOnly': true},
    ]);
  });

  test('AndroidManifest registers singleTask, BROWSABLE VIEW, octet-stream/*/* document intake and PROCESS_TEXT without duplicate launcher icons',
      () {
    final manifestFile = File('android/app/src/main/AndroidManifest.xml');
    expect(manifestFile.existsSync(), isTrue);
    final xml = manifestFile.readAsStringSync();

    // Only one launcher entry
    expect(
      RegExp(r'android\.intent\.category\.LAUNCHER').allMatches(xml).length,
      1,
    );
    // SingleTask launch mode without empty taskAffinity
    expect(xml, contains('android:launchMode="singleTask"'));
    expect(xml, isNot(contains('android:taskAffinity=""')));
    // Required intake actions & categories
    expect(xml, contains('android.intent.action.SEND'));
    expect(xml, contains('android.intent.action.SEND_MULTIPLE'));
    expect(xml, contains('android.intent.action.VIEW'));
    expect(xml, contains('android.intent.action.PROCESS_TEXT'));
    expect(
      RegExp(r'android\.intent\.category\.BROWSABLE').allMatches(xml).length,
      greaterThanOrEqualTo(2),
    );
    // Required MIME types & schemes
    expect(xml, contains('android:mimeType="text/*"'));
    expect(xml, contains('android:mimeType="text/plain"'));
    expect(xml, contains('android:mimeType="image/*"'));
    expect(xml, contains('android:mimeType="application/pdf"'));
    expect(
      xml,
      contains(
        'android:mimeType="application/vnd.openxmlformats-officedocument.wordprocessingml.document"',
      ),
    );
    expect(xml, contains('android:mimeType="application/msword"'));
    expect(xml, contains('android:mimeType="application/octet-stream"'));
    expect(xml, contains('android:mimeType="*/*"'));
    expect(xml, contains('android:scheme="content"'));
    expect(xml, contains('android:scheme="file"'));
    // Clean activity-alias for floating text toolbar
    expect(xml, contains('<activity-alias'));
    expect(xml, contains('android:targetActivity=".MainActivity"'));
    expect(xml, contains('android:label="导入高校DDL"'));
  });
}
