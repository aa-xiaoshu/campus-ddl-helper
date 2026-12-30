import '../../core/models/course_item.dart';
import '../../core/models/grade_item.dart';
import '../../core/models/task_item.dart';
import '../../services/chinese_notice_parser.dart';

class ZhihuishuPageSnapshot {
  const ZhihuishuPageSnapshot({
    required this.courses,
    required this.drafts,
    this.grades = const [],
  });

  final List<CourseItem> courses;
  final List<ParsedTaskDraft> drafts;
  final List<GradeItem> grades;
}

/// 智慧树 / 知到「用户主动点击本页提取」安全解析器。
/// 零 AES 密钥、零私有接口调用：只解析用户在官方 WebView 里肉眼可见的已渲染页面文本。
class ZhihuishuParser {
  ZhihuishuParser._();

  static final _progressPctRegex = RegExp(
    r'(?:学习进度|总进度|视频进度|课程进度|完成进度|观看进度|进度)\s*[:：]?\s*(\d{1,3}(?:\.\d+)?)\s*%',
  );
  static final _progressFracRegex = RegExp(
    r'(?:已完成|完成|学习进度|视频进度|任务点|进度)\s*[:：]?\s*(\d+)\s*/\s*(\d+)',
  );

  static final _relDaysRegex = RegExp(
    r'(?:距离?(?:截止|结束)还有|距(?:截止|结束)还剩|剩余|还剩|剩)\s*(\d+)\s*天(?:\s*(\d+)\s*(?:小时|时))?(?:\s*(\d+)\s*分(?:钟)?)?',
  );
  static final _relHoursRegex = RegExp(
    r'(?:距离?(?:截止|结束)还有|距(?:截止|结束)还剩|剩余|还剩|剩)\s*(\d+)\s*(?:小时|时)(?:\s*(\d+)\s*分(?:钟)?)?',
  );
  static final _relSuffixDaysRegex = RegExp(
    r'还有\s*(\d+)\s*天(?:\s*(\d+)\s*(?:小时|时))?\s*(?:截止|结束)',
  );
  static final _dateTokenRegex = RegExp(
    r'(?:20\d{2}[-/.年]\d{1,2}[-/.月]\d{1,2}[日号]?|\d{1,2}月\d{1,2}[日号]?|(?<!\d)\d{1,2}[-/.]\d{1,2}(?!\d))(?:\s+\d{1,2}\s*[:：]\s*\d{2})?',
  );
  static final _mdDotRegex = RegExp(r'(?<!\d)(\d{1,2})\.(\d{1,2})(?!\d)');

  static final _explicitScoreRegex = RegExp(
    r'(?:最终得分|总成绩|得分|成绩|分数)\s*[:：]?\s*(\d+(?:\.\d+)?)\s*(?:/\s*(\d+(?:\.\d+)?)|分)?',
  );
  static final _fullScoreHintRegex = RegExp(r'(?:满分|总分)\s*[:：]?\s*(\d+(?:\.\d+)?)');
  static final _inlinePointRegex =
      RegExp(r'(?<!满分)(?<!总分)(?<!共)(?<!\d)(\d{1,3}(?:\.\d+)?)\s*(?<!学)分');

  /// 从官方课程列表 / 翻转课 / 作业考试页的可视文本中提取课程进度、DDL 与可见成绩
  static ZhihuishuPageSnapshot parseVisibleText({
    required String visibleText,
    required String pageUrl,
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final isHike = pageUrl.contains('hike.zhihuishu.com');
    final defaultCourseLabel = isHike ? '知到翻转课' : '知到 / 智慧树';

    final lines = visibleText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final courses = <CourseItem>[];
    final seenCourseNames = <String>{};

    // 1. 识别可视课程卡片（兼容 总进度 85% / 学习进度：60% / 视频进度 90% / 已完成 12/20）
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final fracMatch = _progressFracRegex.firstMatch(line);
      final pctMatch = _progressPctRegex.firstMatch(line);
      if (pctMatch == null && fracMatch == null) continue;

      final matchStart = fracMatch != null && pctMatch != null
          ? (fracMatch.start < pctMatch.start ? fracMatch.start : pctMatch.start)
          : (fracMatch?.start ?? pctMatch!.start);

      String? candidateName;
      final inlinePrefix = line.substring(0, matchStart).trim();
      if (_looksLikeCourseTitle(inlinePrefix)) {
        candidateName = inlinePrefix;
      } else {
        for (var back = 1; back <= 4 && i - back >= 0; back++) {
          final prev = lines[i - back];
          if (_looksLikeCourseTitle(prev)) {
            candidateName = prev;
            break;
          }
        }
      }
      if (candidateName == null || !seenCourseNames.add(candidateName)) {
        continue;
      }

      int completed = 0;
      int total = 100;
      if (fracMatch != null) {
        completed = int.tryParse(fracMatch.group(1)!) ?? 0;
        total = int.tryParse(fracMatch.group(2)!) ?? 0;
      } else if (pctMatch != null) {
        completed = (double.tryParse(pctMatch.group(1)!)?.round() ?? 0)
            .clamp(0, 100);
        total = 100;
      }

      final key = candidateName.hashCode.abs().toString();
      courses.add(
        CourseItem(
          id: 'zhihuishu:$key',
          platform: 'zhihuishu',
          courseId: key,
          clazzId: key,
          cpi: pageUrl,
          name: candidateName,
          teacher: defaultCourseLabel,
          completedTasks: completed,
          totalTasks: total,
          lastSyncedAt: refNow,
        ),
      );
    }

    final singleCourseName =
        courses.length == 1 ? courses.first.name : defaultCourseLabel;
    final singleCourseId =
        courses.length == 1 ? courses.first.id : 'zhihuishu:page';

    // 2. 识别页面中可见的作业 / 章节测试 / 期末考试截止时间行
    final drafts = <ParsedTaskDraft>[];
    final seenDraftKeys = <String>{};

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_isNonDeadlineDateLine(line)) continue;

