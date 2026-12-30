import 'dart:io';

import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/services/chinese_notice_parser.dart';
import 'package:campus_ddl/services/cloud_ai_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SCU / 多行卡片式考表离线 OCR 解析回归测试', () {
    final now = DateTime(2026, 12, 30, 20, 0);

    test('准确还原真实川大考表截图：过滤孤立日期/星期头，拼接折行课名与 B座B303、中16', () {
      const rawOcr = '''
1月4日
星期一
0江安综合楼B座B303
中16
(900004020-10)军第19周
事理论
1月5日
14:00-15:30
''';

      final drafts = ChineseNoticeParser.parseMultiLineText(
        rawOcr,
        now: now,
        defaultKind: TaskKind.exam,
      );

      expect(drafts.length, 1);
      final d = drafts.first;
      expect(d.title, '军事理论');
      expect(d.kind, TaskKind.exam);
      expect(d.location, '江安综合楼B座B303');
      expect(d.seatNumber, '中16');
      expect(d.deadline, DateTime(2027, 1, 5, 14, 0));
    });

    test('完整多张川大考表卡片按卡切分，不产生“1月4日/星期一”假待办', () {
      const rawOcr = '''
0江安一教A座A302
左08
(100001020-01)高第19周
等数学
1月4日
星期一
08:30-10:30
0江安综合楼B座B303
中16
(900004020-10)军第19周
事理论
1月5日
星期二
14:00-15:30
''';

      final drafts = ChineseNoticeParser.parseMultiLineText(
        rawOcr,
        now: now,
      );

      expect(drafts.length, 2);
      expect(drafts[0].title, '高等数学');
      expect(drafts[0].kind, TaskKind.exam);
      expect(drafts[0].location, '江安一教A座A302');
      expect(drafts[0].seatNumber, '左08');
      expect(drafts[0].deadline, DateTime(2027, 1, 4, 8, 30));

      expect(drafts[1].title, '军事理论');
      expect(drafts[1].kind, TaskKind.exam);
      expect(drafts[1].location, '江安综合楼B座B303');
      expect(drafts[1].seatNumber, '中16');
      expect(drafts[1].deadline, DateTime(2027, 1, 5, 14, 0));
    });

    test('日期在顶部的按天分组考表也能准确绑定日期与课程', () {
      const rawOcr = '''
1月4日 星期一
高等数学 08:30-10:30 江安一教A座302
1月5日 星期二
军事理论 14:00-15:30 江安综合楼B座B303 中16
''';

      final drafts = ChineseNoticeParser.parseMultiLineText(
        rawOcr,
        now: now,
      );

      expect(drafts.length, 2);
      expect(drafts[0].title, '高等数学');
      expect(drafts[0].deadline, DateTime(2027, 1, 4, 8, 30));
      expect(drafts[0].location, '江安一教A座302');
      expect(drafts[1].title, '军事理论');
      expect(drafts[1].deadline, DateTime(2027, 1, 5, 14, 0));
      expect(drafts[1].location, '江安综合楼B座B303');
      expect(drafts[1].seatNumber, '中16');
    });
  });

  group('CloudAiService HTTP 429 [1305] 自动降级与文本模型兜底', () {
    late File tempImg;

    setUp(() async {
      tempImg = File(
        '${Directory.systemTemp.path}/campus_ddl_test_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await tempImg.writeAsBytes([0xFF, 0xD8, 0xFF, 0xD9]);
    });

    tearDown(() async {
      if (await tempImg.exists()) {
        await tempImg.delete();
      }
    });

    test('glm-4.6v-flash 返回 429 [1305] 时自动切换 glm-4v-flash 成功解析', () async {
      final calledModels = <String>[];
      final progressLogs = <String>[];
      final service = CloudAiService(
        fallbackDelay: Duration.zero,
        chatInvoker: ({
          required String baseUrl,
          required String apiKey,
          required Map<String, Object?> body,
          required Duration timeout,
        }) async {
          final model = body['model'].toString();
          calledModels.add(model);
          if (model == 'glm-4.6v-flash') {
            throw const CloudAiException(
              '请求频率受限或免费额度暂满（HTTP 429: [1305] 该模型当前访问量过大，请您稍后再试），请稍后再试。',
            );
          }
          return '[{"title":"军事理论期末考试","kind":"exam","course":"军事理论","deadline":"2027-01-05 14:00","location":"江安综合楼B座B303","seat":"中16","note":null}]';
        },
      );

      final drafts = await service.extractFromImage(
        config: const CloudAiConfig(presetId: 'zhipu_free'),
        apiKey: 'test-key',
        imagePath: tempImg.path,
        fallbackOcrText: '军事理论 1月5日 14:00-15:30',
        now: DateTime(2026, 12, 30),
        onProgress: progressLogs.add,
      );

      expect(calledModels, ['glm-4.6v-flash', 'glm-4v-flash']);
      expect(progressLogs.any((m) => m.contains('glm-4v-flash')), isTrue);
      expect(drafts.length, 1);
      expect(drafts.first.title, '军事理论期末考试');
      expect(drafts.first.location, '江安综合楼B座B303');
    });

    test('全部视觉模型均 429 拥堵时，自动用同厂商文本模型 glm-4-flash 整理离线 OCR 原文', () async {
      final calledModels = <String>[];
      final service = CloudAiService(
        fallbackDelay: Duration.zero,
        chatInvoker: ({
          required String baseUrl,
          required String apiKey,
          required Map<String, Object?> body,
          required Duration timeout,
        }) async {
          final model = body['model'].toString();
          calledModels.add(model);
          if (model.contains('v-')) {
            throw const CloudAiException(
              '请求频率受限或免费额度暂满（HTTP 429: [1305] 该模型当前访问量过大），请稍后再试。',
            );
          }
          return '[{"title":"军事理论","kind":"exam","course":"军事理论","deadline":"2027-01-05 14:00","location":"江安综合楼B座B303","seat":"中16","note":null}]';
        },
      );

      final drafts = await service.extractFromImage(
        config: const CloudAiConfig(presetId: 'zhipu_free'),
        apiKey: 'test-key',
        imagePath: tempImg.path,
        fallbackOcrText: '0江安综合楼B座B303\n中16\n(900004020-10)军第19周\n事理论\n1月5日\n14:00-15:30',
        now: DateTime(2026, 12, 30),
      );

      expect(
        calledModels,
        ['glm-4.6v-flash', 'glm-4v-flash', 'glm-4.1v-thinking-flash', 'glm-4-flash'],
      );
      expect(drafts.length, 1);
      expect(drafts.first.title, '军事理论');
    });

    test('API Key 无效（401）时立即中止，不浪费请求做无意义降级', () async {
      final calledModels = <String>[];
      final service = CloudAiService(
        fallbackDelay: Duration.zero,
        chatInvoker: ({
          required String baseUrl,
          required String apiKey,
          required Map<String, Object?> body,
          required Duration timeout,
        }) async {
          calledModels.add(body['model'].toString());
          throw const CloudAiException('API Key 无效或无权限（HTTP 401），请核对密钥后重试。');
        },
      );

      await expectLater(
        () => service.extractFromImage(
          config: const CloudAiConfig(presetId: 'zhipu_free'),
          apiKey: 'bad-key',
          imagePath: tempImg.path,
          fallbackOcrText: '测试文本',
        ),
        throwsA(isA<CloudAiException>()),
      );
      expect(calledModels, ['glm-4.6v-flash']);
    });
  });
}
