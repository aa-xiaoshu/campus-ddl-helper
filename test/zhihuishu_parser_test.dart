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
      expect(snap.grades, isEmpty);
    });

    test('parses hike.zhihuishu.com cards, video/total progress, and diverse date/countdown formats', () {
      final now = DateTime(2026, 12, 29, 10, 0);
      const visibleText = '''
      翻转课
      人工智能基础
      总进度 85%
      数据结构实验
      学习进度：60%
      软件工程导论 视频进度 90%
      计算机网络
      已完成 12/20
      开课时间：2026-09-01
      第一章作业 截止 2027.01.05 23:59
      第二章实验报告 截止时间：2027/01/05
      第三章小测 01-05 23:59 截止
      第四章讨论题
      剩余3天5小时
      第五章翻转测验 距离截止还有4天
      第六章综合任务 2027.01.01 09:00 ~ 2027.01.08 22:00
      ''';

      final snap = ZhihuishuParser.parseVisibleText(
        visibleText: visibleText,
        pageUrl: 'https://hike.zhihuishu.com/aidedteaching/courseList',
        now: now,
      );

      expect(snap.courses, hasLength(4));
      expect(snap.courses[0].name, '人工智能基础');
      expect(snap.courses[0].completedTasks, 85);
      expect(snap.courses[0].teacher, '知到翻转课');
      expect(snap.courses[1].name, '数据结构实验');
      expect(snap.courses[1].completedTasks, 60);
      expect(snap.courses[2].name, '软件工程导论');
      expect(snap.courses[2].completedTasks, 90);
      expect(snap.courses[3].name, '计算机网络');
      expect(snap.courses[3].completedTasks, 12);
      expect(snap.courses[3].totalTasks, 20);

      // Should ignore 开课时间 and extract all 6 valid DDLs
      expect(snap.drafts, hasLength(6));
      expect(snap.drafts[0].title, '第一章作业');
      expect(snap.drafts[0].deadline, DateTime(2027, 1, 5, 23, 59));

      expect(snap.drafts[1].title, '第二章实验报告');
      expect(snap.drafts[1].deadline, DateTime(2027, 1, 5, 23, 59));

      expect(snap.drafts[2].title, '第三章小测');
      expect(snap.drafts[2].deadline, DateTime(2027, 1, 5, 23, 59));

      expect(snap.drafts[3].title, '第四章讨论题');
      expect(snap.drafts[3].deadline, DateTime(2027, 1, 1, 15, 0));

      expect(snap.drafts[4].title, '第五章翻转测验');
      expect(snap.drafts[4].deadline, DateTime(2027, 1, 2, 10, 0));

      expect(snap.drafts[5].title, '第六章综合任务');
      expect(snap.drafts[5].deadline, DateTime(2027, 1, 8, 22, 0));
    });

    test('extracts visible graded homework/test scores and submitted states without false positives', () {
      final now = DateTime(2026, 12, 29, 12, 0);
      const visibleText = '''
      高等数学
      总进度 75%
      3学分
      第一章章节测试 得分 95
      第二章期中测验 成绩：88分
      第三章综合实验 得分：92.5/100
      第四章主观作业
      已提交
      第五章翻转讨论 待批阅
      ''';

      final snap = ZhihuishuParser.parseVisibleText(
        visibleText: visibleText,
        pageUrl: 'https://studyh5.zhihuishu.com/',
        now: now,
      );

      expect(snap.courses, hasLength(1));
      expect(snap.grades, hasLength(5));

      expect(snap.grades[0].title, '第一章章节测试');
      expect(snap.grades[0].courseName, '高等数学');
      expect(snap.grades[0].score, 95);
      expect(snap.grades[0].displayGrade, '95 分');

      expect(snap.grades[1].title, '第二章期中测验');
      expect(snap.grades[1].score, 88);
      expect(snap.grades[1].displayGrade, '88 分');

      expect(snap.grades[2].title, '第三章综合实验');
      expect(snap.grades[2].score, 92.5);
      expect(snap.grades[2].fullScore, 100);
      expect(snap.grades[2].displayGrade, '92.5 / 100');

      expect(snap.grades[3].title, '第四章主观作业');
      expect(snap.grades[3].score, isNull);
      expect(snap.grades[3].statusLabel, '已提交');
      expect(snap.grades[3].displayGrade, '已提交');

      expect(snap.grades[4].title, '第五章翻转讨论');
      expect(snap.grades[4].score, isNull);
      expect(snap.grades[4].statusLabel, '待批阅');
    });
  });
}
