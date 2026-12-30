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

  static const _examKeywords = [
    '考试',
    '期末',
    '期中',
    '机考',
    '笔试',
    '补考',
    '缓考',
    '考场',
    '座位',
    '开卷',
    '闭卷',
    '随堂考',
  ];
  static const _assignmentKeywords = [
    '作业',
    '实验',
    '报告',
    '论文',
    '小测',
    '测验',
    '提交',
    '上交',
    'DDL',
    'ddl',
    '打卡',
  ];
  static const _tableHeaderKeywords = [
    '课程名称',
    '课程名',
    '课程代码',
    '课程号',
    '考试日期',
    '考试时间',
    '考试地点',
    '考试校区',
    '校区',
    '考场',
    '教室',
    '座位号',
    '序号',
    '考试方式',
    '任课教师',
  ];

  /// 将离线 OCR 返回的带坐标文字块，按纵坐标聚成视觉行，再按横坐标从左到右拼接
  static List<String> clusterBlocksIntoRows(List<OcrTextBlock> blocks) {
    final cleanedBlocks = blocks
        .where((b) => b.text.trim().isNotEmpty)
        .toList()
      ..sort((a, b) {
        final cy = a.centerY.compareTo(b.centerY);
        if (cy != 0) return cy;
        final lx = a.left.compareTo(b.left);
        if (lx != 0) return lx;
        return a.top.compareTo(b.top);
      });
    if (cleanedBlocks.isEmpty) return const [];

    final rows = <List<OcrTextBlock>>[];
    for (final block in cleanedBlocks) {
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
      row.sort((a, b) {
        final lx = a.left.compareTo(b.left);
        if (lx != 0) return lx;
        return a.top.compareTo(b.top);
      });
      return row
          .map((b) => b.text.replaceAll(RegExp(r'\s+'), ' ').trim())
          .where((t) => t.isNotEmpty)
          .join(' ');
    }).where((r) => r.isNotEmpty).toList();
  }

  static final RegExp _courseCodeRe =
      RegExp(r'[\(（]\s*\d{5,}(?:[-－]\d{1,3})?\s*[\)）]');
  static final RegExp _weekBadgeRe = RegExp(r'第\s*\d{1,2}\s*周');
  static final RegExp _timeRangeRe = RegExp(
    r'\d{1,2}\s*[:：]\s*\d{2}\s*[-~～至]\s*\d{1,2}\s*[:：]\s*\d{2}',
  );
  static final RegExp _nonDeadlineContextRe = RegExp(
    r'今天\s*(?:(?:是|的)?最后一次|布置的?|刚(?:布置|发|讲)?|发(?:布)?的?|留的?|通知|上课(?!前)|课上(?!前)|讲的?|上午的课|下午的课|晚上的课|的)|'
    r'昨天\s*(?:(?:上午|早上|中午|下午|晚上|晚)?\s*\d{1,2}\s*[:：]\s*\d{2}\s*)?(?:布置的?|刚|发(?:布)?的?|留的?|通知|上课(?!前)|课上(?!前)|讲的?|的)|'
    r'前天\s*(?:布置的?|发(?:布)?的?|留的?|通知|上课(?!前)|课上(?!前)|讲的?|的)',
  );
  static final RegExp _deadlineIntentRe = RegExp(
    r'之前|截止|截至|提交|上交|要交|交到|交至|发到|发至|发送到|上传|到期|DDL|ddl|考试|开考|测验|答辩|打卡|'
    r'(?:点半?|一刻|三刻|分|日|号|天|晚|早|午|周[一二三四五六日天]|星期[一二三四五六日天]|礼拜[一二三四五六日天]|\d{1,2}|上课|下课)\s*前|'
    r'交(?!流|通|换|互|叉|界|易|涉|友|谈|际|警|大)',
  );

  /// 直接从离线 OCR 坐标块解析出一条或多条待办/考试草稿
  static List<ParsedTaskDraft> parseFromOcrBlocks(
    List<OcrTextBlock> blocks, {
    DateTime? now,
    TaskKind? defaultKind,
  }) {
    final rows = clusterBlocksIntoRows(blocks);
    return parseMultiLineText(
      rows.join('\n'),
      now: now,
      defaultKind: defaultKind,
    );
  }

  /// 从粘贴的微信/QQ/钉钉文字或 OCR 合并文本中批量提取待办与考试卡片
  static List<ParsedTaskDraft> parseMultiLineText(
    String rawText, {
    DateTime? now,
    TaskKind? defaultKind,
  }) {
    final refNow = now ?? DateTime.now();
    final rawLines = rawText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (rawLines.isEmpty) return const [];

    // 先过滤明显的多列表头行和孤立序号行（如 OCR 切碎的单独 "1"、"2"）
    final filteredLines = rawLines
        .where(
          (l) =>
              !_looksLikeTableHeader(l, refNow) &&
              !_isStandaloneRowIndex(l),
        )
        .toList();
    final hadTableHeader = filteredLines.length < rawLines.length;
    final baseLines = filteredLines.isNotEmpty ? filteredLines : rawLines;
    // 过滤微信/QQ 聊天记录顶部或气泡间的独立时间戳分隔行（如 "12月25日 下午1:06"、"昨天 20:15"）
    final lines = _filterChatTimestampLines(baseLines, refNow);

    // 情况 1：横向多行考试表/待办清单（至少有 2 行各自同时包含实质内容与日期，且非聊天续句）
    final substantiveDateLines = lines
        .where(
          (l) =>
              extractDateTime(l, refNow) != null &&
              _hasSubstance(l, refNow) &&
              !_isDeadlineContinuationLine(l),
        )
        .length;
    if (substantiveDateLines >= 2) {
      final drafts = <ParsedTaskDraft>[];
      for (final line in lines) {
        if (_looksLikeTableHeader(line, refNow)) continue;
        if (!_hasSubstance(line, refNow)) continue;
        final dt = extractDateTime(line, refNow);
        if (dt == null) continue;
        drafts.add(
          _parseSingleSegment(
            line,
            refNow,
            forcedDateTime: dt,
            fromTableRow: true,
            defaultKind: defaultKind,
          ),
        );
      }
      if (drafts.isNotEmpty) return drafts;
    }

    // 情况 2：卡片式 / 竖排多行考试表（如川大教务/不高山考表截图：考场、座号、折行课名、日期、时间分布在不同行）
    final pureDateTimeCount =
        lines.where((l) => _isPureDateTimeOrWeekdayLine(l, refNow)).length;
    final substanceCount = lines.where((l) => _hasSubstance(l, refNow)).length;
    if (lines.length >= 2 && pureDateTimeCount >= 1 && substanceCount >= 1) {
      final blocks = _groupCardBlocks(lines, refNow);
      if (blocks.isNotEmpty) {
        final cardDrafts = blocks
            .map(
              (block) => _parseCardBlock(
                block,
                refNow,
                defaultKind: defaultKind,
              ),
            )
            .whereType<ParsedTaskDraft>()
            .toList();
        if (cardDrafts.isNotEmpty) return cardDrafts;
      }
    }

    // 情况 3：一整段微信/QQ/钉钉群通知（含多气泡拼接）或带表头的单行记录，合并解析为 1 条结构化待办
    final merged = lines.join('\n');
    return [
      _parseSingleSegment(
        merged,
        refNow,
        fromTableRow: hadTableHeader && lines.length == 1,
        defaultKind: defaultKind,
      ),
    ];
  }

  static ParsedTaskDraft _parseSingleSegment(
    String text,
    DateTime now, {
    DateTime? forcedDateTime,
    bool fromTableRow = false,
    TaskKind? defaultKind,
  }) {
    final normalizedWithLines = text.replaceAll(_weekBadgeRe, ' ');
    final normalizedText =
        normalizedWithLines.replaceAll(RegExp(r'\s+'), ' ').trim();
    final deadline =
        forcedDateTime ?? extractDateTime(normalizedWithLines, now);
    final location = extractLocation(normalizedText);
    final seat = extractSeatNumber(normalizedText);
    var courseName = extractCourseName(normalizedText);

    final hasTimeRange = _timeRangeRe.hasMatch(normalizedText);

    final isAssignment = _assignmentKeywords.any((k) => normalizedText.contains(k));
    final isExam = _examKeywords.any((k) => normalizedText.contains(k)) ||
        (location != null && (seat != null || hasTimeRange)) ||
        (defaultKind == TaskKind.exam && !isAssignment);
    final kind = isExam
        ? TaskKind.exam
        : (isAssignment ? TaskKind.assignment : (defaultKind ?? TaskKind.manual));

    final cleanTitle = _buildCleanTitle(
      text: normalizedText,
      courseName: courseName,
      location: location,
      seat: seat,
      kind: kind,
    );

    if (courseName == null && (fromTableRow || (isExam && location != null))) {
      courseName = _inferTableCourseName(cleanTitle);
    }

    final conciseNote = _buildConciseNote(
      text: normalizedText,
      title: cleanTitle,
      courseName: courseName,
      fromTableRow: fromTableRow,
    );

    return ParsedTaskDraft(
      title: cleanTitle,
      kind: kind,
      courseName: courseName,
      deadline: deadline,
      location: location,
      seatNumber: seat,
      note: conciseNote,
    );
  }

  static bool _hasExplicitDate(String line) {
    if (RegExp(
      r'20\d{2}\s*[-/.年]\s*\d{1,2}\s*[-/.月]\s*\d{1,2}|'
      r'\d{1,2}\s*月\s*\d{1,2}\s*[日号]?|'
      r'今天|今晚|今早|明天|明晚|明早|后天|后晚|大后天',
    ).hasMatch(line)) {
      return true;
    }
    final mdSlash = RegExp(
      r'(?<![\d\-/:：])(\d{1,2})[-/](\d{1,2})(?![\d\-/:：])',
    ).firstMatch(line);
    if (mdSlash != null) {
      final m = int.tryParse(mdSlash.group(1)!) ?? 0;
      final d = int.tryParse(mdSlash.group(2)!) ?? 0;
      if (_isValidMonthDay(m, d)) return true;
    }
    final mdDot = RegExp(
      r'(?<![\d.vV第:：])(\d{1,2})\.(\d{1,2})(?![\d.%分学元倍万千小时GMBKmgbk:：])',
    ).firstMatch(line);
    if (mdDot != null) {
      final m = int.tryParse(mdDot.group(1)!) ?? 0;
      final d = int.tryParse(mdDot.group(2)!) ?? 0;
      if (_isValidMonthDay(m, d)) return true;
    }
    return false;
  }

  static bool _isPureWeekdayLine(String line) {
    final stripped = line
        .replaceAll(RegExp(r'[\(（\)）\s,，.。:：\-~～]'), '')
        .replaceAll(RegExp(r'^(?:本周|这周|下周)?(?:周|星期|礼拜)[一二三四五六日天]$'), '');
    return stripped.isEmpty &&
        RegExp(r'(?:周|星期|礼拜)[一二三四五六日天]').hasMatch(line);
  }

  static bool _isPureClockLine(String line) {
    if (_extractClockTime(line) == null) return false;
    final rest = line
        .replaceAll(
          RegExp(r'\d{1,2}\s*[:：]\s*\d{2}(?:\s*[-~～至]\s*\d{1,2}\s*[:：]\s*\d{2})?'),
          '',
        )
        .replaceAll(RegExp(r'[\s\-~～至,，.。:：()（）]'), '');
    return rest.isEmpty;
  }

  static bool _isPureDateTimeOrWeekdayLine(String line, DateTime now) {
    final hasDateOrTime = _hasExplicitDate(line) ||
        _isPureWeekdayLine(line) ||
        _extractClockTime(line) != null ||
        _weekBadgeRe.hasMatch(line);
    if (!hasDateOrTime) return false;

    var rest = line;
    rest = rest.replaceAll(_weekBadgeRe, '');
    rest = rest.replaceAll(
      RegExp(r'20\d{2}\s*[-/.年]\s*\d{1,2}\s*[-/.月]\s*\d{1,2}\s*[日号]?'),
      '',
    );
    rest = rest.replaceAll(RegExp(r'\d{1,2}\s*月\s*\d{1,2}\s*[日号]?'), '');
    rest = rest.replaceAll(
      RegExp(r'(?<![\d\-/])\d{1,2}[-/]\d{1,2}(?![\d\-/])'),
      '',
    );
    rest = rest.replaceAll(
      RegExp(r'(?<![\d.vV第])\d{1,2}\.\d{1,2}(?![\d.%分学元倍万千小时GMBKmgbk])'),
      '',
    );
    rest = rest.replaceAll(
      RegExp(r'\d{1,2}\s*[:：]\s*\d{2}(?:\s*[-~～至]\s*\d{1,2}\s*[:：]\s*\d{2})?'),
      '',
    );
    rest = rest.replaceAll(
      RegExp(r'(?:本周|这周|下周|本|这|下)?(?:周|星期|礼拜)[一二三四五六日天]'),
      '',
    );
    rest = rest.replaceAll(
      RegExp(r'今天|今晚|今早|明天|明晚|明早|后天|后晚|大后天|上午|下午|晚上|中午|凌晨'),
      '',
    );
    rest = rest.replaceAll(RegExp(r'[\s\-~～至,，.。;；:：()（）\[\]【】]'), '');
    return rest.length < 2;
  }

  static bool _hasSubstance(String line, DateTime now) {
    if (_looksLikeTableHeader(line, now) || _isStandaloneRowIndex(line)) {
      return false;
    }
    return !_isPureDateTimeOrWeekdayLine(line, now);
  }

  /// 将竖排/多行卡片式考表按卡片边界聚成独立块，丢弃顶部裁切残留的孤立日期/星期头
  static List<List<String>> _groupCardBlocks(List<String> lines, DateTime now) {
    final blocks = <List<String>>[];
    var buf = <String>[];
    var hasDate = false;
    var hasClock = false;
    var hasTrailingDateOrClock = false;
    var hasLoc = false;
    var hasCourseCode = false;
    var hasContent = false;

    void flush() {
      if (buf.isNotEmpty && hasContent) {
        blocks.add(List<String>.from(buf));
      }
      buf = <String>[];
      hasDate = false;
      hasClock = false;
      hasTrailingDateOrClock = false;
      hasLoc = false;
      hasCourseCode = false;
      hasContent = false;
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final pureWeekday = _isPureWeekdayLine(line);
      if (pureWeekday) {
        // 已有具体月日时，独立“星期一/星期二”只作装饰跳过，防止错当成新任务或覆盖日期
        if (hasDate) continue;
        final nextHasDate =
            i + 1 < lines.length && _hasExplicitDate(lines[i + 1]);
        if (nextHasDate) continue;
      }

      final lineHasDate = _hasExplicitDate(line);
      final lineHasClock = _extractClockTime(line) != null;
      final lineHasLoc = extractLocation(line) != null;
      final lineHasCourseCode = _courseCodeRe.hasMatch(line);
      final linePureDateTime = _isPureDateTimeOrWeekdayLine(line, now);
      final lineHasContent = !linePureDateTime;

      if (buf.isNotEmpty) {
        final nextIsPureClock =
            i + 1 < lines.length && _isPureClockLine(lines[i + 1]);
        // 顶部裁切残留：如首行是孤立“1月4日”，接着出现考场+课名，末尾又跟“1月5日 + 14:00-15:30”
        if (hasContent &&
            hasDate &&
            !hasClock &&
            lineHasDate &&
            linePureDateTime &&
            !lineHasClock &&
            _isPureDateTimeOrWeekdayLine(buf.first, now) &&
            (nextIsPureClock || i == lines.length - 1)) {
          while (buf.isNotEmpty && _isPureDateTimeOrWeekdayLine(buf.first, now)) {
            buf.removeAt(0);
          }
          hasDate = false;
        } else if (hasContent &&
            hasTrailingDateOrClock &&
            (lineHasLoc || lineHasCourseCode)) {
          flush();
        } else if (hasContent && hasLoc && lineHasLoc) {
          flush();
        } else if (hasContent && hasCourseCode && lineHasCourseCode) {
          flush();
        } else if (hasContent && hasDate && lineHasDate) {
          flush();
        } else if (!hasContent && hasDate && lineHasDate) {
          // 连续两个孤立日期且中间无任何任务内容，抛弃前一个孤立日期
          buf = <String>[];
          hasDate = false;
          hasClock = false;
          hasTrailingDateOrClock = false;
        }
      }

      buf.add(line);
      if (lineHasDate) hasDate = true;
      if (lineHasClock) hasClock = true;
      if (lineHasLoc) hasLoc = true;
      if (lineHasCourseCode) hasCourseCode = true;
      if (lineHasContent) hasContent = true;
      if (hasContent && (lineHasDate || lineHasClock)) {
        hasTrailingDateOrClock = true;
      }
    }
    flush();
    return blocks;
  }

  /// 将单个多行考试卡片块精准拼装为一条结构化草稿（自动拼接折行中文课名，剥离考场图标噪点 `0` 和 `第19周`）
  static ParsedTaskDraft? _parseCardBlock(
    List<String> blockLines,
    DateTime now, {
    TaskKind? defaultKind,
  }) {
    final cleanedLines = blockLines
        .where((l) => !_isPureWeekdayLine(l))
        .toList();
    if (cleanedLines.isEmpty) return null;

    final joinedForMeta = cleanedLines
        .map((l) => l.replaceAll(_weekBadgeRe, ' '))
        .join(' ');
    final deadline = extractDateTime(joinedForMeta, now);
    final location = extractLocation(joinedForMeta);
    final seat = extractSeatNumber(joinedForMeta);
    var courseName = extractCourseName(joinedForMeta);

    // 提取折行课程/任务名：逐行去掉纯日期/时间、考场、座号、课程编号与周次，再无空格拼接相邻中文片段
    final titleFragments = <String>[];
    for (final rawLine in cleanedLines) {
      if (_isPureDateTimeOrWeekdayLine(rawLine, now)) continue;
      var frag = rawLine.replaceAll(_weekBadgeRe, '');
      frag = frag.replaceAll(_courseCodeRe, '');
      frag = frag.replaceAll(
        RegExp(r'20\d{2}\s*[-/.年]\s*\d{1,2}\s*[-/.月]\s*\d{1,2}\s*[日号]?'),
        ' ',
      );
      frag = frag.replaceAll(RegExp(r'\d{1,2}\s*月\s*\d{1,2}\s*[日号]?'), ' ');
      frag = frag.replaceAll(
        RegExp(r'\d{1,2}\s*[:：]\s*\d{2}(?:\s*[-~～至]\s*\d{1,2}\s*[:：]\s*\d{2})?'),
        ' ',
      );
      if (location != null) {
        final spacedLoc = location.split('').map(RegExp.escape).join(r'\s*');
        frag = frag.replaceAll(
          RegExp('(?:^|\\s)[0oO◎●•·]?\\s*$spacedLoc|$spacedLoc'),
          ' ',
        );
      }
      if (seat != null) {
        frag = frag.replaceAll(
          RegExp('(?:座位号?|座号)?\\s*[:：]?\\s*${RegExp.escape(seat)}'),
          ' ',
        );
      }
      frag = frag.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (frag.isNotEmpty) {
        titleFragments.add(frag);
      }
    }

    final stitchedTitleRaw = _stitchWrappedFragments(titleFragments);
    final hasTimeRange = RegExp(
      r'\d{1,2}\s*[:：]\s*\d{2}\s*[-~～至]\s*\d{1,2}\s*[:：]\s*\d{2}',
    ).hasMatch(joinedForMeta);
    final isAssignment = _assignmentKeywords.any((k) => joinedForMeta.contains(k));
    final isExam = _examKeywords.any((k) => joinedForMeta.contains(k)) ||
        (location != null && (seat != null || hasTimeRange)) ||
        (defaultKind == TaskKind.exam && !isAssignment);
    final kind = isExam
        ? TaskKind.exam
        : (isAssignment ? TaskKind.assignment : (defaultKind ?? TaskKind.manual));

    final cleanTitle = _buildCleanTitle(
      text: stitchedTitleRaw.isNotEmpty ? stitchedTitleRaw : joinedForMeta,
      courseName: courseName,
      location: location,
      seat: seat,
      kind: kind,
    );

    if (cleanTitle.isEmpty || _isPureDateTimeOrWeekdayLine(cleanTitle, now)) {
      return null;
    }

    if (courseName == null && (isExam || location != null)) {
      courseName = _inferTableCourseName(cleanTitle);
    }

    return ParsedTaskDraft(
      title: cleanTitle,
      kind: kind,
      courseName: courseName,
      deadline: deadline,
      location: location,
      seatNumber: seat,
      note: null,
    );
  }

  /// 相邻两段分别为中文结尾和中文开头时（如 OCR 折行的 "军" + "事理论"），无缝拼接为 "军事理论"
  static String _stitchWrappedFragments(List<String> fragments) {
    if (fragments.isEmpty) return '';
    final cjkEnd = RegExp(r'[\u4e00-\u9fa5]$');
    final cjkStart = RegExp(r'^[\u4e00-\u9fa5]');
    final sb = StringBuffer(fragments.first);
    for (var i = 1; i < fragments.length; i++) {
      final prev = sb.toString();
      final curr = fragments[i];
      if (cjkEnd.hasMatch(prev) && cjkStart.hasMatch(curr)) {
        sb.write(curr);
      } else {
        sb.write(' ');
        sb.write(curr);
      }
    }
    return sb.toString().trim();
  }

  static bool _looksLikeTableHeader(String line, DateTime now) {
    final headerHits =
        _tableHeaderKeywords.where((k) => line.contains(k)).length;
    if (headerHits >= 2 && extractDateTime(line, now) == null) {
      return true;
    }
    return false;
  }

  static bool _isStandaloneRowIndex(String line) {
    return RegExp(r'^(?:[\(（]\d{1,3}[\)）]|\d{1,3}[.、)\）]?)$').hasMatch(line);
  }

  static bool _isStandaloneChatTimestamp(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return false;
    // 考试时间段（14:00-15:30）不是聊天时间戳
    if (_timeRangeRe.hasMatch(trimmed)) return false;
    // 必须包含单个 HH:MM 时刻
    if (!RegExp(r'(?<!\d)\d{1,2}\s*[:：]\s*\d{2}(?!\d)').hasMatch(trimmed)) {
      return false;
    }
    // 含截止/提交/考试词则不是纯时间戳
    if (RegExp(r'前|截止|截至|提交|上交|交|考|到期|DDL|ddl').hasMatch(trimmed)) {
      return false;
    }
    var rest = trimmed;
    rest = rest.replaceAll(
      RegExp(r'20\d{2}\s*[-/.年]\s*\d{1,2}\s*[-/.月]\s*\d{1,2}\s*[日号]?'),
      '',
    );
    rest = rest.replaceAll(RegExp(r'\d{1,2}\s*月\s*\d{1,2}\s*[日号]?'), '');
    rest = rest.replaceAll(
      RegExp(r'(?<![\d\-/])\d{1,2}[-/]\d{1,2}(?![\d\-/])'),
      '',
    );
    rest = rest.replaceAll(
      RegExp(r'(?:本周|这周|下周|上周)?(?:周|星期|礼拜)[一二三四五六日天]'),
      '',
    );
    rest = rest.replaceAll(
      RegExp(r'昨天|前天|今天|上午|早上|早晨|清晨|中午|下午|午后|晚上|夜里|凌晨|半夜'),
      '',
    );
    rest = rest.replaceAll(RegExp(r'(?<!\d)\d{1,2}\s*[:：]\s*\d{2}(?!\d)'), '');
    rest = rest.replaceAll(RegExp(r'[\s,，.。:：()（）\[\]【】\-/·]'), '');
    return rest.isEmpty;
  }

  static bool _looksLikeChatProse(String line) {
    if (RegExp(r'[，,。；;！？!?]').hasMatch(line) && line.length >= 8) {
      return true;
    }
    return RegExp(
      r'同学们|各位同学|大家好|请大家|请把|请将|请于|请按时|请及时|请务必|@所有人|助教|老师|学姐|学长|邮箱|按时发送|作业|议论文|实验报告|交到|发到|发至|发送到|提交',
    ).hasMatch(line);
  }

  static bool _looksLikeStructuredExamCard(List<String> lines) {
    final hasConversationalSentence = lines.any(
      (l) => RegExp(r'[，。！？]').hasMatch(l) && l.length >= 12,
    );
    if (hasConversationalSentence) return false;
    final hasCardMarker = lines.any(
      (l) =>
          _courseCodeRe.hasMatch(l) ||
          _weekBadgeRe.hasMatch(l) ||
          _timeRangeRe.hasMatch(l),
    );
    if (hasCardMarker) return true;
    final hasLocAndSeat = lines.any((l) => extractLocation(l) != null) &&
        lines.any((l) => extractSeatNumber(l) != null);
    return hasLocAndSeat;
  }

  static List<String> _filterChatTimestampLines(
    List<String> lines,
    DateTime now,
  ) {
    if (lines.length < 2) return lines;
    final isExamCard = _looksLikeStructuredExamCard(lines);
    final kept = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_isStandaloneChatTimestamp(line)) {
        if (RegExp(r'昨天|前天').hasMatch(line)) {
          continue;
        }
        if (!isExamCard) {
          final hasFollowingChatOrTask = lines.skip(i + 1).any(
                (l) =>
                    _looksLikeChatProse(l) ||
                    (_hasSubstance(l, now) && extractDateTime(l, now) != null),
              );
          if (hasFollowingChatOrTask) {
            continue;
          }
        }
      }
      kept.add(line);
    }
    return kept.isNotEmpty ? kept : lines;
  }

  /// 判断单行是否为多气泡聊天中的“仅补充截止时间/提交方式”的续句，避免把单次作业拆成多张卡片
  static bool _isDeadlineContinuationLine(String line) {
    if (extractLocation(line) != null ||
        extractSeatNumber(line) != null ||
        extractCourseName(line) != null ||
        _courseCodeRe.hasMatch(line) ||
        _timeRangeRe.hasMatch(line)) {
      return false;
    }
    if (_examKeywords.any((k) => line.contains(k))) return false;
    final hasDistinctTaskNoun = RegExp(
      r'实验报告|课程论文|课程设计|大作业|小测|测验|答辩|汇报|问卷|PPT|材料|实验|报告|论文|作业',
    ).hasMatch(line);
    if (hasDistinctTaskNoun) return false;
    return _deadlineIntentRe.hasMatch(line);
  }

  static String _stripNonDeadlineContext(String text) {
    return text.replaceAll(_nonDeadlineContextRe, ' ');
  }

  static String? _inferTableCourseName(String cleanTitle) {
    var candidate = cleanTitle
        .replaceAll(
          RegExp(r'(?:期末|期中|补考|缓考)?(?:考试|机考|笔试|随堂考|开卷|闭卷)$'),
          '',
        )
        .trim();
    candidate = candidate
        .replaceAll(RegExp(r'^[《【]|[\》】]$'), '')
        .trim();
    if (candidate.length >= 2 &&
        candidate.length <= 24 &&
        !RegExp(r'[，,。；;！？!?]').hasMatch(candidate)) {
      return candidate;
    }
    return null;
  }

  /// 提取日期与时间，支持绝对日期（含点分日期）、中文月日、今天/明天/后天、本周X/下周X及中文口语时间
  static DateTime? extractDateTime(String text, DateTime now) {
    final sanitized = _stripNonDeadlineContext(text);

    // 只在同一行内优先处理明确的改期，避免将旧日期和新时刻拼在一起。
    final changes = RegExp(
      r'(?:^|[，,。；;\s]|现|已)(?:延期至|延至|改为|调整至|推迟到|延长至)\s*[:：]?\s*',
    ).allMatches(sanitized);
    if (changes.isNotEmpty) {
      final replacement = sanitized.substring(changes.last.end);
      final revised = _extractSingleDateTime(replacement, now);
      if (revised != null) return revised;
    }
    // “今天 18:00 发布，明天 21:00 截止”只取截止段。
    final publishParts = sanitized.split(RegExp(r'[\r\n，,；;。！!]'));
    if (publishParts.length > 1 && publishParts.any((p) => p.contains('发布'))) {
      final targets = publishParts.where(
        (p) => (p.contains('截止') || p.contains('截至')) && !p.contains('发布'),
      );
      if (targets.length == 1) {
        final due = _extractSingleDateTime(targets.single, now);
        if (due != null) return due;
      }
    }

    // 多句/多气泡通知：优先从明确带有截止/提交/考试意图的分句或整句中提取时间，避免误抓前文背景日期
    final clauses = sanitized
        .split(RegExp(r'[\r\n。！!；;，,]'))
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
    if (clauses.length > 1) {
      for (final clause in clauses) {
        if (!_deadlineIntentRe.hasMatch(clause)) continue;
        final dt = _extractSingleDateTime(clause, now);
        if (dt != null) return dt;
      }
    }

    final sentences = sanitized
        .split(RegExp(r'[\r\n。！!；;]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (sentences.length > 1) {
      for (final sentence in sentences) {
        if (!_deadlineIntentRe.hasMatch(sentence)) continue;
        final dt = _extractSingleDateTime(sentence, now);
        if (dt != null) return dt;
      }
    }

    return _extractSingleDateTime(sanitized, now);
  }

  static DateTime? _extractSingleDateTime(String text, DateTime now) {
    final parsedClock = _extractClockTime(text);
    final hour = parsedClock?.$1;
    final minute = parsedClock?.$2;

    final int defaultHour;
    final int defaultMinute;
    if (hour != null) {
      defaultHour = hour;
      defaultMinute = minute ?? 0;
    } else if (text.contains('上课前')) {
      defaultHour = 8;
      defaultMinute = 0;
    } else if (text.contains('中午前') || text.contains('中午')) {
      defaultHour = 12;
      defaultMinute = 0;
    } else {
      defaultHour = 23;
      defaultMinute = 59;
    }

    // 1. YYYY-MM-DD / YYYY/MM/DD / YYYY.MM.DD / YYYY年MM月DD日
    final ymd =
        RegExp(r'(20\d{2})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})\s*[日号]?')
            .firstMatch(text);
    if (ymd != null) {
      final y = int.parse(ymd.group(1)!);
      final m = int.parse(ymd.group(2)!);
      final d = int.parse(ymd.group(3)!);
      return _checkedDate(y, m, d, defaultHour, defaultMinute);
    }

    // 2. MM月DD日（支持后跟 (周五) / （星期五））或 MM-DD / MM/DD / M.D
    final mdCn = RegExp(r'(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]?').firstMatch(text);
    if (mdCn != null) {
      final m = int.parse(mdCn.group(1)!);
      final d = int.parse(mdCn.group(2)!);
      return _resolveMonthDay(now, m, d, defaultHour, defaultMinute);
    }

    final mdSlash =
        RegExp(r'(?<![\d\-/])(\d{1,2})[-/](\d{1,2})(?![\d\-/])').firstMatch(text);
    if (mdSlash != null) {
      final m = int.parse(mdSlash.group(1)!);
      final d = int.parse(mdSlash.group(2)!);
      if (_isValidMonthDay(m, d)) {
        return _resolveMonthDay(now, m, d, defaultHour, defaultMinute);
      }
    }

    // 点分短日期：1.8 08:30 / 01.08 14:30（排除版本号 v1.8、小数成绩/学分 3.5分、IP 192.168.1.1）
    final mdDot = RegExp(
      r'(?<![\d.vV第])(\d{1,2})\.(\d{1,2})(?![\d.%分学元倍万千小时GMBKmgbk])',
    ).firstMatch(text);
    if (mdDot != null) {
      final m = int.parse(mdDot.group(1)!);
      final d = int.parse(mdDot.group(2)!);
      if (_isValidMonthDay(m, d)) {
        return _resolveMonthDay(now, m, d, defaultHour, defaultMinute);
      }
    }

    // 3. 今天 / 明天 / 后天 / 大后天
    if (text.contains('大后天')) {
      final d = now.add(const Duration(days: 3));
      return DateTime(d.year, d.month, d.day, defaultHour, defaultMinute);
    }
    if (text.contains('后天') || text.contains('后晚')) {
      final d = now.add(const Duration(days: 2));
      return DateTime(d.year, d.month, d.day, defaultHour, defaultMinute);
    }
    if (text.contains('明天') || text.contains('明晚') || text.contains('明早')) {
      final d = now.add(const Duration(days: 1));
      return DateTime(d.year, d.month, d.day, defaultHour, defaultMinute);
    }
    if (text.contains('今天') || text.contains('今晚') || text.contains('今早')) {
      return DateTime(now.year, now.month, now.day, defaultHour, defaultMinute);
    }

    // 4. 本周X / 这周X / 下周X / 下星期X / 周X / 星期X / 礼拜X
    final weekMatch =
        RegExp(r'(本周|这周|下周|本|这|下)?(?:周|星期|礼拜)([一二三四五六日天])')
            .firstMatch(text);
    if (weekMatch != null) {
      final prefix = weekMatch.group(1) ?? '';
      final targetWeekday = _weekdayFromCn(weekMatch.group(2)!);
      final monday = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: now.weekday - 1));
      var target = monday.add(Duration(days: targetWeekday - 1));
      if (prefix == '下' || prefix == '下周') {
        target = target.add(const Duration(days: 7));
      } else if (prefix.isEmpty &&
          target.isBefore(DateTime(now.year, now.month, now.day))) {
        target = target.add(const Duration(days: 7));
      }
      return DateTime(
        target.year,
        target.month,
        target.day,
        defaultHour,
        defaultMinute,
      );
    }

    return null;
  }

  /// 提取明确的时间点或时间段起点：08:30-10:30 / 14:30~16:30 / 24:00 / 今晚12点 / 今晚24点 / 明晚8点半 / 下午两点 / 八点半
  static (int, int)? _extractClockTime(String text) {
    // 1. 数字 HH:MM（取时间段起点）
    final hhmm = RegExp(r'(?<!\d)(\d{1,2})\s*[:：]\s*(\d{2})(?!\d)').firstMatch(text);
    if (hhmm != null) {
      final rawH = int.tryParse(hhmm.group(1)!);
      final rawM = int.tryParse(hhmm.group(2)!);
      if (rawH != null && rawM != null) {
        if (rawH == 24 && rawM == 0) {
          return (23, 59);
        }
        if (rawH >= 0 && rawH <= 23 && rawM >= 0 && rawM <= 59) {
          final period = RegExp(
            r'(凌晨|下午|午后|晚上|今晚|明晚|后晚|夜里|半夜|午夜|(?<!最)晚)\s*$',
          ).firstMatch(text.substring(0, hhmm.start))?.group(1);
          if (period == '凌晨') return (rawH == 12 ? 0 : rawH, rawM);
          if (period != null) {
            if (rawH >= 1 && rawH < 12) return (rawH + 12, rawM);
            if (rawH == 12 && period != '下午' && period != '午后') {
              return rawM == 0 ? (23, 59) : (0, rawM);
            }
          }
          return (rawH, rawM);
        }
      }
    }

    // 2. 中文口语时刻（支持阿拉伯数字与中文数字：今晚12点 / 今晚24点 / 明晚8点半 / 下午两点 / 十二点 / 九点一刻）
    final cnClockRe = RegExp(
      r'(上午|早上|早晨|清晨|明早|今早|凌晨|中午|下午|午后|晚上|今晚|明晚|后晚|夜里|半夜|午夜|晚)?'
      r'\s*([0-9]{1,2}|[零〇一二两三四五六七八九十]{1,3})\s*点'
      r'(?:\s*(半|一刻|三刻)|(?:\s*([0-9]{1,2}|[零〇一二两三四五六七八九十]{1,3})\s*分?))?',
    );

    final hasContextEvening =
        RegExp(r'今晚|明晚|后晚|晚上|夜里|半夜|午夜').hasMatch(text) &&
            !RegExp(r'上午|早上|早晨|清晨|明早|今早|凌晨|中午|下午|午后').hasMatch(text);

    for (final match in cnClockRe.allMatches(text)) {
      final rawPeriod = match.group(1) ?? '';
      final hourToken = match.group(2)!;
      final specialMin = match.group(3);
      final minToken = match.group(4);

      // 规避非时间表达，如 “快一点提交”、“注意一点”、“有一点”
      if (hourToken == '一' &&
          rawPeriod.isEmpty &&
          specialMin == null &&
          minToken == null) {
        continue;
      }

      var h = _parseChineseOrArabicInt(hourToken);
      if (h == null || h < 0 || h > 24) continue;

      int m = 0;
      if (specialMin == '半') {
        m = 30;
      } else if (specialMin == '一刻') {
        m = 15;
      } else if (specialMin == '三刻') {
        m = 45;
      } else if (minToken != null) {
        final parsedMin = _parseChineseOrArabicInt(minToken);
        if (parsedMin != null && parsedMin >= 0 && parsedMin <= 59) {
          m = parsedMin;
        }
      }

      // 24点统一归一化为 23:59
      if (h == 24) {
        return (23, 59);
      }

      final isEveningPeriod = const {
        '晚上',
        '今晚',
        '明晚',
        '后晚',
        '夜里',
        '半夜',
        '午夜',
        '晚',
      }.contains(rawPeriod);
      final isAfternoonPeriod = rawPeriod == '下午' || rawPeriod == '午后';

      // 今晚12点 / 晚上12点 / 晚十二点 / 半夜12点 -> 当天 23:59
      if (h == 12 && m == 0 && (isEveningPeriod || (rawPeriod.isEmpty && hasContextEvening))) {
        return (23, 59);
      }
      if (h == 12 && rawPeriod == '凌晨') {
        return (0, m);
      }
      if ((isAfternoonPeriod || isEveningPeriod || (rawPeriod.isEmpty && hasContextEvening)) &&
          h >= 1 &&
          h < 12) {
        h += 12;
      }

      return (h.clamp(0, 23), m.clamp(0, 59));
    }

    return null;
  }

  static int? _parseChineseOrArabicInt(String token) {
    final trimmed = token.trim();
    if (trimmed.isEmpty) return null;
    final arabic = int.tryParse(trimmed);
    if (arabic != null) return arabic;

    const digits = <String, int>{
      '零': 0,
      '〇': 0,
      '一': 1,
      '二': 2,
      '两': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
    };

    if (trimmed == '十') return 10;
    if (trimmed.contains('十')) {
      final parts = trimmed.split('十');
      if (parts.length != 2) return null;
      final tens = parts[0].isEmpty ? 1 : digits[parts[0]];
      final ones = parts[1].isEmpty ? 0 : digits[parts[1]];
      if (tens == null || ones == null) return null;
      return tens * 10 + ones;
    }

    // 处理如 “零五” 或单字 “八”、“两”
    if (trimmed.length == 2 &&
        (trimmed[0] == '零' || trimmed[0] == '〇') &&
        digits.containsKey(trimmed[1])) {
      return digits[trimmed[1]];
    }
    if (trimmed.length == 1) {
      return digits[trimmed];
    }
    return null;
  }

  static bool _isValidMonthDay(int month, int day) {
    return month >= 1 && month <= 12 && day >= 1 && day <= 31;
  }

  // Dart 的 DateTime 会把 2 月 30 日进位到 3 月，宁可留给用户补填。
  static DateTime? _checkedDate(int y, int m, int d, int h, int min) {
    if (!_isValidMonthDay(m, d)) return null;
    final date = DateTime(y, m, d, h, min);
    return date.month == m && date.day == d ? date : null;
  }

  static DateTime? _resolveMonthDay(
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
    return _checkedDate(year, month, day, hour, minute);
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

  static const _campusPattern =
      r'(?:(?:江安|望江|华西|东区|西区|南区|北区|南校区|北校区|东校区|西校区|新校区|老校区|本部)(?:校区)?\s*)?';

  /// 提取教室/考场地点（支持川大江安/望江/华西及通用高校教学楼命名，兼容 B座B303 与分列空格）
  static String? extractLocation(String text) {
    // 1. 高置信度：校区 + 常见高校教学楼/综合楼/基教/实验楼 + 座/区/栋 + 房间号（含 B座B303 / A座A204）
    final known = RegExp(
      '($_campusPattern'
      r'(?:一教|二教|三教|四教|五教|六教|七教|八教|九教|十教|东教|西教|南教|北教|主教|新教|老教|'
      r'基础教学楼|基教|综合楼|文科楼|理科楼|实验楼|实训楼|公共教学楼|逸夫楼|明德楼|博学楼|致远楼|机房|计算中心)'
      r'\s*[A-Za-z]?(?:座|区|栋|楼)?\s*[-－]?\s*[A-Za-z]?\d{2,4}[A-Za-z]?)',
    ).firstMatch(text);
    if (known != null) {
      return known.group(1)?.replaceAll(RegExp(r'\s+'), '').trim();
    }

    // 2. 通用楼栋后缀（如 信息楼B201、明理馆305）
    final generic = RegExp(
      '($_campusPattern'
      r'[\u4e00-\u9fa5A-Za-z0-9]{1,5}(?:教学楼|实验楼|综合楼|办公楼|信息楼|科技楼|教研楼|楼|馆|中心)'
      r'\s*[A-Za-z]?(?:座|区|栋|楼)?\s*[-－]?\s*[A-Za-z]?\d{2,4}[A-Za-z]?)',
    ).firstMatch(text);
    if (generic != null) {
      return generic.group(1)?.replaceAll(RegExp(r'\s+'), '').trim();
    }

    // 3. 显式标签（考场/考试地点/地点/教室：xxx）
    final roomTag =
        RegExp(r'(?:考场|考试地点|地点|教室)\s*[:：]\s*([^\s，,。；;]{2,24})')
            .firstMatch(text);
    return roomTag?.group(1)?.trim();
  }

  /// 提取座位号（支持 座位18 / 座位18号 / 第18座 / 18号座 / 独立 18号 / 川大考场分区座号 中16、左8）
  static String? extractSeatNumber(String text) {
    final explicit =
        RegExp(r'(?:座位号?|座号|机位号?|座次)\s*[:：]?\s*第?\s*([前中后左右A-Za-z]?\d{1,3})\s*[号座]?')
            .firstMatch(text);
    if (explicit != null) {
      final raw = explicit.group(1)!;
      return RegExp(r'^\d+$').hasMatch(raw) ? '$raw号' : raw;
    }

    final seatWithWord = RegExp(r'第\s*(\d{1,3})\s*座').firstMatch(text);
    if (seatWithWord != null) return '${seatWithWord.group(1)}号';

    final shortSeat =
        RegExp(r'(?<!\d)(\d{1,3})(?:号座|座(?!\d))').firstMatch(text);
    if (shortSeat != null) return '${shortSeat.group(1)}号';

    // 匹配高校考场分区座号（如川大江安综合楼常见的 中16 / 左12 / 右8 / 前5 / 后3）
    final directionalSeat = RegExp(
      r'(?<![\u4e00-\u9fa5A-Za-z0-9])([前中后左右]\s*\d{1,3})(?![\d月日号年点分秒楼教座室班周天小])',
    ).firstMatch(text);
    if (directionalSeat != null) {
      return directionalSeat.group(1)!.replaceAll(RegExp(r'\s+'), '');
    }

    // 先剔除中文日期中的“X月X号”再匹配独立的“18号”座位号
    final withoutMonthDay =
        text.replaceAll(RegExp(r'\d{1,2}\s*月\s*\d{1,2}\s*号'), ' ');
    final standaloneNum = RegExp(
      r'(?<![\d月\-/.年])(\d{1,3})号(?![楼教院班前交提截考上下晚早中点分秒:：])',
    ).firstMatch(withoutMonthDay);
    if (standaloneNum != null) return '${standaloneNum.group(1)}号';

    return null;
  }

  /// 提取课程名（优先《书名号》、【方括号】或“课程：xxx”标注）
  static String? extractCourseName(String text) {
    final book = RegExp(r'《([^》]{2,24})》').firstMatch(text);
    if (book != null) return book.group(1)?.trim();

    final bracket = RegExp(r'【([^】]{2,20})】').firstMatch(text);
    if (bracket != null) {
      final candidate = bracket.group(1)!.trim();
      if (!candidate.contains('通知') &&
          !candidate.contains('提醒') &&
          !candidate.contains('公告')) {
        return candidate;
      }
    }

    final labeled =
        RegExp(r'(?:课程名称|课程名|课程|科目)\s*[:：]\s*([^\s，,。；;]{2,24})')
            .firstMatch(text);
    if (labeled != null) return labeled.group(1)?.trim();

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
    // 去掉显式日期（含点分日期、中文月日、括号星期）、时间段、地点、座位、行号，提炼主体标题
    cleaned = cleaned.replaceAll(
      RegExp(r'20\d{2}\s*[-/.年]\s*\d{1,2}\s*[-/.月]\s*\d{1,2}\s*[日号]?'),
      ' ',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'\d{1,2}\s*月\s*\d{1,2}\s*[日号]?'),
      ' ',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'[\(（]\s*(?:周|星期)[一二三四五六日天]\s*[\)）]'),
      ' ',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'(?<![\d.vV第])\d{1,2}\.\d{1,2}(?![\d.%分学元倍万千小时GMBKmgbk])'),
      ' ',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'\d{1,2}\s*[:：]\s*\d{2}(?:\s*[-~～至]\s*\d{1,2}\s*[:：]\s*\d{2})?'),
      ' ',
    );
    if (location != null) {
      cleaned = cleaned.replaceAll(location, ' ');
      // 兼容 OCR 分列导致的校区与楼栋间空格及行首定位图标误识别成的 0/O（如 “0江安综合楼B座B303”）
      final spacedLocationPattern = location
          .split('')
          .map(RegExp.escape)
          .join(r'\s*');
      cleaned = cleaned.replaceAll(
        RegExp('(?:^|\\s)[0oO◎●•·]?\\s*$spacedLocationPattern|$spacedLocationPattern'),
        ' ',
      );
    }
    if (seat != null) {
      cleaned = cleaned.replaceAll(
        RegExp('(?:座位号?|座号)?\\s*[:：]?\\s*${RegExp.escape(seat)}'),
        ' ',
      );
      final digits = RegExp(r'^\d+').firstMatch(seat)?.group(0);
      if (digits != null) {
        cleaned = cleaned.replaceAll(
          RegExp('(?:座位号?|座号|机位号?|座次)\\s*[:：]?\\s*第?\\s*$digits\\s*[号座]?'),
          ' ',
        );
        cleaned = cleaned.replaceAll(RegExp('第\\s*$digits\\s*座'), ' ');
        cleaned = cleaned.replaceAll(RegExp('(?<!\\d)$digits(?:号座|座|号)'), ' ');
      }
    }
    cleaned = cleaned.replaceAll(_courseCodeRe, ' ');
    cleaned = cleaned.replaceAll(_weekBadgeRe, ' ');
    // 去掉行首表序号（如 "1 ", "2. ", "3、", "(1) "）及孤立标签残留
    cleaned = cleaned.replaceAll(
      RegExp(r'^\s*(?:[\(（]\d{1,3}[\)）]\s*|\d{1,3}[、.)\）]\s*|\d{1,3}\s+)'),
      '',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'(?:考场|考试地点|地点|教室|座位号?|座号|校区)\s*[:：]?\s*(?=\s|$)'),
      ' ',
    );

    // 去掉微信/QQ/钉钉群通知常见寒暄与客套废话，保留重点
    cleaned = cleaned.replaceAll(RegExp(r'@(?:所有人|全体成员|全体同学)\s*'), ' ');
    cleaned = cleaned.replaceAll(
      RegExp(
        r'(?:各位同学|同学们|大家)(?:大家好|早上好|下午好|晚上好|好|注意|请注意|辛苦)?[！!，,：:\s]*',
      ),
      ' ',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'(?:【?(?:紧急通知|重要通知|温馨提示|作业提醒|考试提醒|通知|提醒)】?\s*[:：]?)'),
      ' ',
    );
    cleaned = cleaned.replaceAll(
      RegExp(
        r'(?:本周|这周|下周)?(?:周|星期)[一二三四五六日天](?:上午|早上|中午|下午|晚上|晚)?(?:上课前|前|之前|截止)?',
      ),
      ' ',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'(?:今天|今晚|明天|明晚|后天|大后天)(?:上午|早上|中午|下午|晚上|晚)?(?:\d{1,2}点半?|[一二两三四五六七八九十]{1,3}点半?)?(?:前|之前|截止)?'),
      ' ',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'(?:请大家|请各位|请务必|请及时|请按时|请注意|请记得|务必|记得|不要忘记|别忘了)'),
      ' ',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'[，,。；;！!]?\s*(?:逾期.*|过期不候.*|请互相转告.*|互相转告.*|收到请回复.*|谢谢(?:大家|配合)?.*)$'),
      '',
    );
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();

    // 当清洗后仍较长（> 20 字）时，主动提炼核心任务短语作为精炼标题
    if (cleaned.length > 20) {
      final focused = _extractFocusedPhrase(cleaned, courseName: courseName);
      if (focused != null && focused.isNotEmpty) {
        return focused;
      }
    }

    // 清理首尾标点
    cleaned = cleaned.replaceAll(RegExp(r'^[，,。；;：:！!、\s把将在到]+'), '');
    cleaned = cleaned.replaceAll(RegExp(r'[，,。；;：:！!、\s]+$'), '');

    if (cleaned.isEmpty) {
      if (courseName != null) {
        return kind == TaskKind.exam ? '$courseName 考试' : '$courseName 待办';
      }
      return text.length > 22 ? '${text.substring(0, 22)}…' : text;
    }
    if (cleaned.length > 24) {
      return '${cleaned.substring(0, 24)}…';
    }
    return cleaned;
  }

  /// 从长通知中抽取精炼核心任务词（6~18 字），避免整段群通知塞进标题
  static String? _extractFocusedPhrase(String text, {String? courseName}) {
    final noParens = text.replaceAll(RegExp(r'[\(（][^\)）]{2,30}[\)）]'), '');

    final actionObj = RegExp(
      r'(?:提交|上交|交|完成|上传|填报|参加|进行)\s*(?:一下)?\s*([^，,。；;！!？?]{2,20}?(?:期末考试|期中考试|实验报告|课程论文|课程设计|大作业|小测|测验|作业|论文|PPT|汇报|答辩|问卷|机考|笔试|打卡|报告|材料|考试))',
    ).firstMatch(noParens);
    if (actionObj != null) {
      var phrase = actionObj.group(1)!.trim();
      phrase = phrase.replaceAll(RegExp(r'^[把将]'), '').trim();
      if (courseName != null) {
        phrase = phrase.replaceAll('《$courseName》', '').trim();
      }
      if (phrase.length >= 2 && phrase.length <= 22) {
        return phrase;
      }
    }

    final nounHit = RegExp(
      r'((?:第[一二三四五六七八九十\d]+[章讲次节周]?)?[^\s，,。；;！!？?把将请到在]{0,12}(?:期末考试|期中考试|实验报告|课程论文|课程设计|大作业|小测|测验|作业|论文|答辩|汇报|问卷|机考|笔试))',
    ).firstMatch(noParens);
    if (nounHit != null) {
      var phrase = nounHit.group(1)!.trim();
      if (courseName != null) {
        phrase = phrase.replaceAll('《$courseName》', '').trim();
      }
      if (phrase.length >= 2 && phrase.length <= 22) {
        return phrase;
      }
    }

    return null;
  }

  /// 从冗长通知中提炼要点备注（提交方式、文件格式/命名、开闭卷等），控制在 45 字以内
  static String? _buildConciseNote({
    required String text,
    required String title,
    required String? courseName,
    required bool fromTableRow,
  }) {
    if (fromTableRow) return null;
    final points = <String>[];

    // 1. 提交渠道
    final channelMatch = RegExp(
      r'(?:提交到|上交到|交到|上传至|上传到|发到|发至|交至)\s*([^\s，,。；;！!]{2,14})',
    ).firstMatch(text);
    if (channelMatch != null) {
      points.add('交至${channelMatch.group(1)}');
    } else if (text.contains('纸质版')) {
      points.add('纸质版');
    }

    // 2. 格式 / 命名要求
    final formatMatch = RegExp(
      r'(?:PDF|Word|zip|压缩包|学号[\+＋\-_]?姓名|姓名[\+＋\-_]?学号)',
      caseSensitive: false,
    ).allMatches(text);
    for (final m in formatMatch) {
      final token = m.group(0)!.trim();
      if (!points.any((p) => p.toLowerCase() == token.toLowerCase())) {
        points.add(token);
      }
    }

    // 3. 考试形式
    for (final kw in const ['开卷', '闭卷', '半开卷', '可带计算器', '带学生证', '带一卡通']) {
      if (text.contains(kw)) points.add(kw);
    }

    if (points.isNotEmpty) {
      final joined = points.take(4).join(' · ');
      return joined.length > 48 ? '${joined.substring(0, 48)}…' : joined;
    }

    // 若未命中结构化要点且原文明显比标题长，只保留去除寒暄后的短摘录
    if (text.length <= title.length + 8) return null;
    var shortRaw = text
        .replaceAll(RegExp(r'@(?:所有人|全体成员|全体同学)\s*'), '')
        .replaceAll(RegExp(r'^(?:各位同学|同学们)(?:大家好|好|注意)?[！!，,：\s]*'), '')
        .trim();
    if (shortRaw == title || shortRaw.isEmpty) return null;
    return shortRaw.length > 48 ? '${shortRaw.substring(0, 48)}…' : shortRaw;
  }
}
