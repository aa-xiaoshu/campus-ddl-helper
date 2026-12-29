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
    expect(ics, contains('TRIGGER:-PT24H'));
    expect(ics, contains('TRIGGER:-PT2H'));
    expect(ics, isNot(contains('隐藏条目')));
    expect(ics, isNot(contains('已完成条目')));
  });
}
