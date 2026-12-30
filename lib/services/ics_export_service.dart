import 'dart:convert';

import '../core/brand.dart';
import '../core/models/task_item.dart';

/// RFC 5545 标准 `.ics` 日历导出服务（支持华为/小米/OPPO/vivo/苹果/Windows 系统日历一键导入）。
class IcsExportService {
  IcsExportService._();

  static const int _maxLineOctets = 75;

  static String generateCalendar(
    List<TaskItem> tasks, {
    DateTime? generatedAt,
  }) {
    final nowUtc = (generatedAt ?? DateTime.now()).toUtc();
    final dtStamp = _formatUtc(nowUtc);

    final buf = StringBuffer();
    _writeLine(buf, 'BEGIN:VCALENDAR');
    _writeLine(buf, 'VERSION:2.0');
    _writeLine(buf, 'PRODID:-//${AppBrand.codename}//Academic DDL Board//ZH');
    _writeLine(buf, 'CALSCALE:GREGORIAN');
    _writeLine(buf, 'METHOD:PUBLISH');
    _writeLine(buf, 'X-WR-CALNAME:${_escape(AppBrand.displayName)}');
    _writeLine(buf, 'X-WR-TIMEZONE:Asia/Shanghai');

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

      final uid =
          '${task.id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}@campusddl.local';

      _writeLine(buf, 'BEGIN:VEVENT');
      _writeLine(buf, 'UID:$uid');
      _writeLine(buf, 'DTSTAMP:$dtStamp');
      _writeLine(buf, 'DTSTART:${_formatUtc(startUtc)}');
      _writeLine(buf, 'DTEND:${_formatUtc(endUtc)}');
      _writeLine(buf, 'SUMMARY:${_escape(summary)}');
      _writeLine(buf, 'DESCRIPTION:${_escape(descParts.join('\n'))}');

      if (task.location != null && task.location!.isNotEmpty) {
        _writeLine(buf, 'LOCATION:${_escape(task.location!)}');
      }

      // VALARM 默认相对 DTSTART，而作业事件比实际截止时间早 30 分钟开始。
      final offset = dueUtc.difference(startUtc);
      final anchor = task.kind == TaskKind.exam ? '开考' : '截止';
      _writeLine(buf, 'BEGIN:VALARM');
      _writeLine(buf, _alarmTrigger(const Duration(hours: 24) - offset));
      _writeLine(buf, 'ACTION:DISPLAY');
      _writeLine(buf, 'DESCRIPTION:${_escape('距离$anchor还有 24 小时：$summary')}');
      _writeLine(buf, 'END:VALARM');
      _writeLine(buf, 'BEGIN:VALARM');
      _writeLine(buf, _alarmTrigger(const Duration(hours: 2) - offset));
      _writeLine(buf, 'ACTION:DISPLAY');
      _writeLine(buf, 'DESCRIPTION:${_escape('距离$anchor还有 2 小时：$summary')}');
      _writeLine(buf, 'END:VALARM');
      _writeLine(buf, 'END:VEVENT');
    }

    _writeLine(buf, 'END:VCALENDAR');
    return buf.toString();
  }

  static String _alarmTrigger(Duration lead) {
    final minutes = lead.inMinutes.remainder(60);
    final tail = minutes == 0 ? '' : '${minutes}M';
    return 'TRIGGER:-PT${lead.inHours}H$tail';
  }

  /// 按 RFC 5545 Section 3.1 折叠超过 75 UTF-8 字节的内容行（永不截断多字节 UTF-8 字符）
  static String foldLine(String line) {
    if (utf8.encode(line).length <= _maxLineOctets) {
      return line;
    }

    final out = StringBuffer();
    var currentBytes = 0;

    for (final rune in line.runes) {
      final ch = String.fromCharCode(rune);
      final chBytes = utf8.encode(ch).length;

      if (currentBytes > 0 && currentBytes + chBytes > _maxLineOctets) {
        out.write('\r\n ');
        currentBytes = 1; // 续行前导空格占 1 字节
      }

      out.write(ch);
      currentBytes += chBytes;
    }

    return out.toString();
  }

  static void _writeLine(StringBuffer buf, String line) {
    buf
      ..write(foldLine(line))
      ..write('\r\n');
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
        .replaceAll('\r', r'\n')
        .replaceAll('\n', r'\n');
  }
}