      final hasExplicitCue = _hasDeadlineCue(line);
      final hasTaskCue = _hasTaskKeyword(line) ||
          (i > 0 && _hasTaskKeyword(lines[i - 1]));
      if (!hasExplicitCue && !hasTaskCue) continue;

      final deadline = extractZhihuishuDeadline(line, refNow);
      if (deadline == null) continue;

      var title = _extractTaskTitleFromDeadlineLine(line);
      if (title.length < 2) {
        title = _findNearbyTaskTitle(lines, i) ?? '知到待办';
      }

      final isExam = title.contains('考试') ||
          title.contains('期末') ||
          title.contains('期中') ||
          line.contains('考试');
      final key = '$title@${deadline.millisecondsSinceEpoch}';
      if (!seenDraftKeys.add(key)) continue;

      drafts.add(
        ParsedTaskDraft(
          title: title.length > 36 ? '${title.substring(0, 36)}…' : title,
          kind: isExam ? TaskKind.exam : TaskKind.assignment,
          courseName: singleCourseName,
          deadline: deadline,
          note: line,
        ),
      );
    }

    // 3. 识别页面中可见的已批阅分数与已提交状态（得分 95 / 成绩：88分 / 已提交）
    final grades = <GradeItem>[];
    final seenGradeTitles = <String>{};

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_progressPctRegex.hasMatch(line) || _progressFracRegex.hasMatch(line)) {
        continue;
      }

      final explicitMatch = _explicitScoreRegex.firstMatch(line);
      final hasSubmittedTag =
          line.contains('已提交') || line.contains('待批阅') || line.contains('已批阅');
      final inlinePointMatch = (explicitMatch == null &&
              (hasSubmittedTag || _hasTaskKeyword(line)))
          ? _inlinePointRegex.firstMatch(line)
          : null;

      if (explicitMatch == null && inlinePointMatch == null && !hasSubmittedTag) {
        continue;
      }

      double? score;
      double? fullScore;
      int matchStart = line.length;

      if (explicitMatch != null) {
        score = double.tryParse(explicitMatch.group(1)!);
        if (explicitMatch.group(2) != null) {
          fullScore = double.tryParse(explicitMatch.group(2)!);
        }
        matchStart = explicitMatch.start;
      } else if (inlinePointMatch != null) {
        score = double.tryParse(inlinePointMatch.group(1)!);
        matchStart = inlinePointMatch.start;
      } else {
        final idxSubmitted = line.indexOf('已提交');
        final idxPending = line.indexOf('待批阅');
        final idxGraded = line.indexOf('已批阅');
        final candidates = [idxSubmitted, idxPending, idxGraded]
            .where((idx) => idx >= 0)
            .toList();
        if (candidates.isNotEmpty) {
          candidates.sort();
          matchStart = candidates.first;
        }
      }

      if (fullScore == null) {
        final fullMatch = _fullScoreHintRegex.firstMatch(line);
        if (fullMatch != null) {
          fullScore = double.tryParse(fullMatch.group(1)!);
        }
      }

      // 从当前行前缀或前 1~2 行回溯作业/测验标题
      var title = line
          .substring(0, matchStart)
          .replaceAll(RegExp(r'(?:已提交|待批阅|已批阅|已完成|查看详情|去查看).*'), '')
          .replaceAll(RegExp(r'[:：|｜\-—\s]+$'), '')
          .trim();

      if (!_looksLikeTaskTitle(title)) {
        title = _findNearbyTaskTitle(lines, i) ?? '';
      }
      if (!_looksLikeTaskTitle(title)) continue;

      final cleanTitle =
          title.length > 36 ? '${title.substring(0, 36)}…' : title;
      if (!seenGradeTitles.add(cleanTitle)) continue;

      final statusLabel = score != null
          ? '已出分'
          : (line.contains('待批阅') ? '待批阅' : '已提交');

      grades.add(
        GradeItem(
          taskId: 'zhihuishu:grade:${cleanTitle.hashCode.abs()}',
          courseId: singleCourseId,
          courseName: singleCourseName,
          title: cleanTitle,
          statusLabel: statusLabel,
          score: score,
          fullScore: fullScore,
          detailUrl: pageUrl,
          cachedAt: refNow,
        ),
      );
    }

    return ZhihuishuPageSnapshot(
      courses: courses,
      drafts: drafts,
      grades: grades,
    );
  }

  /// 解析智慧树 / 翻转课常见日期与倒计时格式：
  /// - `2027.01.05 23:59`、`2027/01/05`、`01-05 23:59`、`01.05 23:59`
  /// - `剩余X天X小时`、`距离截止还有X天`
  /// - 起止时间区间（非考试单日时段时优先取截止日期）
  static DateTime? extractZhihuishuDeadline(String line, DateTime refNow) {
    // 1. 相对倒计时：剩余X天X小时 / 距离截止还有X天 / 还有X天截止
    final relDays = _relDaysRegex.firstMatch(line);
    if (relDays != null) {
      final days = int.tryParse(relDays.group(1)!) ?? 0;
      final hours = int.tryParse(relDays.group(2) ?? '0') ?? 0;
      final mins = int.tryParse(relDays.group(3) ?? '0') ?? 0;
      if (days > 0 || hours > 0 || mins > 0) {
        return refNow.add(Duration(days: days, hours: hours, minutes: mins));
      }
    }

    final relSuffix = _relSuffixDaysRegex.firstMatch(line);
    if (relSuffix != null) {
      final days = int.tryParse(relSuffix.group(1)!) ?? 0;
      final hours = int.tryParse(relSuffix.group(2) ?? '0') ?? 0;
      if (days > 0 || hours > 0) {
        return refNow.add(Duration(days: days, hours: hours));
      }
    }

    final relHours = _relHoursRegex.firstMatch(line);
    if (relHours != null) {
      final hours = int.tryParse(relHours.group(1)!) ?? 0;
      final mins = int.tryParse(relHours.group(2) ?? '0') ?? 0;
      if (hours > 0 || mins > 0) {
        return refNow.add(Duration(hours: hours, minutes: mins));
      }
    }

    // 2. 起止日期区间（如 2027.01.01 00:00 ~ 2027.01.05 23:59）：作业区间优先取后者为截止日
    final dateMatches = _dateTokenRegex.allMatches(line).toList();
    if (dateMatches.length >= 2 && !line.contains('考试时间')) {
      final lastToken = dateMatches.last.group(0)!;
      final lastDt = _parseSingleDateToken(lastToken, refNow);
      if (lastDt != null) return lastDt;
    }

    // 3. 标准日期时间（含 YYYY.MM.DD / YYYY/MM/DD / YYYY-MM-DD / MM-DD HH:MM / 中文日期）
    final standard = ChineseNoticeParser.extractDateTime(line, refNow);
    if (standard != null) return standard;

    // 4. 点分无年份短日期（如 01.05 23:59）
    final mdDot = _mdDotRegex.firstMatch(line);
    if (mdDot != null) {
      final m = int.tryParse(mdDot.group(1)!) ?? 0;
      final d = int.tryParse(mdDot.group(2)!) ?? 0;
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        final hhmm = RegExp(r'(\d{1,2})\s*[:：]\s*(\d{2})').firstMatch(line);
        final hour = hhmm != null ? (int.tryParse(hhmm.group(1)!) ?? 23) : 23;
        final minute =
            hhmm != null ? (int.tryParse(hhmm.group(2)!) ?? 59) : 59;
        var year = refNow.year;
        if (refNow.month >= 10 && m <= 3) year += 1;
        final dt = DateTime(year, m, d, hour.clamp(0, 23), minute.clamp(0, 59));
        if (dt.month == m && dt.day == d) return dt;
      }
    }

    return null;
  }

  static DateTime? _parseSingleDateToken(String token, DateTime refNow) {
    final standard = ChineseNoticeParser.extractDateTime(token, refNow);
    if (standard != null) return standard;
    final mdDot = _mdDotRegex.firstMatch(token);
    if (mdDot != null) {
      final m = int.tryParse(mdDot.group(1)!) ?? 0;
      final d = int.tryParse(mdDot.group(2)!) ?? 0;
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        final hhmm = RegExp(r'(\d{1,2})\s*[:：]\s*(\d{2})').firstMatch(token);
        final hour = hhmm != null ? (int.tryParse(hhmm.group(1)!) ?? 23) : 23;
        final minute =
            hhmm != null ? (int.tryParse(hhmm.group(2)!) ?? 59) : 59;
        var year = refNow.year;
        if (refNow.month >= 10 && m <= 3) year += 1;
        final dt = DateTime(year, m, d, hour.clamp(0, 23), minute.clamp(0, 59));
        if (dt.month == m && dt.day == d) return dt;
      }
    }
    return null;
  }

  static bool _hasDeadlineCue(String line) =>
      line.contains('截止') ||
      line.contains('结束') ||
      line.contains('考试时间') ||
      line.contains('作答时间') ||
      line.contains('提交时间') ||
      line.contains('剩余') ||
      line.contains('还剩');

  static bool _isNonDeadlineDateLine(String line) =>
      line.contains('开课时间') ||
      line.contains('结课时间') ||
      line.contains('发布时间') ||
      line.contains('创建时间') ||
      line.contains('提交于');

  static bool _hasTaskKeyword(String line) =>
      line.contains('作业') ||
      line.contains('测验') ||
      line.contains('测试') ||
      line.contains('考试') ||
      line.contains('期末') ||
      line.contains('期中') ||
      line.contains('实验') ||
      line.contains('讨论') ||
      line.contains('报告');

  static String _extractTaskTitleFromDeadlineLine(String line) {
    var title = line;
    title = title.replaceAll(
      RegExp(r'(?:截止|结束|考试|作答|提交)时间\s*[:：]?.*'),
      '',
    );
    title = title.replaceAll(
      RegExp(r'(?:距离?(?:截止|结束)还有|距(?:截止|结束)还剩|剩余|还剩).*'),
      '',
    );
    title = title.replaceAll(
      RegExp(r'还有\s*\d+\s*天.*'),
      '',
    );
    title = title.replaceAll(_dateTokenRegex, ' ');
    title = title.replaceAll(RegExp(r'(?:截止|结束)\s*[:：]?'), ' ');
    title = title.replaceAll(RegExp(r'[\s~至\-—:：]+$'), '').trim();
    return title;
  }

  static String? _findNearbyTaskTitle(List<String> lines, int index) {
    for (var back = 1; back <= 2 && index - back >= 0; back++) {
      final candidate = lines[index - back];
      if (_looksLikeTaskTitle(candidate)) return candidate;
    }
    return null;
  }

  static bool _looksLikeTaskTitle(String line) {
    if (line.length < 2 || line.length > 48) return false;
    if (_progressPctRegex.hasMatch(line) || _progressFracRegex.hasMatch(line)) {
      return false;
    }
    if (_hasDeadlineCue(line) && _extractTaskTitleFromDeadlineLine(line).length < 2) {
      return false;
    }
    const noise = [
      '全部课程',
      '我的课程',
      '翻转课',
      '共享课',
      '学分课',
      '兴趣课',
      '去学习',
      '继续学习',
      '去完成',
      '去作答',
      '去查看',
      '查看详情',
      '未开始',
      '进行中',
      '未提交',
      '已提交',
      '待批阅',
      '已批阅',
      '已完成',
      '作业考试',
      '成绩',
      '得分',
    ];
    if (noise.contains(line)) return false;
    if (RegExp(r'^\d+(?:\.\d+)?[%分]?$').hasMatch(line)) return false;
    return true;
  }

  static bool _looksLikeCourseTitle(String line) {
    if (line.length < 2 || line.length > 40) return false;
    const noise = [
      '全部课程',
      '我的课程',
      '学分课',
      '共享课',
      '翻转课',
      '见面课',
      '兴趣课',
      '继续学习',
      '去学习',
      '作业考试',
      '学习进度',
      '总进度',
      '视频进度',
      '已完成',
      '已提交',
      '未提交',
      '待批阅',
      '未开始',
      '进行中',
      '成绩',
      '得分',
    ];
    if (noise.any(
      (n) =>
          line == n ||
          line.startsWith('进度') ||
          line.startsWith('总进度') ||
          line.startsWith('学习进度') ||
          line.startsWith('视频进度') ||
          line.startsWith('授课') ||
          line.startsWith('主讲') ||
          line.startsWith('开课') ||
          line.startsWith('结课'),
    )) {
      return false;
    }
    if (RegExp(r'^\d+(?:\.\d+)?[%分]?$').hasMatch(line)) return false;
    if (RegExp(r'^20\d{2}[-/.年]').hasMatch(line)) return false;
    return true;
  }
}
