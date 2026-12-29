import 'package:campus_ddl/adapters/zhihuishu/zhihuishu_parser.dart';
import 'package:campus_ddl/core/models/task_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ZhihuishuParser', () {
    test('extracts visible courses, progress percentages, and DDLs without AES scraping', () {
      final now = DateTime(2026, 12, 29, 12, 0);
      const visibleText = '''
      我的课程
      大学生心理健康教育
      学习进度 85%
      去学习
      中国传统文化概论
      已完成 14/20
      第三章单元测试 截止时间：2027-01-04 23:59
      期末在线考试 考试时间：2027-01-11 09:00
      ''';

      final snap = ZhihuishuParser.parseVisibleText(
        visibleText: visibleText,
        pageUrl: 'https://onlineweb.zhihuishu.com/onlinestuh5',
        now: now,
      );

      expect(snap.courses, hasLength(2));
      expect(snap.courses[0].name, '大学生心理健康教育');
      expect(snap.courses[0].completedTasks, 85);
      expect(snap.courses[0].totalTasks, 100);
      expect(snap.courses[1].name, '中国传统文化概论');
      expect(snap.courses[1].completedTasks, 14);
      expect(snap.courses[1].totalTasks, 20);

      expect(snap.drafts, hasLength(2));
      expect(snap.drafts[0].kind, TaskKind.assignment);
      expect(snap.drafts[0].deadline, DateTime(2027, 1, 4, 23, 59));
      expect(snap.drafts[1].kind, TaskKind.exam);
      expect(snap.drafts[1].deadline, DateTime(2027, 1, 11, 9, 0));
    });
  });
}
