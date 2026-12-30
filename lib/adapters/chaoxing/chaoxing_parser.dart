import 'dart:convert';

import 'package:html/parser.dart' as html_parser;

import '../../core/models/course_file.dart';
import '../../core/models/course_item.dart';
import '../../core/models/grade_item.dart';
import '../../core/models/task_item.dart';

class ChaoxingCourseTokens {
  const ChaoxingCourseTokens({
    required this.enc,
    required this.openc,
    required this.workEnc,
    required this.examEnc,
  });

  final String enc;
  final String openc;
  final String workEnc;
  final String examEnc;
}

class ChaoxingProgress {
  const ChaoxingProgress({required this.completed, required this.total});
  final int completed;
  final int total;
}

class ChaoxingWorkParseResult {
  const ChaoxingWorkParseResult({
    required this.tasks,
    required this.gradeStubs,
  });

  final List<TaskItem> tasks;
  final List<GradeItem> gradeStubs;
}

/// 超星学习通纯只读解析器（无网络副作用，100% 离线可单测）。
/// 所有选择器与正则均基于 2026 年实测线上页面结构校验通过。
class ChaoxingParser {
  ChaoxingParser._();

  /// 解析 `mycourse/backclazzdata?view=json` 课程列表
  static List<CourseItem> parseCourseList(String jsonBody, {DateTime? now}) {
    final decoded = jsonDecode(jsonBody);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('课程列表响应格式异常');
    }
    if (decoded['result'] != 1) {
      final msg = decoded['msg']?.toString() ?? 'Cookie 已失效或未登录';
      throw FormatException('学习通接口返回异常: $msg');
    }

    final channels = decoded['channelList'];
    if (channels is! List) return const [];

    final courses = <CourseItem>[];
    final seenIds = <String>{};

    for (final ch in channels) {
      if (ch is! Map<String, dynamic>) continue;
      final content = ch['content'];
      if (content is! Map<String, dynamic>) continue;
      final courseWrapper = content['course'];
      if (courseWrapper is! Map<String, dynamic>) continue;
      final courseData = courseWrapper['data'];
      if (courseData is! List || courseData.isEmpty) continue;
      final c0 = courseData.first;
      if (c0 is! Map<String, dynamic>) continue;

      final courseId = c0['id']?.toString() ?? '';
      final clazzId = content['id']?.toString() ?? '';
      if (courseId.isEmpty || clazzId.isEmpty) continue;

      final stableId = 'chaoxing:$courseId:$clazzId';
      if (!seenIds.add(stableId)) continue;

      final cpi = (content['cpi'] ?? ch['cpi'] ?? '').toString();
      final name = (c0['name'] ?? '').toString().trim();
      final teacher = (c0['teacherfactor'] ?? '').toString().trim();

      courses.add(
        CourseItem(
          id: stableId,
          platform: 'chaoxing',
          courseId: courseId,
          clazzId: clazzId,
          cpi: cpi,
          name: name.isEmpty ? '未命名课程' : name,
          teacher: teacher,
          lastSyncedAt: now,
        ),
      );
    }

