import '../core/brand.dart';
import '../core/models/task_item.dart';

/// RFC 5545 标准 `.ics` 日历导出服务（支持华为/小米/OPPO/vivo/苹果/Windows 系统日历一键导入）。
class IcsExportService {
  IcsExportService._();

  static String generateCalendar(
    List<TaskItem> tasks, {
    DateTime? generatedAt,
  }) {
    final nowUtc = (generatedAt ?? DateTime.now()).toUtc();
    final dtStamp = _formatUtc(nowUtc);

    final buf = StringBuffer()
      ..write('BEGIN:VCALENDAR\r\n')
      ..write('VERSION:2.0\r\n')
      ..write('PRODID:-//${AppBrand.codename}//Academic DDL Board//ZH\r\n')
      ..write('CALSCALE:GREGORIAN\r\n')
      ..write('METHOD:PUBLISH\r\n')
      ..write('X-WR-CALNAME:${_escape(AppBrand.displayName)}\r\n')
      ..write('X-WR-TIMEZONE:Asia/Shanghai\r\n');

    final exportable = tasks
        .where((t) => !t.isHidden && !t.status.isDone && t.deadline != null)
        .toList()
      ..sort((a, b) => a.deadline!.compareTo(b.deadline!));

    for (final task in exportable) {
      final dueUtc = task.deadline!.toUtc();
      // 作业默认截止前 30 分钟提醒时段，考试默认往后 2 小时
      final startUtc = task.kind == TaskKind.exam
          ? dueUtc
          : dueUtc.subtract(const Duration(minutes: 30));
      final endUtc = task.kind == TaskKind.exam
          ? dueUtc.add(const Duration(hours: 2))
          : dueUtc;

      final summaryPrefix = task.kind == TaskKind.exam ? '[考试]' : '[DDL]';
      final coursePart =
          (task.courseName != null && task.courseName!.isNotEmpty)
              ? '${task.courseName} - '
              : '';
      final summary = '$summaryPrefix $coursePart${task.title}';

      final descParts = <String>[
        '来源：${task.source.label}',
        if (task.courseName != null && task.courseName!.isNotEmpty)
          '课程：${task.courseName}',
        if (task.seatNumber != null && task.seatNumber!.isNotEmpty)
          '座位号：${task.seatNumber}',
        if (task.note != null && task.note!.isNotEmpty) '备注：${task.note}',
        if (task.externalUrl != null && task.externalUrl!.isNotEmpty)
          '原页面：${task.externalUrl}',
      ];

      final uid = '${task.id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}@campusddl.local';

      buf
        ..write('BEGIN:VEVENT\r\n')
        ..write('UID:$uid\r\n')
        ..write('DTSTAMP:$dtStamp\r\n')
        ..write('DTSTART:${_formatUtc(startUtc)}\r\n')
        ..write('DTEND:${_formatUtc(endUtc)}\r\n')
        ..write('SUMMARY:${_escape(summary)}\r\n')
        ..write('DESCRIPTION:${_escape(descParts.join('\n'))}\r\n');

      if (task.location != null && task.location!.isNotEmpty) {
        buf.write('LOCATION:${_escape(task.location!)}\r\n');
      }

      // 提前 24 小时 + 提前 2 小时双提醒
      buf
        ..write('BEGIN:VALARM\r\n')
        ..write('TRIGGER:-PT24H\r\n')
        ..write('ACTION:DISPLAY\r\n')
        ..write('DESCRIPTION:${_escape('距离截止还有 24 小时：$summary')}\r\n')
        ..write('END:VALARM\r\n')
        ..write('BEGIN:VALARM\r\n')
        ..write('TRIGGER:-PT2H\r\n')
        ..write('ACTION:DISPLAY\r\n')
        ..write('DESCRIPTION:${_escape('距离截止还有 2 小时：$summary')}\r\n')
        ..write('END:VALARM\r\n')
        ..write('END:VEVENT\r\n');
    }

    buf.write('END:VCALENDAR\r\n');
    return buf.toString();
  }

  static String _formatUtc(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}${two(dt.month)}${two(dt.day)}T'
        '${two(dt.hour)}${two(dt.minute)}${two(dt.second)}Z';
  }

  static String _escape(String input) {
    return input
        .replaceAll('\\', '\\\\')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,')
        .replaceAll('\r\n', r'\n')
        .replaceAll('\n', r'\n');
  }
}
