import '../core/models/task_item.dart';

/// 离线 OCR 返回的带坐标文字块（用于按 y/x 坐标还原表格行）
class OcrTextBlock {
  const OcrTextBlock({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get centerY => (top + bottom) / 2;
  double get height => (bottom - top).abs();
}

/// 解析出的待确认草稿条目（展示给用户微调后再保存）
class ParsedTaskDraft {
  const ParsedTaskDraft({
    required this.title,
    required this.kind,
    this.courseName,
    this.deadline,
    this.location,
    this.seatNumber,
    this.note,
  });

  final String title;
  final TaskKind kind;
  final String? courseName;
  final DateTime? deadline;
  final String? location;
  final String? seatNumber;
  final String? note;
}

/// 纯本地、零 API Key 的中文通知 / 考试表 / OCR 截图解析引擎。
class ChineseNoticeParser {
  ChineseNoticeParser._();

  static const _examKeywords = ['考试', '期末', '期中', '机考', '笔试', '补考', '缓考', '考场', '座位'];
  static const _assignmentKeywords = ['作业', '实验', '报告', '论文', '小测', '测验', '提交', '上交', 'DDL', 'ddl', '打卡'];

  /// 将离线 OCR 返回的带坐标文字块，按纵坐标聚成视觉行，再按横坐标从左到右拼接
  static List<String> clusterBlocksIntoRows(List<OcrTextBlock> blocks) {
    if (blocks.isEmpty) return const [];
    final sorted = List<OcrTextBlock>.from(blocks)
      ..sort((a, b) => a.centerY.compareTo(b.centerY));

    final rows = <List<OcrTextBlock>>[];
    for (final block in sorted) {
      if (block.text.trim().isEmpty) continue;
      if (rows.isEmpty) {
        rows.add([block]);
        continue;
      }
      final currentRow = rows.last;
      final avgY = currentRow.map((b) => b.centerY).reduce((a, b) => a + b) /
          currentRow.length;
      final avgH = currentRow.map((b) => b.height).reduce((a, b) => a + b) /
          currentRow.length;
      final tolerance = (avgH * 0.65).clamp(10.0, 32.0);

      if ((block.centerY - avgY).abs() <= tolerance) {
        currentRow.add(block);
      } else {
        rows.add([block]);
      }
    }

    return rows.map((row) {
      row.sort((a, b) => a.left.compareTo(b.left));
      return row.map((b) => b.text.trim()).join(' ');
    }).toList();
  }

  /// 直接从离线 OCR 坐标块解析出一条或多条待办/考试草稿
  static List<ParsedTaskDraft> parseFromOcrBlocks(
    List<OcrTextBlock> blocks, {
    DateTime? now,
  }) {
    final rows = clusterBlocksIntoRows(blocks);
    return parseMultiLineText(rows.join('\n'), now: now);
  }

  /// 从粘贴的微信/QQ/钉钉文字或 OCR 合并文本中批量提取待办与考试卡片
  static List<ParsedTaskDraft> parseMultiLineText(
    String rawText, {
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (lines.isEmpty) return const [];

    // 情况 1：多行考试表/待办清单（至少有 2 行各自带独立日期或时间）
    final dateHitLines = lines.where((l) => extractDateTime(l, refNow) != null).length;
    if (dateHitLines >= 2) {
      final drafts = <ParsedTaskDraft>[];
      for (final line in lines) {
        if (_looksLikeTableHeader(line)) continue;
        final dt = extractDateTime(line, refNow);
        if (dt == null) continue;
        drafts.add(_parseSingleSegment(line, refNow, forcedDateTime: dt));
      }
      if (drafts.isNotEmpty) return drafts;
    }

    // 情况 2：一整段微信/QQ/钉钉群通知，合并解析为 1 条结构化待办
    final merged = lines.join(' ');
    return [_parseSingleSegment(merged, refNow)];
  }

  static ParsedTaskDraft _parseSingleSegment(
    String text,
    DateTime now, {
    DateTime? forcedDateTime,
  }) {
    final deadline = forcedDateTime ?? extractDateTime(text, now);
    final location = extractLocation(text);
    final seat = extractSeatNumber(text);
    final courseName = extractCourseName(text);

    final isExam = _examKeywords.any((k) => text.contains(k)) ||
        (location != null && seat != null);
    final isAssignment = !isExam && _assignmentKeywords.any((k) => text.contains(k));
    final kind = isExam
        ? TaskKind.exam
        : (isAssignment ? TaskKind.assignment : TaskKind.manual);

    final cleanTitle = _buildCleanTitle(
      text: text,
      courseName: courseName,
      location: location,
      seat: seat,
      kind: kind,
    );

    return ParsedTaskDraft(
      title: cleanTitle,
      kind: kind,
      courseName: courseName,
      deadline: deadline,
      location: location,
      seatNumber: seat,
      note: text.length > cleanTitle.length + 6 ? text : null,
    );
  }

  static bool _looksLikeTableHeader(String line) {
    final headerHits = ['课程名称', '考试时间', '考试地点', '考场', '座位号', '序号']
        .where((k) => line.contains(k))
        .length;
    return headerHits >= 2;
  }

  /// 提取日期与时间，支持绝对日期、中文月日、今天/明天/后天、本周X/下周X
  static DateTime? extractDateTime(String text, DateTime now) {
    int? hour;
    int? minute;

    // 优先提取明确的时间点或时间段起点（例如 08:30-10:30 / 23:59 / 晚8点半 / 上午9点）
    final hhmm = RegExp(r'(\d{1,2})\s*[:：]\s*(\d{2})').firstMatch(text);
    if (hhmm != null) {
      hour = int.tryParse(hhmm.group(1)!);
      minute = int.tryParse(hhmm.group(2)!);
    } else {
      final cnClock =
          RegExp(r'(上午|早上|中午|下午|晚上|晚)?\s*(\d{1,2})\s*点(?:(半)|(\d{1,2})\s*分?)?')
              .firstMatch(text);
      if (cnClock != null) {
        final period = cnClock.group(1) ?? '';
        var h = int.tryParse(cnClock.group(2)!) ?? 23;
        if ((period == '下午' || period == '晚上' || period == '晚') && h < 12) {
          h += 12;
        }
        hour = h.clamp(0, 23);
        minute = cnClock.group(3) != null
            ? 30
            : (int.tryParse(cnClock.group(4) ?? '0') ?? 0);
      }
    }

    final defaultHour = hour ?? (text.contains('上课前') ? 8 : 23);
    final defaultMinute = minute ?? (hour != null ? 0 : (text.contains('上课前') ? 0 : 59));

    // 1. YYYY-MM-DD / YYYY/MM/DD / YYYY.MM.DD
    final ymd = RegExp(r'(20\d{2})[-/.年](\d{1,2})[-/.月](\d{1,2})日?').firstMatch(text);
    if (ymd != null) {
      return DateTime(
        int.parse(ymd.group(1)!),
        int.parse(ymd.group(2)!),
        int.parse(ymd.group(3)!),
        defaultHour,
        defaultMinute,
      );
    }

    // 2. MM月DD日 或 MM-DD / MM/DD
    final mdCn = RegExp(r'(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]?').firstMatch(text);
    if (mdCn != null) {
      return _resolveMonthDay(
        now,
        int.parse(mdCn.group(1)!),
        int.parse(mdCn.group(2)!),
        defaultHour,
        defaultMinute,
      );
    }
    final mdSlash = RegExp(r'(?<!\d)(\d{1,2})[-/](\d{1,2})(?!\d)').firstMatch(text);
    if (mdSlash != null) {
      final m = int.parse(mdSlash.group(1)!);
      final d = int.parse(mdSlash.group(2)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return _resolveMonthDay(now, m, d, defaultHour, defaultMinute);
      }
    }

    // 3. 今天 / 明天 / 后天 / 大后天
    if (text.contains('大后天')) {
      final d = now.add(const Duration(days: 3));
      return DateTime(d.year, d.month, d.day, defaultHour, defaultMinute);
    }
    if (text.contains('后天')) {
      final d = now.add(const Duration(days: 2));
      return DateTime(d.year, d.month, d.day, defaultHour, defaultMinute);
    }
    if (text.contains('明天') || text.contains('明晚')) {
      final d = now.add(const Duration(days: 1));
      return DateTime(d.year, d.month, d.day, defaultHour, defaultMinute);
    }
    if (text.contains('今天') || text.contains('今晚')) {
      return DateTime(now.year, now.month, now.day, defaultHour, defaultMinute);
    }

    // 4. 本周X / 下周X / 周X / 星期X
    final weekMatch = RegExp(r'(本周|这周|下周)?(?:周|星期)([一二三四五六日天])').firstMatch(text);
    if (weekMatch != null) {
      final prefix = weekMatch.group(1) ?? '';
      final targetWeekday = _weekdayFromCn(weekMatch.group(2)!);
      final monday = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: now.weekday - 1));
      var target = monday.add(Duration(days: targetWeekday - 1));
      if (prefix == '下周') {
        target = target.add(const Duration(days: 7));
      } else if (prefix.isEmpty && target.isBefore(DateTime(now.year, now.month, now.day))) {
        target = target.add(const Duration(days: 7));
      }
      return DateTime(target.year, target.month, target.day, defaultHour, defaultMinute);
    }

    return null;
  }

  static DateTime _resolveMonthDay(
    DateTime now,
    int month,
    int day,
    int hour,
    int minute,
  ) {
    var year = now.year;
    if (now.month >= 11 && month <= 2) {
      year += 1;
    }
    return DateTime(year, month, day, hour, minute);
  }

  static int _weekdayFromCn(String ch) {
    switch (ch) {
      case '一':
        return DateTime.monday;
      case '二':
        return DateTime.tuesday;
      case '三':
        return DateTime.wednesday;
      case '四':
        return DateTime.thursday;
      case '五':
        return DateTime.friday;
      case '六':
        return DateTime.saturday;
      default:
        return DateTime.sunday;
    }
  }

  /// 提取教室/考场地点（支持川大江安/望江/华西及通用高校教学楼命名）
  static String? extractLocation(String text) {
    final m = RegExp(
      r'((?:江安|望江|华西|东区|西区|南区|北区)?(?:一教|二教|三教|综合楼|基教|文科楼|理科楼|实验楼|机房|[A-Za-z0-9\u4e00-\u9fa5]{1,6}(?:教学楼|教|楼|馆|中心))\s*[A-Za-z]?(?:座|区|栋)?\s*\d{2,4}[A-Za-z]?)',
    ).firstMatch(text);
    if (m != null) return m.group(1)?.replaceAll(RegExp(r'\s+'), '').trim();

    final roomTag = RegExp(r'(?:考场|地点|教室)\s*[:：]\s*([^\s，,。；;]{2,20})').firstMatch(text);
    return roomTag?.group(1)?.trim();
  }

  /// 提取座位号
  static String? extractSeatNumber(String text) {
    final m = RegExp(r'(?:座位号?|座号)\s*[:：]?\s*(\d{1,3})\s*号?').firstMatch(text);
    if (m != null) return '${m.group(1)}号';
    final shortSeat = RegExp(r'(?<!\d)(\d{1,3})号座').firstMatch(text);
    if (shortSeat != null) return '${shortSeat.group(1)}号';
    return null;
  }

  /// 提取课程名（优先《书名号》或【方括号】标注）
  static String? extractCourseName(String text) {
    final book = RegExp(r'《([^》]{2,24})》').firstMatch(text);
    if (book != null) return book.group(1)?.trim();

    final bracket = RegExp(r'【([^】]{2,20})】').firstMatch(text);
    if (bracket != null) {
      final candidate = bracket.group(1)!.trim();
      if (!candidate.contains('通知') && !candidate.contains('提醒')) {
        return candidate;
      }
    }
    return null;
  }

  static String _buildCleanTitle({
    required String text,
    required String? courseName,
    required String? location,
    required String? seat,
    required TaskKind kind,
  }) {
    var cleaned = text;
    // 去掉显式日期/时间段、地点、座位，提炼主体标题
    cleaned = cleaned.replaceAll(
      RegExp(r'20\d{2}[-/.年]\d{1,2}[-/.月]\d{1,2}日?'),
      ' ',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'\d{1,2}\s*[:：]\s*\d{2}(?:\s*[-~至]\s*\d{1,2}\s*[:：]\s*\d{2})?'),
      ' ',
    );
    if (location != null) cleaned = cleaned.replaceAll(location, ' ');
    if (seat != null) {
      cleaned = cleaned.replaceAll(RegExp('(?:座位号?|座号)?\\s*[:：]?\\s*$seat'), ' ');
    }
    cleaned = cleaned.replaceAll(RegExp(r'^[0-9]+[、.\s]+'), '');
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();

    if (cleaned.isEmpty) {
      if (courseName != null) {
        return kind == TaskKind.exam ? '$courseName 考试' : '$courseName 待办';
      }
      return text.length > 28 ? '${text.substring(0, 28)}…' : text;
    }
    if (cleaned.length > 36) {
      return '${cleaned.substring(0, 36)}…';
    }
    return cleaned;
  }
}