    return courses;
  }

  /// 兜底解析桌面端 `mooc2-ans/visit/courses/list` HTML 课程卡片（当 backclazzdata 返回空时自动启用）
  static List<CourseItem> parseCourseListHtml(String html, {DateTime? now}) {
    final doc = html_parser.parse(html);
    final cards = doc.querySelectorAll('li.course, div.course');
    final courses = <CourseItem>[];
    final seenIds = <String>{};

    for (final card in cards) {
      final courseId = (card.attributes['courseid'] ??
              card.querySelector('input.courseId')?.attributes['value'] ??
              '')
          .trim();
      final clazzId = (card.attributes['clazzid'] ??
              card.querySelector('input.clazzId')?.attributes['value'] ??
              '')
          .trim();
      final cpi = (card.attributes['personid'] ??
              card.querySelector('input.cpi')?.attributes['value'] ??
              '')
          .trim();
      if (courseId.isEmpty || clazzId.isEmpty) continue;

      final stableId = 'chaoxing:$courseId:$clazzId';
      if (!seenIds.add(stableId)) continue;

      final nameEl = card.querySelector('.course-name') ??
          card.querySelector('h3 a') ??
          card.querySelector('.color1');
      final teacherEl = card.querySelector('p[title]') ??
          card.querySelector('.line2') ??
          card.querySelector('.color2');

      final name = (nameEl?.attributes['title'] ?? nameEl?.text ?? '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final teacher = (teacherEl?.attributes['title'] ?? teacherEl?.text ?? '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      courses.add(
        CourseItem(
          id: stableId,
          platform: 'chaoxing',
          courseId: courseId,
          clazzId: clazzId,
          cpi: cpi,
          name: name.isEmpty ? '未命名课程' : name,
          teacher: teacher,
          lastSyncedAt: now,
        ),
      );
    }
    return courses;
  }

  /// 第三层兜底：解析旧版 `mooc1.chaoxing.com/visit/courses/list` 页面中的课程链接
  static List<CourseItem> parseCourseListLegacyHtml(
    String html, {
    DateTime? now,
  }) {
    final doc = html_parser.parse(html);
    final links = doc.querySelectorAll('a[href*="courseid="], a[href*="courseId="]');
    final courses = <CourseItem>[];
    final seenIds = <String>{};

    for (final a in links) {
      final href = (a.attributes['href'] ?? '').trim();
      final uri = Uri.tryParse(href.startsWith('http') ? href : 'https://mooc1.chaoxing.com$href');
      if (uri == null) continue;

      final courseId =
          uri.queryParameters['courseid'] ?? uri.queryParameters['courseId'] ?? '';
      final clazzId =
          uri.queryParameters['clazzid'] ?? uri.queryParameters['clazzId'] ?? '';
      final cpi = uri.queryParameters['cpi'] ?? '';
      if (courseId.isEmpty || clazzId.isEmpty) continue;

      final stableId = 'chaoxing:$courseId:$clazzId';
      if (!seenIds.add(stableId)) continue;

      final name = (a.attributes['title'] ?? a.text)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (name.isEmpty) continue;

      courses.add(
        CourseItem(
          id: stableId,
          platform: 'chaoxing',
          courseId: courseId,
          clazzId: clazzId,
          cpi: cpi,
          name: name,
          teacher: '',
          lastSyncedAt: now,
        ),
      );
    }
    return courses;
  }

  /// 从 `stucoursemiddle` 跳转后的课程页 HTML 一次提取 4 个只读令牌
  static ChaoxingCourseTokens parseCourseTokens(String html) {
    return ChaoxingCourseTokens(
      enc: _extractToken(html, 'enc'),
      openc: _extractToken(html, 'openc'),
      workEnc: _extractToken(html, 'workEnc'),
      examEnc: _extractToken(html, 'examEnc'),
    );
  }

  /// 从跳转页提取 cpi（当课程列表兜底接口缺少 cpi 时补全）
  static String extractCpiFromHtml(String html) => _extractToken(html, 'cpi');

  static String _extractToken(String html, String field) {
    final p1 = RegExp(
      '(?:id|name)=["\']$field["\'][^>]*value=["\']([^"\']*)["\']',
      caseSensitive: false,
    ).firstMatch(html);
    if (p1 != null && (p1.group(1)?.isNotEmpty ?? false)) return p1.group(1)!;

    final p2 = RegExp(
      'value=["\']([^"\']*)["\'][^>]*(?:id|name)=["\']$field["\']',
      caseSensitive: false,
    ).firstMatch(html);
    if (p2 != null && (p2.group(1)?.isNotEmpty ?? false)) return p2.group(1)!;

    final js = RegExp(
      '\\b$field\\s*[:=]\\s*["\']([A-Za-z0-9_\\-]{6,64})["\']',
    ).firstMatch(html);
    if (js != null && (js.group(1)?.isNotEmpty ?? false)) return js.group(1)!;

    return '';
  }

  /// 解析 `mooc2/work/list` 或 `mooc2/exam/list` 页面
  static ChaoxingWorkParseResult parseWorkOrExamList({
    required String html,
    required CourseItem course,
    required TaskKind kind,
    required DateTime now,
  }) {
    final doc = html_parser.parse(html);
    var listItems = doc.querySelectorAll('div.bottomList ul li');
    if (listItems.isEmpty) {
      listItems = doc.querySelectorAll('ul li[onclick]');
    }

    final tasks = <TaskItem>[];
    final gradeStubs = <GradeItem>[];

    for (var i = 0; i < listItems.length; i++) {
      final li = listItems[i];
      final titleEl =
          li.querySelector('p.overHidden2') ?? li.querySelector('.right-content p');
      final statusEl = li.querySelector('p.status');
      final timeEl = li.querySelector('div.time');

      final rawTitle = (titleEl?.text ?? li.text).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (rawTitle.isEmpty) continue;

      final statusText = (statusEl?.text ?? '').trim();
      var status = _mapStatus(statusText);
      final rawTimeText = (timeEl?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
      final deadline = parseCountdownOrDate(rawTimeText, now);
      final isGreyClosedIcon = li.innerHtml.contains('icon-zy-g') ||
          li.innerHtml.contains('icon-ks-g');

      String? deadlineLabel;
      if (rawTimeText.isNotEmpty) {
        deadlineLabel = rawTimeText;
      } else if (deadline == null) {
        // 学习通 mooc2 列表页：进行中的限时作业一定会显示「剩余…」，
        // 没有 div.time 且已结束/已完成/已过期/灰标未交的条目均属于已结束作业
        if (status == TaskStatus.completed) {
          deadlineLabel = '已结束';
        } else if (status == TaskStatus.expired) {
          deadlineLabel = '已结束';
        } else if (status == TaskStatus.submitted) {
          deadlineLabel = '已结束 · 待批阅';
        } else if (status == TaskStatus.pending &&
            (isGreyClosedIcon || statusText.contains('未交'))) {
          status = TaskStatus.expired;
          deadlineLabel = '已结束（未交）';
        }
      }

      final dataUrl = (li.attributes['data'] ?? '').trim();
      final resolvedUrl = _resolveChaoxingUrl(dataUrl);
      final uri = resolvedUrl != null ? Uri.tryParse(resolvedUrl) : null;

      final itemKey = uri?.queryParameters['workId'] ??
          uri?.queryParameters['examId'] ??
          uri?.queryParameters['taskrefId'] ??
          'idx_${rawTitle.hashCode}';
      final answerId = uri?.queryParameters['answerId'];

      final prefix = kind == TaskKind.exam ? 'exam' : 'work';
      final stableId = 'chaoxing:$prefix:${course.courseId}:$itemKey';

      tasks.add(
        TaskItem(
          id: stableId,
          title: rawTitle,
          kind: kind,
          source: TaskSource.chaoxing,
          status: status,
          courseId: course.id,
          courseName: course.name,
          deadline: deadline,
          deadlineLabel: deadlineLabel,
          externalUrl: resolvedUrl,
          rawAnswerId: answerId,
          updatedAt: now,
        ),
      );

      // 已完成或待批阅的作业，同时登记到「成绩与批阅」清单（详情按需惰性拉取）
      if (kind == TaskKind.assignment &&
          (status == TaskStatus.completed || status == TaskStatus.submitted)) {
        gradeStubs.add(
          GradeItem(
            taskId: stableId,
            courseId: course.id,
            courseName: course.name,
            title: rawTitle,
            statusLabel: statusText.isEmpty ? status.label : statusText,
            detailUrl: resolvedUrl,
            cachedAt: now,
          ),
        );
      }
    }

    return ChaoxingWorkParseResult(tasks: tasks, gradeStubs: gradeStubs);
  }

  /// 解析 `mooc2/work/view` 已完成作业详情页中的得分、满分、等级/评级、作答时间与教师批语
  static GradeItem parseGradeDetail({
    required String html,
    required GradeItem stub,
    required DateTime now,
  }) {
    final doc = html_parser.parse(html);
    final plain = doc.body?.text.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';

    double? fullScore;
    final fullMatch = RegExp(r'满分\s*[:：]\s*(\d+(?:\.\d+)?)').firstMatch(plain);
    if (fullMatch != null) {
      fullScore = double.tryParse(fullMatch.group(1)!);
    }

    String? timeRange;
    final timeMatch = RegExp(
      r'作答时间\s*[:：]\s*((?:\d{4}-)?\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2}\s*至\s*(?:\d{4}-)?\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})',
    ).firstMatch(plain);
    if (timeMatch != null) {
      timeRange = timeMatch.group(1)?.trim();
    }

    double? score;

    // 截取「作业总览头部」纯文本（在第一大题/第一小题/我的答案之前），彻底隔离单题分值与单题得分干扰
    final bodyBoundary = RegExp(
      r'(?:^|\s)(?:一[.、]|1\.\s*[\(（]|我的答案\s*[:：]|正确答案\s*[:：])',
    ).firstMatch(plain);
    final headerPlain =
        bodyBoundary != null ? plain.substring(0, bodyBoundary.start) : plain;

    bool isValidTotalScore(double? v) {
      if (v == null || v < 0) return false;
      if (fullScore != null && fullScore > 0 && v > fullScore) return false;
      return true;
    }

    // 1. 最准确来源：超星头部「作答时间: ... 至 ... 80 分」（实测多题作业下此处始终是整份作业总分）
    final totalAfterTime = RegExp(
      r'作答时间\s*[:：]\s*(?:\d{4}-)?\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2}\s*至\s*(?:\d{4}-)?\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2}\s+(\d+(?:\.\d+)?)\s*分',
    ).firstMatch(headerPlain);
    if (totalAfterTime != null) {
      final candidate = double.tryParse(totalAfterTime.group(1)!);
      if (isValidTotalScore(candidate)) {
        score = candidate;
      }
    }

    // 2. 仅从「非题目容器」的顶部总分 DOM 节点读取（跳过 .questionLi/.mark_item/.TiMu 内的单题 .mark_score）
    if (score == null) {
      bool isInsideQuestionBlock(dynamic node) {
        var cur = node.parent;
        while (cur != null) {
          final cls = (cur.attributes['class'] ?? '').toString();
          if (cls.contains('questionLi') ||
              cls.contains('mark_item') ||
              cls.contains('TiMu') ||
              cls.contains('mark_answer') ||
              cls.contains('stem_answer')) {
            return true;
          }
          cur = cur.parent;
        }
        return false;
      }

      const headerScoreSelectors = [
        '.resultNum',
        '.finalScore',
        '.stuScore',
        '.scoreNum',
        '.score_num',
        '.mark_title .num',
        '.infoHead .num',
        '.totalScore',
        '.mark_score',
      ];
      for (final sel in headerScoreSelectors) {
        final candidates = doc.querySelectorAll(sel);
        for (final el in candidates) {
          if (isInsideQuestionBlock(el)) continue;
          final numMatch = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(el.text);
          if (numMatch == null) continue;
          final candidate = double.tryParse(numMatch.group(1)!);
          if (isValidTotalScore(candidate)) {
            score = candidate;
            break;
          }
        }
        if (score != null) break;
      }
    }

    // 3. 头部文本兜底（严格限定在 headerPlain，绝不读取单题的「我的答案：50分」或单题「得分：50分」）
    if (score == null) {
      final totalScoreMatch = RegExp(
        r'作答时间\s*[:：][^分]{4,120}?\s(\d+(?:\.\d+)?)\s*分',
      ).firstMatch(headerPlain);
      if (totalScoreMatch != null) {
        final candidate = double.tryParse(totalScoreMatch.group(1)!);
        if (isValidTotalScore(candidate)) score = candidate;
      }
    }
    if (score == null) {
      final fallbackScore = RegExp(
        r'(?:最终成绩|作业成绩|总成绩|总得分|总分|成绩)\s*[:：]?\s*(\d+(?:\.\d+)?)\s*分',
      ).firstMatch(headerPlain);
      if (fallbackScore != null) {
        final candidate = double.tryParse(fallbackScore.group(1)!);
        if (isValidTotalScore(candidate)) score = candidate;
      }
    }
    if (score == null) {
      final afterFull = RegExp(
        r'满分\s*[:：]\s*\d+(?:\.\d+)?[^分]{0,120}?\s(\d+(?:\.\d+)?)\s*分',
      ).firstMatch(headerPlain);
      if (afterFull != null) {
        final candidate = double.tryParse(afterFull.group(1)!);
        if (isValidTotalScore(candidate)) score = candidate;
      }
    }

    // 兼容等级制评分（优/良/中/及格/不及格 或 A/A-/B+/B/C/D）
    String? ratingLabel;
    final ratingMatch = RegExp(
      r'(?:评级|等级|成绩等级|最终成绩)\s*[:：]?\s*([A-F][+-]?|优秀|良好|中等|及格|不及格|优|良|中|差)',
    ).firstMatch(plain);
    if (ratingMatch != null) {
      ratingLabel = ratingMatch.group(1)?.trim();
    }

    // 提取教师批语 / 作业批语
    String? comment;
    final commentMatch = RegExp(
      r'(?:教师批语|作业批语)\s*[:：]\s*(.+?)(?=\s*(?:一\.|二\.|作答记录|正确答案|我的答案|提示|$))',
    ).firstMatch(plain);
    if (commentMatch != null) {
      final extracted = commentMatch.group(1)?.trim();
      if (extracted != null && extracted.isNotEmpty) {
        comment = extracted;
      }
    }

    final resolvedStatus = (score != null || ratingLabel != null)
        ? '已出分'
        : (plain.contains('等待教师批阅') ? '待批阅' : stub.statusLabel);

    return stub.copyWith(
      statusLabel: resolvedStatus,
      score: score,
      fullScore: fullScore,
      ratingLabel: ratingLabel,
      teacherComment: comment,
      timeRangeText: timeRange,
      cachedAt: now,
    );
  }

  /// 解析 `studentcourse` 页面中的任务点进度：`已完成任务点: <span>6</span>/9`
  static ChaoxingProgress? parseTaskPointProgress(String html) {
    final m = RegExp(
      r'已完成任务点:\s*<span[^>]*>(\d+)</span>\s*/\s*(\d+)',
    ).firstMatch(html);
    if (m == null) return null;
    final completed = int.tryParse(m.group(1)!) ?? 0;
    final total = int.tryParse(m.group(2)!) ?? 0;
    return ChaoxingProgress(completed: completed, total: total);
  }

  /// 解析 `coursedata/stu-datalist` 根目录文件清单，并按 `dataId` 自动去重
  static List<CourseFileItem> parseCourseFiles({
    required String html,
    required CourseItem course,
  }) {
    final regex = RegExp(r"toOpen\('([^']*)','([^']*)',(\d+)");
    final seenDataIds = <String>{};
    final items = <CourseFileItem>[];

    for (final m in regex.allMatches(html)) {
      final encodedName = m.group(1) ?? '';
      final fileType = m.group(2) ?? '';
      final dataId = m.group(3) ?? '';
      if (dataId.isEmpty || !seenDataIds.add(dataId)) continue;

      String decodedName;
      try {
        decodedName = Uri.decodeComponent(encodedName).trim();
      } catch (_) {
        decodedName = encodedName.trim();
      }
      if (decodedName.isEmpty) continue;

      final isFolder = fileType == 'afolder';
      items.add(
        CourseFileItem(
          id: 'chaoxing:file:${course.courseId}:$dataId',
          courseId: course.id,
          dataId: dataId,
          name: decodedName,
          fileType: isFolder ? '文件夹' : fileType.toUpperCase(),
          isFolder: isFolder,
          openUrl:
              'https://mooc2-ans.chaoxing.com/mooc2-ans/coursedata/stu-datalist?courseid=${course.courseId}&clazzid=${course.clazzId}&cpi=${course.cpi}&ut=s&dataId=$dataId',
        ),
      );
    }

    return items;
  }

  /// 将「剩余67小时57分钟」「剩余2天3小时」「截止 2026-12-30 23:59」等文本转换为绝对 DateTime
  static DateTime? parseCountdownOrDate(String text, DateTime now) {
    if (text.isEmpty) return null;

    // 1. 相对倒计时：剩余 X天 Y小时 Z分钟
    if (text.contains('剩余')) {
      final days =
          int.tryParse(RegExp(r'(\d+)\s*天').firstMatch(text)?.group(1) ?? '') ?? 0;
      final hours =
          int.tryParse(RegExp(r'(\d+)\s*小时').firstMatch(text)?.group(1) ?? '') ?? 0;
      final mins =
          int.tryParse(RegExp(r'(\d+)\s*分钟').firstMatch(text)?.group(1) ?? '') ?? 0;
      if (days > 0 || hours > 0 || mins > 0) {
        return now.add(Duration(days: days, hours: hours, minutes: mins));
      }
    }

    // 2. 绝对日期：2026-12-30 23:59 或 2027.01.05 23:59
    final fullDate = RegExp(
      r'(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:\s+(\d{1,2}):(\d{2}))?',
    ).firstMatch(text);
    if (fullDate != null) {
      return _checkedDate(
        int.parse(fullDate.group(1)!),
        int.parse(fullDate.group(2)!),
        int.parse(fullDate.group(3)!),
        int.tryParse(fullDate.group(4) ?? '23') ?? 23,
        int.tryParse(fullDate.group(5) ?? '59') ?? 59,
      );
    }

    // 3. 无年份短日期：01-05 23:59 / 01/05 23:59 / 01.05 23:59（10~12月跨年到次年1~3月）
    final shortDate = RegExp(
      r'(\d{1,2})[-/.](\d{1,2})\s+(\d{1,2}):(\d{2})',
    ).firstMatch(text);
    if (shortDate != null) {
      final month = int.parse(shortDate.group(1)!);
      final day = int.parse(shortDate.group(2)!);
      var year = now.year;
      if (now.month >= 10 && month <= 3) year += 1;
      return _checkedDate(
        year,
        month,
        day,
        int.parse(shortDate.group(3)!),
        int.parse(shortDate.group(4)!),
      );
    }

    // 4. 中文无年份短日期：1月5日 23:59 / 01月05日
    final cnShortDate = RegExp(
      r'(\d{1,2})\s*月\s*(\d{1,2})(?:(?:\s*[日号]\s*|\s+)(\d{1,2})\s*[:：]\s*(\d{2})|(?:\s*[日号])?)',
    ).firstMatch(text);
    if (cnShortDate != null) {
      final month = int.parse(cnShortDate.group(1)!);
      final day = int.parse(cnShortDate.group(2)!);
      var year = now.year;
      if (now.month >= 10 && month <= 3) year += 1;
      return _checkedDate(
        year,
        month,
        day,
        int.tryParse(cnShortDate.group(3) ?? '23') ?? 23,
        int.tryParse(cnShortDate.group(4) ?? '59') ?? 59,
      );
    }

    return null;
  }

  static DateTime? _checkedDate(int y, int m, int d, int h, int min) {
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final date = DateTime(y, m, d, h.clamp(0, 23), min.clamp(0, 59));
    return date.month == m && date.day == d ? date : null;
  }

  static TaskStatus _mapStatus(String statusText) {
    if (statusText.contains('未交') || statusText.contains('未做') || statusText.contains('待做')) {
      return TaskStatus.pending;
    }
    if (statusText.contains('待批阅') || statusText.contains('待批改')) {
      return TaskStatus.submitted;
    }
    if (statusText.contains('已完成') || statusText.contains('已交') || statusText.contains('已结束')) {
      return TaskStatus.completed;
    }
    if (statusText.contains('过期') || statusText.contains('缺交')) {
      return TaskStatus.expired;
    }
    return TaskStatus.pending;
  }

  static String? _resolveChaoxingUrl(String raw) {
    if (raw.isEmpty) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    if (raw.startsWith('/')) return 'https://mooc1.chaoxing.com$raw';
    return null;
  }
}
