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

    test('parses dotted dates, Chinese dates with weekday, and ~ time ranges', () {
      expect(
        ChineseNoticeParser.extractDateTime('2027.01.08 08:30-10:30 期末考试', monday),
        DateTime(2027, 1, 8, 8, 30),
      );
      expect(
        ChineseNoticeParser.extractDateTime('2027.1.8 提交大作业', monday),
        DateTime(2027, 1, 8, 23, 59),
      );
      expect(
        ChineseNoticeParser.extractDateTime('1.8 08:30 机考', monday),
        DateTime(2027, 1, 8, 8, 30),
      );
      expect(
        ChineseNoticeParser.extractDateTime('1月8日(周五) 08:30-10:30 期末笔试', monday),
        DateTime(2027, 1, 8, 8, 30),
      );
      expect(
        ChineseNoticeParser.extractDateTime('01月08日 14:30~16:30 望江基教C座104', monday),
        DateTime(2027, 1, 8, 14, 30),
      );
      // 避免把版本号/学分/成绩小数误识别为点分日期
      expect(
        ChineseNoticeParser.extractDateTime('本课程共3.5学分，工具版本v1.8，均分92.5分', monday),
        isNull,
      );
    });

    test('parses relative and spoken Chinese times including 12/24点 normalization', () {
      expect(
        ChineseNoticeParser.extractDateTime('今晚12点前交实验报告', monday),
        DateTime(2026, 12, 28, 23, 59),
      );
      expect(
        ChineseNoticeParser.extractDateTime('今晚24点截止', monday),
        DateTime(2026, 12, 28, 23, 59),
      );
      expect(
        ChineseNoticeParser.extractDateTime('今晚十二点前提交《操作系统》作业', monday),
        DateTime(2026, 12, 28, 23, 59),
      );
      expect(
        ChineseNoticeParser.extractDateTime('明晚8点半线上测验', monday),
        DateTime(2026, 12, 29, 20, 30),
      );
      expect(
        ChineseNoticeParser.extractDateTime('明晚八点半前打卡', monday),
        DateTime(2026, 12, 29, 20, 30),
      );
      expect(
        ChineseNoticeParser.extractDateTime('本周日晚前提交课程论文', monday),
        DateTime(2027, 1, 3, 23, 59),
      );
      expect(
        ChineseNoticeParser.extractDateTime('下周三上课前交纸质版实验报告', monday),
        DateTime(2027, 1, 6, 8, 0),
      );
      expect(
        ChineseNoticeParser.extractDateTime('下星期五晚八点半答疑', monday),
        DateTime(2027, 1, 8, 20, 30),
      );
      expect(
        ChineseNoticeParser.extractDateTime('周五下午两点答辩', monday),
        DateTime(2027, 1, 1, 14, 0),
      );
      expect(
        ChineseNoticeParser.extractDateTime('明天中午12点前确认分组', monday),
        DateTime(2026, 12, 29, 12, 0),
      );
      // 规避“快一点提交”被误判为 01:00
      expect(
        ChineseNoticeParser.extractDateTime('请大家明晚快一点提交作业', monday),
        DateTime(2026, 12, 29, 23, 59),
      );
    });

    test('extracts campus + building + room and diverse seat formats', () {
      expect(ChineseNoticeParser.extractLocation('考场：江安综合楼B座302'), '江安综合楼B座302');
      expect(ChineseNoticeParser.extractLocation('江安 综合楼B座302 18号'), '江安综合楼B座302');
      expect(ChineseNoticeParser.extractLocation('望江基教C座104 第18座'), '望江基教C座104');
      expect(ChineseNoticeParser.extractLocation('东区二教205 座位18'), '东区二教205');
      expect(ChineseNoticeParser.extractLocation('一教A302'), '一教A302');

      expect(ChineseNoticeParser.extractSeatNumber('座位18'), '18号');
      expect(ChineseNoticeParser.extractSeatNumber('江安综合楼B座302 18号'), '18号');
      expect(ChineseNoticeParser.extractSeatNumber('望江基教C座104 第18座'), '18号');
      // 不把中文日期“1月18号”或“18号前”误判为座位号
      expect(ChineseNoticeParser.extractSeatNumber('1月18号前提交实验报告'), isNull);
    });

    test('cleans multi-column exam table OCR rows with headers and row indices', () {
      const ocrTable = '''
      序号 课程名称 考试日期 考试时间 校区 考场 座位号
      1 高等数学(一) 2027.01.08 08:30-10:30 江安 综合楼B座302 座位18
      2 数据库系统原理 1月10日(周日) 14:30~16:30 望江 基教C座104 第18座
      3 计算机组成原理 1.12 09:00-11:00 东区 二教205 18号
      ''';

      final drafts = ChineseNoticeParser.parseMultiLineText(ocrTable, now: monday);
      expect(drafts, hasLength(3));

      expect(drafts[0].kind, TaskKind.exam);
      expect(drafts[0].title, '高等数学(一)');
      expect(drafts[0].courseName, '高等数学(一)');
      expect(drafts[0].deadline, DateTime(2027, 1, 8, 8, 30));
      expect(drafts[0].location, '江安综合楼B座302');
      expect(drafts[0].seatNumber, '18号');

      expect(drafts[1].kind, TaskKind.exam);
      expect(drafts[1].title, '数据库系统原理');
      expect(drafts[1].courseName, '数据库系统原理');
      expect(drafts[1].deadline, DateTime(2027, 1, 10, 14, 30));
      expect(drafts[1].location, '望江基教C座104');
      expect(drafts[1].seatNumber, '18号');

      expect(drafts[2].kind, TaskKind.exam);
      expect(drafts[2].title, '计算机组成原理');
      expect(drafts[2].courseName, '计算机组成原理');
      expect(drafts[2].deadline, DateTime(2027, 1, 12, 9, 0));
      expect(drafts[2].location, '东区二教205');
      expect(drafts[2].seatNumber, '18号');
    });

    test('filters empty OCR blocks and strips header when only one exam row exists', () {
      const blocks = [
        OcrTextBlock(text: '   ', left: 0, top: 0, right: 10, bottom: 10),
        OcrTextBlock(text: '课程名称', left: 10, top: 10, right: 90, bottom: 30),
        OcrTextBlock(text: '考试日期', left: 100, top: 10, right: 180, bottom: 30),
        OcrTextBlock(text: '考试时间', left: 190, top: 10, right: 270, bottom: 30),
        OcrTextBlock(text: '校区', left: 280, top: 10, right: 330, bottom: 30),
        OcrTextBlock(text: '考场', left: 340, top: 10, right: 410, bottom: 30),
        OcrTextBlock(text: '座位号', left: 420, top: 10, right: 480, bottom: 30),
        OcrTextBlock(text: '1', left: 5, top: 80, right: 20, bottom: 100),
        OcrTextBlock(text: '编译原理', left: 30, top: 80, right: 120, bottom: 100),
        OcrTextBlock(text: '2027.1.9', left: 130, top: 81, right: 210, bottom: 101),
        OcrTextBlock(text: '08:30-10:30', left: 220, top: 80, right: 310, bottom: 100),
        OcrTextBlock(text: '一教A302', left: 320, top: 82, right: 400, bottom: 102),
        OcrTextBlock(text: '第09座', left: 410, top: 80, right: 470, bottom: 100),
      ];

      final drafts = ChineseNoticeParser.parseFromOcrBlocks(blocks, now: monday);
      expect(drafts, hasLength(1));
      expect(drafts.first.kind, TaskKind.exam);
      expect(drafts.first.title, '编译原理');
      expect(drafts.first.courseName, '编译原理');
      expect(drafts.first.deadline, DateTime(2027, 1, 9, 8, 30));
      expect(drafts.first.location, '一教A302');
      expect(drafts.first.seatNumber, '09号');
    });

    test('summarizes long verbose WeChat notice into crisp title and key-point note', () {
      const verbose =
          '@所有人 各位同学大家好！请大家务必注意，本周五晚23:59前把《计算机网络》第三次实验报告（PDF格式，命名学号+姓名）提交到学习通，逾期系统自动关闭不再补交，请互相转告谢谢！';
      final drafts = ChineseNoticeParser.parseMultiLineText(verbose, now: monday);
      expect(drafts, hasLength(1));
      final d = drafts.first;
      expect(d.courseName, '计算机网络');
      expect(d.title, '第三次实验报告');
      expect(d.title.length, lessThanOrEqualTo(18));
      expect(d.deadline, DateTime(2027, 1, 1, 23, 59));
      expect(d.note, isNotNull);
      expect(d.note, contains('学习通'));
      expect(d.note, contains('PDF'));
      expect(d.note, isNot(contains('@所有人')));
      expect(d.note!.length, lessThanOrEqualTo(48));
    });
  });
}
