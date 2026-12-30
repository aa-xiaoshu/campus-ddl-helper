import 'package:campus_ddl/adapters/chaoxing/chaoxing_parser.dart';
import 'package:campus_ddl/adapters/yuketang/yuketang_parser.dart';
import 'package:campus_ddl/adapters/zhihuishu/zhihuishu_parser.dart';
import 'package:campus_ddl/core/models/course_item.dart';
import 'package:campus_ddl/services/ai_notice_extractor.dart';
import 'package:campus_ddl/services/chinese_notice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AiNoticeExtractor 跨年与旧年份幻觉硬兜底', () {
    final dec30 = DateTime(2026, 12, 30, 15, 0);
    final jan02 = DateTime(2027, 1, 2, 10, 0);

    test('10~12 月系统提示词明确要求跨年年份并禁止输出过去年份', () {
      final prompt = AiNoticeExtractor.buildSystemPrompt(dec30);
      expect(prompt, contains('跨年规则'));
      expect(prompt, contains('2027'));
      expect(prompt, contains('2027-01-05'));
      expect(prompt, contains('严禁输出'));
    });

    test('复现“1月5日显示逾期1091天”：2026-12-30 视觉模型幻觉 2024-01-05 14:00 自动纠偏为 2027-01-05 14:00', () {
      const raw = '''
      [
        {
          "title": "军事理论期末考试",
          "kind": "exam",
          "course": "军事理论",
          "deadline": "2024-01-05 14:00",
          "location": "江安综合楼B座B303",
          "seat": "中16",
          "note": null
        }
      ]
      ''';

      final drafts = AiNoticeExtractor.parseAiResponseToDrafts(raw, now: dec30);
      expect(drafts, hasLength(1));
      expect(drafts.first.deadline, DateTime(2027, 1, 5, 14, 0));
    });

    test('2026-12-30 模型漏跨年输出 2026-01-05 14:00 自动纠偏为 2027-01-05 14:00', () {
      const raw = '''
      [
        {
          "title": "高等数学期末考试",
          "kind": "exam",
          "deadline": "2026-01-05 14:00"
        }
      ]
      ''';

      final drafts = AiNoticeExtractor.parseAiResponseToDrafts(raw, now: dec30);
      expect(drafts, hasLength(1));
      expect(drafts.first.deadline, DateTime(2027, 1, 5, 14, 0));
    });

    test('2026-12-30 模型幻觉 2024-12-31 23:59 自动纠偏为 2026-12-31 23:59', () {
      const raw = '''
      [
        {
          "title": "数据库实验报告",
          "kind": "assignment",
          "deadline": "2024-12-31 23:59"
        }
      ]
      ''';

      final drafts = AiNoticeExtractor.parseAiResponseToDrafts(raw, now: dec30);
      expect(drafts, hasLength(1));
      expect(drafts.first.deadline, DateTime(2026, 12, 31, 23, 59));
    });

    test('2026-12-30 真实逾期 5 天的 2026-12-25 23:59 保持原值不被误改', () {
      const raw = '''
      [
        {
          "title": "上周实验报告",
          "kind": "assignment",
          "deadline": "2026-12-25 23:59"
        }
      ]
      ''';

      final drafts = AiNoticeExtractor.parseAiResponseToDrafts(raw, now: dec30);
      expect(drafts, hasLength(1));
      expect(drafts.first.deadline, DateTime(2026, 12, 25, 23, 59));
    });

    test('支持中文日期格式幻觉、无年份短日期、以及拒绝 2027-02-29 非法日期', () {
      const raw = '''
      [
        {"title": "中文格式幻觉", "kind": "exam", "deadline": "2024年1月5日 14:00"},
        {"title": "无年份短日期", "kind": "exam", "deadline": "01-05 14:00"},
        {"title": "非法闰日", "kind": "assignment", "deadline": "2027-02-29 23:59"}
      ]
      ''';

      final drafts = AiNoticeExtractor.parseAiResponseToDrafts(raw, now: dec30);
      expect(drafts, hasLength(3));
      expect(drafts[0].deadline, DateTime(2027, 1, 5, 14, 0));
      expect(drafts[1].deadline, DateTime(2027, 1, 5, 14, 0));
      expect(drafts[2].deadline, isNull);
    });

    test('原文显式写出 2024-01-05 时予以尊重；但学期标题里的 2026 年不阻断 1月5日 跨年纠偏', () {
      const historicalRaw = '''
      [{"title": "历史补考归档", "kind": "exam", "deadline": "2024-01-05 14:00"}]
      ''';
      final historical = AiNoticeExtractor.parseAiResponseToDrafts(
        historicalRaw,
        now: dec30,
        sourceText: '历史补考记录：2024-01-05 14:00',
      );
      expect(historical.first.deadline, DateTime(2024, 1, 5, 14, 0));

      const termHeaderRaw = '''
      [{"title": "军事理论期末考试", "kind": "exam", "deadline": "2026-01-05 14:00"}]
      ''';
      final termHeader = AiNoticeExtractor.parseAiResponseToDrafts(
        termHeaderRaw,
        now: dec30,
        sourceText: '2026年秋季学期期末考试安排：军事理论 1月5日 14:00',
      );
      expect(termHeader.first.deadline, DateTime(2027, 1, 5, 14, 0));

      // 次年 1 月 2 日收到模型幻觉 2024-01-05 -> 纠偏为当年 2027-01-05
      final earlyJan = AiNoticeExtractor.parseAiResponseToDrafts(
        historicalRaw,
        now: jan02,
      );
      expect(earlyJan.first.deadline, DateTime(2027, 1, 5, 14, 0));
    });
  });

  group('ChineseNoticeParser 跨年月日解析', () {
    test('10月/11月/12月与次年1月初解析 1月5日、01-05、01.05 均准确得到 2027-01-05 14:00', () {
      final refDates = [
        DateTime(2026, 10, 25, 10, 0),
        DateTime(2026, 11, 15, 10, 0),
        DateTime(2026, 12, 30, 15, 0),
        DateTime(2027, 1, 2, 10, 0),
      ];
      const inputs = [
        '军事理论期末考试 1月5日 14:00',
        '军事理论期末考试 01-05 14:00',
        '军事理论期末考试 01.05 14:00',
      ];

      for (final now in refDates) {
        for (final input in inputs) {
          expect(
            ChineseNoticeParser.extractDateTime(input, now),
            DateTime(2027, 1, 5, 14, 0),
            reason: 'now=$now, input=$input',
          );
        }
      }
    });

    test('10~12 月解析次年 3 月日期也能正确跨年到次年', () {
      for (final now in [
        DateTime(2026, 10, 25, 10, 0),
        DateTime(2026, 11, 15, 10, 0),
        DateTime(2026, 12, 30, 15, 0),
      ]) {
        expect(
          ChineseNoticeParser.extractDateTime('毕业论文开题报告 3月10日 09:00', now),
          DateTime(2027, 3, 10, 9, 0),
          reason: 'now=$now',
        );
      }
    });
  });

  group('平台解析器（学习通 / 智慧树 / 雨课堂）跨年短日期修复', () {
    test('ChaoxingParser.parseCountdownOrDate 支持 10~12 月跨年到次年 1~3 月与多种分隔符', () {
      final oct25 = DateTime(2026, 10, 25, 10, 0);
      final nov15 = DateTime(2026, 11, 15, 10, 0);
      final dec30 = DateTime(2026, 12, 30, 15, 0);
      final jan02 = DateTime(2027, 1, 2, 10, 0);

      for (final now in [oct25, nov15, dec30, jan02]) {
        expect(
          ChaoxingParser.parseCountdownOrDate('截止 01-05 23:59', now),
          DateTime(2027, 1, 5, 23, 59),
          reason: 'now=$now',
        );
        expect(
          ChaoxingParser.parseCountdownOrDate('截止 01.05 23:59', now),
          DateTime(2027, 1, 5, 23, 59),
          reason: 'now=$now',
        );
        expect(
          ChaoxingParser.parseCountdownOrDate('截止 1月5日 23:59', now),
          DateTime(2027, 1, 5, 23, 59),
          reason: 'now=$now',
        );
      }

      expect(
        ChaoxingParser.parseCountdownOrDate('截止 02-15 14:00', dec30),
        DateTime(2027, 2, 15, 14, 0),
      );
      expect(
        ChaoxingParser.parseCountdownOrDate('截止 03-01 23:59', dec30),
        DateTime(2027, 3, 1, 23, 59),
      );
      expect(
        ChaoxingParser.parseCountdownOrDate('2027-02-29 23:59', dec30),
        isNull,
      );
    });

    test('ZhihuishuParser.extractZhihuishuDeadline 支持 10~12 月跨年短日期与中文区间', () {
      final oct25 = DateTime(2026, 10, 25, 10, 0);
      final dec30 = DateTime(2026, 12, 30, 15, 0);

      expect(
        ZhihuishuParser.extractZhihuishuDeadline('期末测验 01.05 23:59 截止', oct25),
        DateTime(2027, 1, 5, 23, 59),
      );
      expect(
        ZhihuishuParser.extractZhihuishuDeadline('期末测验 03.05 23:59 截止', dec30),
        DateTime(2027, 3, 5, 23, 59),
      );
      expect(
        ZhihuishuParser.extractZhihuishuDeadline(
          '综合任务 12月20日 00:00 ~ 1月5日 23:59',
          dec30,
        ),
        DateTime(2027, 1, 5, 23, 59),
      );
    });

    test('YuketangParser.parseLearnLogs 支持非 ISO 跨年短日期字符串兜底', () {
      const course = CourseItem(
        id: 'yuketang:900100',
        platform: 'yuketang',
        courseId: '5001',
        clazzId: '900100',
        cpi: 'changjiang.yuketang.cn',
        name: '离散数学',
        teacher: '王老师',
      );
      const body = '''
      {
        "errcode": 0,
        "data": {
          "activities": [
            {
              "type": 14,
              "courseware_id": 7001,
              "title": "跨年作业",
              "deadline": "01-05 23:59",
              "status": 0
            },
            {
              "type": 17,
              "courseware_id": 7002,
              "title": "期末机考",
              "deadline": "2027/01/08 09:00",
              "status": 0
            }
          ]
        }
      }
      ''';

      final res = YuketangParser.parseLearnLogs(
        jsonBody: body,
        course: course,
        host: 'changjiang.yuketang.cn',
        now: DateTime(2026, 12, 30, 15, 0),
      );
      expect(res.tasks, hasLength(2));
      expect(res.tasks[0].deadline, DateTime(2027, 1, 5, 23, 59));
      expect(res.tasks[1].deadline, DateTime(2027, 1, 8, 9, 0));
    });
  });
}
