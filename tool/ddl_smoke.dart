// No Flutter or package dependencies. Run: dart tool/ddl_smoke.dart
import 'dart:io';

import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/services/chinese_notice_parser.dart';
import 'package:campus_ddl/services/ics_export_service.dart';

void main() {
  final now = DateTime(2026, 12, 30, 13, 30);
  var count = 0;
  var failed = 0;
  void check(String name, Object? actual, Object? expected) {
    count++;
    if (actual != expected) {
      failed++;
      stdout.writeln('FAIL $name: $actual, expected $expected');
    }
  }

  final cases = <String, DateTime?>{
    '高代期末考试 1月8日下午2:30': DateTime(2027, 1, 8, 14, 30),
    '数分期末考试 1月11日 08:30': DateTime(2027, 1, 11, 8, 30),
    '明晚8:00交实验报告': DateTime(2026, 12, 31, 20),
    '今晚8点半提交作业': DateTime(2026, 12, 30, 20, 30),
    '作业2027年2月29日截止': null,
    '4月31日截止': null,
    '2028年2月29日截止': DateTime(2028, 2, 29, 23, 59),
    '原定1月8日提交，延期至1月11日23:59': DateTime(2027, 1, 11, 23, 59),
    '今天发的作业明天下午3:00交': DateTime(2026, 12, 31, 15),
    '下周五下午两点交作业': DateTime(2027, 1, 8, 14),
    '今晚12点交作业': DateTime(2026, 12, 30, 23, 59),
    '今天 18:00发布，明天 21:00 截止': DateTime(2026, 12, 31, 21),
    '今晚 8：05 提交': DateTime(2026, 12, 30, 20, 5),
    '明天上午8:00-10:00考试': DateTime(2026, 12, 31, 8),
    '明天下午14:00交报告': DateTime(2026, 12, 31, 14),
    '明天下午12:30交报告': DateTime(2026, 12, 31, 12, 30),
    '明天凌晨12:15交报告': DateTime(2026, 12, 31, 0, 15),
    '2027-01-08 08:30-10:30 高代期末考试': DateTime(2027, 1, 8, 8, 30),
    '明天 24:00 交作业': DateTime(2026, 12, 31, 23, 59),
  };
  for (final e in cases.entries) {
    final draft = ChineseNoticeParser.parseMultiLineText(
      e.key,
      now: now,
    ).single;
    check(e.key, draft.deadline, e.value);
  }
  for (final kind in TaskKind.values) {
    final due = DateTime.utc(2027, 1, 8, 15, 59);
    final task = TaskItem(
      id: 'demo',
      title: '例',
      kind: kind,
      source: TaskSource.manual,
      status: TaskStatus.pending,
      deadline: due,
      updatedAt: now,
    );
    final lines = IcsExportService.generateCalendar([task]).split('\r\n');
    final start = DateTime.parse(
      lines.firstWhere((l) => l.startsWith('DTSTART:')).substring(8),
    );
    final triggers = lines.where((l) => l.startsWith('TRIGGER')).toList();
    check('$kind alarm count', triggers.length, 2);
    for (final h in [24, 2]) {
      final line = triggers[h == 24 ? 0 : 1];
      final m = RegExp(r'^TRIGGER:-PT(\d+)H(?:(\d+)M)?$').firstMatch(line)!;
      final lead = Duration(
        hours: int.parse(m[1]!),
        minutes: int.parse(m[2] ?? '0'),
      );
      check(
        '$kind alarm -${h}h (UTC)',
        start.subtract(lead),
        due.subtract(Duration(hours: h)),
      );
    }
  }
  stdout.writeln('${count - failed}/$count checks passed');
  if (failed != 0) throw StateError('$failed failures');
}
