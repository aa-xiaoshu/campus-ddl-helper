import 'dart:convert';

import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/services/ics_export_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('generates valid RFC 5545 .ics and skips hidden or completed tasks', () {
    final now = DateTime.utc(2026, 12, 28, 12, 0);
    final tasks = [
      TaskItem(
        id: 'chaoxing:work:1:100',
        title: '实验报告,第一讲',
        kind: TaskKind.assignment,
        source: TaskSource.chaoxing,
        status: TaskStatus.pending,
        courseName: '计算机网络',
        deadline: DateTime.utc(2027, 1, 2, 15, 59),
        updatedAt: now,
      ),
      TaskItem(
        id: 'local:exam1',
        title: '数学分析期末',
        kind: TaskKind.exam,
        source: TaskSource.ocrImport,
        status: TaskStatus.pending,
        location: '江安一教A座302',
        seatNumber: '18号',
        deadline: DateTime.utc(2027, 1, 8, 0, 30),
        updatedAt: now,
      ),
      TaskItem(
        id: 'local:hidden1',
        title: '隐藏条目',
        kind: TaskKind.manual,
        source: TaskSource.manual,
        status: TaskStatus.pending,
        deadline: DateTime.utc(2027, 1, 5, 10, 0),
        isHidden: true,
        updatedAt: now,
      ),
      TaskItem(
        id: 'local:done1',
        title: '已完成条目',
        kind: TaskKind.assignment,
        source: TaskSource.manual,
        status: TaskStatus.completed,
        deadline: DateTime.utc(2027, 1, 4, 10, 0),
        updatedAt: now,
      ),
    ];

    final ics = IcsExportService.generateCalendar(tasks, generatedAt: now);
    expect(ics, startsWith('BEGIN:VCALENDAR\r\n'));
    expect(ics, endsWith('END:VCALENDAR\r\n'));
    expect(ics, contains(r'SUMMARY:[DDL] 计算机网络 - 实验报告\,第一讲'));
    expect(ics, contains('SUMMARY:[考试] 数学分析期末'));
    expect(ics, contains('LOCATION:江安一教A座302'));
    // 考试事件 DTSTART=开考时间，提前 24h / 2h 对应 -PT24H / -PT2H
    expect(ics, contains('TRIGGER:-PT24H'));
    expect(ics, contains('TRIGGER:-PT2H'));
    expect(ics, contains('距离开考还有 24 小时'));
    // 作业事件 DTSTART=截止前 30 分钟，按截止点扣减后为 -PT23H30M / -PT1H30M
    expect(ics, contains('TRIGGER:-PT23H30M'));
    expect(ics, contains('TRIGGER:-PT1H30M'));
    expect(ics, contains('距离截止还有 24 小时'));
    expect(ics, isNot(contains('隐藏条目')));
    expect(ics, isNot(contains('已完成条目')));
  });

  test('folds lines exceeding 75 UTF-8 bytes without splitting multibyte Chinese or emoji', () {
    final now = DateTime.utc(2026, 12, 28, 12, 0);
    final longNote =
        '请携带校园卡、身份证及2B铅笔，提前十五分钟到达江安综合楼B座302考场按指定座位就座；严禁携带手机及具有存储功能的计算器入场，违者按校规处理！📌📅';
    final tasks = [
      TaskItem(
        id: 'local:long-cn-desc',
        title: '计算机组成原理与体系结构综合实验报告提交（含源码压缩包与测试文档）',
        kind: TaskKind.exam,
        source: TaskSource.textParse,
        status: TaskStatus.pending,
        courseName: '计算机组成原理与系统结构',
        location: '江安综合楼B座302',
        seatNumber: '18号',
        note: longNote,
        externalUrl: 'https://mooc1.chaoxing.com/work/doHomeWorkNew?courseId=123456&workId=9876543210',
        deadline: DateTime.utc(2027, 1, 8, 0, 30),
        updatedAt: now,
      ),
    ];

    final ics = IcsExportService.generateCalendar(tasks, generatedAt: now);
    final physicalLines = ics.split('\r\n');
    // 末尾换行后最后一个片段为空
    expect(physicalLines.last, isEmpty);

    var foldedContinuationCount = 0;
    for (final line in physicalLines) {
      final octetLen = utf8.encode(line).length;
      expect(
        octetLen,
        lessThanOrEqualTo(75),
        reason: 'Line exceeded 75 UTF-8 octets ($octetLen): $line',
      );
      if (line.startsWith(' ')) {
        foldedContinuationCount++;
      }
      // 每一行都必须可逆编解码为合法 UTF-8，没有半截多字节字符
      expect(utf8.decode(utf8.encode(line)), line);
    }

    expect(foldedContinuationCount, greaterThanOrEqualTo(3));

    // RFC 5545 展开（去掉 \r\n + 空格）后内容完整无损
    final unfolded = ics.replaceAll('\r\n ', '');
    expect(unfolded, contains('📌📅'));
    expect(unfolded, contains('；严禁携带手机'));
    expect(unfolded, contains('https://mooc1.chaoxing.com/work/doHomeWorkNew?courseId=123456&workId=9876543210'));
  });

  test('foldLine preserves exact boundary at 75 UTF-8 octets', () {
    final exact75 = 'A' * 75;
    expect(IcsExportService.foldLine(exact75), exact75);

    final len76 = 'A' * 76;
    expect(IcsExportService.foldLine(len76), '${'A' * 75}\r\n A');

    // 25 个中文字符 = 75 字节（不折叠），26 个中文字符 = 78 字节（第 26 字折到下一行）
    final cn25 = '考' * 25;
    expect(IcsExportService.foldLine(cn25), cn25);

    final cn26 = '考' * 26;
    final folded = IcsExportService.foldLine(cn26);
    expect(folded, '${'考' * 25}\r\n 考');
    expect(folded.replaceAll('\r\n ', ''), cn26);
  });
}
