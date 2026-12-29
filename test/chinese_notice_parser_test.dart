import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/services/chinese_notice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 2026-12-28 是周一
  final monday = DateTime(2026, 12, 28, 10, 0);

  group('ChineseNoticeParser', () {
    test('parses WeChat/QQ Chinese notice with relative weekday and course tag', () {
      const notice = '各位同学注意，本周五晚23:59前提交《计算机网络》实验报告到学习通';
      final drafts = ChineseNoticeParser.parseMultiLineText(notice, now: monday);

      expect(drafts, hasLength(1));
      final d = drafts.first;
      expect(d.kind, TaskKind.assignment);
      expect(d.courseName, '计算机网络');
      expect(d.deadline, DateTime(2027, 1, 1, 23, 59));
    });

    test('parses multi-row exam schedule with rooms and seats', () {
      const table = '''
      课程名称 考试时间 考场 座位号
      《数学分析-1》期末考试 2027-01-08 08:30-10:30 江安一教A座302 座位18号
      《程序设计实践》机考 2027-01-10 14:00-16:00 江安基础教学楼B座204 座位07号
      ''';

      final drafts = ChineseNoticeParser.parseMultiLineText(table, now: monday);
      expect(drafts, hasLength(2));

      expect(drafts[0].kind, TaskKind.exam);
      expect(drafts[0].courseName, '数学分析-1');
      expect(drafts[0].deadline, DateTime(2027, 1, 8, 8, 30));
      expect(drafts[0].location, '江安一教A座302');
      expect(drafts[0].seatNumber, '18号');

      expect(drafts[1].kind, TaskKind.exam);
      expect(drafts[1].deadline, DateTime(2027, 1, 10, 14, 0));
      expect(drafts[1].seatNumber, '07号');
    });

    test('clusters offline OCR bounding boxes into table rows accurately', () {
      const blocks = [
        // Row 1 (y ~ 100)
        OcrTextBlock(text: '2027-01-12 09:00', left: 180, top: 90, right: 320, bottom: 112),
        OcrTextBlock(text: '《线性代数》期末考试', left: 20, top: 88, right: 160, bottom: 110),
        OcrTextBlock(text: '江安一教B座105', left: 340, top: 92, right: 460, bottom: 114),
        // Row 2 (y ~ 180)
        OcrTextBlock(text: '《大学物理》期末考试', left: 22, top: 170, right: 165, bottom: 192),
        OcrTextBlock(text: '2027-01-15 14:30', left: 182, top: 172, right: 325, bottom: 194),
        OcrTextBlock(text: '望江二教201', left: 345, top: 171, right: 450, bottom: 193),
      ];

      final drafts = ChineseNoticeParser.parseFromOcrBlocks(blocks, now: monday);
      expect(drafts, hasLength(2));
      expect(drafts[0].courseName, '线性代数');
      expect(drafts[0].location, '江安一教B座105');
      expect(drafts[0].deadline, DateTime(2027, 1, 12, 9, 0));

      expect(drafts[1].courseName, '大学物理');
      expect(drafts[1].location, '望江二教201');
      expect(drafts[1].deadline, DateTime(2027, 1, 15, 14, 30));
    });
  });
}
