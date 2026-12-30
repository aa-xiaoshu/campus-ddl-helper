import 'dart:convert';

import '../../core/models/course_file.dart';
import '../../core/models/course_item.dart';
import '../../core/models/grade_item.dart';
import '../../core/models/task_item.dart';
import '../../services/chinese_notice_parser.dart';

class YuketangLogParseResult {
  const YuketangLogParseResult({
    required this.tasks,
    required this.gradeStubs,
    required this.files,
    required this.completedCount,
    required this.totalCount,
  });

  final List<TaskItem> tasks;
  final List<GradeItem> gradeStubs;
  final List<CourseFileItem> files;
  final int completedCount;
  final int totalCount;
}

/// 雨课堂 / 长江雨课堂 / 荷塘雨课堂纯 JSON 只读解析器（无加密、无网络副作用、100% 离线可单测）。
class YuketangParser {
  YuketangParser._();

  /// 解析课程列表 JSON，兼容以下两个官方只读接口格式：
  /// 1. `GET /v2/api/web/courses/list?identity=2`（`data.list`）
  /// 2. `GET /mooc-api/v1/lms/user/user-courses/?status=1&page=1&no_page=1&term=latest`
  ///    （长江雨课堂部分课程使用的 `data.product_list` / `data.list`）
  static List<CourseItem> parseCourseList(
    String jsonBody, {
    required String host,
    DateTime? now,
  }) {
    final decoded = jsonDecode(jsonBody);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('雨课堂课程列表响应格式异常');
    }
    _throwIfApiError(decoded, '雨课堂接口返回异常');

    final data = decoded['data'];
    final rawItems = <dynamic>[];
    if (data is Map<String, dynamic>) {
      if (data['list'] is List) {
        rawItems.addAll(data['list'] as List);
      }
      if (data['product_list'] is List) {
        rawItems.addAll(data['product_list'] as List);
      }
    } else if (data is List) {
      rawItems.addAll(data);
    }
    if (rawItems.isEmpty) return const [];

    final courses = <CourseItem>[];
    final seen = <String>{};

    for (final raw in rawItems) {
      if (raw is! Map<String, dynamic>) continue;
      final courseMap = raw['course'] is Map<String, dynamic>
          ? raw['course'] as Map<String, dynamic>
          : null;
      final teacherMap = raw['teacher'] is Map<String, dynamic>
          ? raw['teacher'] as Map<String, dynamic>
          : null;

      final classroomId = _nonEmptyId(raw['classroom_id']) ??
          _nonEmptyId(raw['classroomId']) ??
          _nonEmptyId(raw['id']) ??
          '';
      if (classroomId.isEmpty) continue;

      final stableId = 'yuketang:$classroomId';
      if (!seen.add(stableId)) continue;

      final courseId = _nonEmptyId(courseMap?['id']) ??
          _nonEmptyId(raw['course_id']) ??
          _nonEmptyId(raw['courseId']) ??
          classroomId;

      final courseName = _nonEmptyText(courseMap?['name']) ??
          _nonEmptyText(raw['course_name']) ??
          _nonEmptyText(raw['courseName']) ??
          _nonEmptyText(raw['title']) ??
          _nonEmptyText(raw['name']) ??
          '未命名课程';
      final className = _nonEmptyText(raw['classroom_name']) ??
          _nonEmptyText(raw['class_name']) ??
          _nonEmptyText(raw['className']) ??
          _nonEmptyText(raw['name']) ??
          '';
      final displayName = (className.isNotEmpty && className != courseName)
          ? '$courseName（$className）'
          : courseName;

      final teacherName = _extractTeacherName(raw, teacherMap);

      courses.add(
        CourseItem(
          id: stableId,
          platform: 'yuketang',
          courseId: courseId,
          clazzId: classroomId,
          cpi: host, // 复用 cpi 字段保存所属雨课堂域名（如 changjiang.yuketang.cn）
          name: displayName,
          teacher: teacherName,
          lastSyncedAt: now,
        ),
      );
    }

    return courses;
  }

  /// 解析 `GET /v2/api/web/logs/learn/{classroom_id}?actype=-1&page=0&offset=40&sort=-1`
  /// 雨课堂常见 type：
  /// - 2 / 3 / 15: 课件 / 视频 / 慕课单元（计入资料或任务进度）
  /// - 9 / announcement: 公告通知
  /// - 4 / 14 / 19 / 21: 测验 / 新版作业 / 课后作业 / 分组或公告类活动
  /// - 17 / 20: 考试
  static YuketangLogParseResult parseLearnLogs({
    required String jsonBody,
    required CourseItem course,
    required String host,
    required DateTime now,
  }) {
    final decoded = jsonDecode(jsonBody);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('雨课堂学习日志响应格式异常');
    }
    _throwIfApiError(decoded, '雨课堂日志接口异常');

    final data = decoded['data'];
    final activities = data is Map<String, dynamic>
        ? ((data['activities'] as List?) ?? (data['list'] as List?))
        : null;
    if (activities == null) {
      return const YuketangLogParseResult(
        tasks: [],
        gradeStubs: [],
        files: [],
        completedCount: 0,
        totalCount: 0,
      );
    }

    final tasks = <TaskItem>[];
    final grades = <GradeItem>[];
    final files = <CourseFileItem>[];
    final seenTaskIds = <String>{};
    final seenFileIds = <String>{};
    var totalUnits = 0;
    var completedUnits = 0;

    for (final raw in activities) {
      if (raw is! Map<String, dynamic>) continue;
      final type = _toInt(raw['type']);
      final rawTypeText = _extractTypeTag(raw);
      final title = (raw['title'] ?? raw['name'] ?? '').toString().trim();
      if (title.isEmpty) continue;

      final coursewareId =
          (raw['courseware_id'] ?? raw['id'] ?? title.hashCode).toString();
      final deadline = _parseDeadline(raw, now);

      final isFinished = _isActivityFinished(raw);
      final rawScore = _extractScore(raw);
      final isExplicitlyGraded = raw['is_graded'] == true ||
          raw['graded'] == true ||
          raw['score_status'] == 1;
      // 雨课堂未提交或未批改条目可能返回 -1 或默认 0；未完成且为 0 不误判为已出 0 分
      final double? score;
      if (rawScore == null || rawScore < 0) {
        score = null;
      } else if (rawScore == 0 && !isFinished && !isExplicitlyGraded) {
        score = null;
      } else {
        score = rawScore;
      }

      final rawFullScore = _toDouble(
        raw['total_score'] ?? raw['full_score'] ?? raw['max_score'],
      );
      final fullScore =
          (rawFullScore != null && rawFullScore > 0) ? rawFullScore : null;
      final officialUrl = 'https://$host/v2/web/studentLog/${course.clazzId}';

      // 课件 / 视频 / 单元 -> 计入课程任务点统计和资料入口
      if (type == 2 || type == 3 || type == 15) {
        totalUnits++;
        if (isFinished) completedUnits++;
        final fileId = 'yuketang:file:${course.clazzId}:$coursewareId';
        if (seenFileIds.add(fileId)) {
          files.add(
            CourseFileItem(
              id: fileId,
              courseId: course.id,
              dataId: coursewareId,
              name: title,
              fileType: type == 15 ? '慕课单元' : '课件',
              isFolder: false,
              openUrl: officialUrl,
            ),
          );
        }
        continue;
      }

      final titleLooksExam = _titleLooksExam(title);
      final titleLooksAnnouncement = _titleLooksAnnouncement(title);

      final isAnnouncement = type == 9 ||
          rawTypeText == 'announcement' ||
          rawTypeText == 'notice' ||
          (type == 21 && titleLooksAnnouncement);

      final isExam = !isAnnouncement &&
          (type == 17 ||
              type == 20 ||
              rawTypeText == 'exam' ||
              ((type == 4 || type == 14 || type == 19 || type == 21) &&
                  titleLooksExam));

      final isHomework = !isAnnouncement &&
          !isExam &&
          (type == 4 ||
              type == 14 ||
              type == 19 ||
              type == 21 ||
              rawTypeText == 'homework' ||
              rawTypeText == 'assignment' ||
              rawTypeText == 'quiz');

      if (!isAnnouncement && !isHomework && !isExam) continue;

      final stableId = 'yuketang:act:${course.clazzId}:$coursewareId';
      if (!seenTaskIds.add(stableId)) continue;

      final status = _resolveTaskStatus(
        isFinished: isFinished,
        score: score,
        deadline: deadline,
        now: now,
      );

      final TaskKind kind;
      if (isExam) {
        kind = TaskKind.exam;
      } else if (isHomework) {
        kind = TaskKind.assignment;
      } else {
        // 公告通知归入待办公告（TaskKind.manual），避免误入作业或成绩批阅列表
        kind = TaskKind.manual;
      }

      final note = _extractNote(raw);

      tasks.add(
        TaskItem(
          id: stableId,
          title: title,
          kind: kind,
          source: TaskSource.yuketang,
          status: status,
          courseId: course.id,
          courseName: course.name,
          deadline: deadline,
          note: note,
          externalUrl: officialUrl,
          updatedAt: now,
        ),
      );

      // 已完成或已有分数的作业/考试自动进入「成绩与批阅」页（纯公告且无分数不进入成绩页）
      if ((!isAnnouncement && status.isDone) || score != null) {
        grades.add(
          GradeItem(
            taskId: stableId,
            courseId: course.id,
            courseName: course.name,
            title: title,
            statusLabel: score != null ? '已出分' : status.label,
            score: score,
            fullScore: fullScore,
            detailUrl: officialUrl,
            cachedAt: now,
          ),
        );
      }
    }

    return YuketangLogParseResult(
      tasks: tasks,
      gradeStubs: grades,
      files: files,
      completedCount: completedUnits,
      totalCount: totalUnits,
    );
  }

  static void _throwIfApiError(Map<String, dynamic> decoded, String prefix) {
    final errcode = decoded['errcode'];
    if (errcode != null && errcode != 0) {
      throw FormatException(
        '$prefix（errcode=$errcode）：${decoded['errmsg'] ?? ''}',
      );
    }
    final code = decoded['code'];
    if (code != null && code != 0 && code != 200) {
      throw FormatException(
        '$prefix（code=$code）：${decoded['msg'] ?? decoded['errmsg'] ?? ''}',
      );
    }
  }

  static String _extractTeacherName(
    Map<String, dynamic> raw,
    Map<String, dynamic>? teacherMap,
  ) {
    final direct = _nonEmptyText(teacherMap?['name']) ??
        _nonEmptyText(raw['teacher_name']) ??
        _nonEmptyText(raw['teacherName']);
    if (direct != null) return direct;

    final teachers = raw['teachers'];
    if (teachers is List) {
      final names = <String>[];
      for (final item in teachers) {
        if (item is Map<String, dynamic>) {
          final n = _nonEmptyText(item['name']);
          if (n != null) names.add(n);
        } else if (item is String && item.trim().isNotEmpty) {
          names.add(item.trim());
        }
      }
      if (names.isNotEmpty) return names.join('、');
    }
    return '';
  }

  static String _extractTypeTag(Map<String, dynamic> raw) {
    for (final key in const ['type', 'category', 'kind', 'activity_type']) {
      final v = raw[key];
      if (v is String && v.trim().isNotEmpty) {
        final lower = v.trim().toLowerCase();
        if (int.tryParse(lower) == null) return lower;
      }
    }
    return '';
  }

  /// 依次读取 `deadline` / `end_time` / `submit_end_time`，同时兼容秒级、毫秒级时间戳及日期字符串
  static DateTime? _parseDeadline(Map<String, dynamic> raw, DateTime now) {
    for (final key in const ['deadline', 'end_time', 'submit_end_time']) {
      final v = raw[key];
      if (v == null) continue;
      if (v is String) {
        final trimmed = v.trim();
        if (trimmed.isEmpty) continue;
        final numeric = _toInt(trimmed);
        if (numeric != null) {
          final dt = _fromUnixTimestamp(numeric);
          if (dt != null) return dt;
          continue;
        }
        final parsed = DateTime.tryParse(trimmed.replaceFirst(' ', 'T'));
        if (parsed != null) return parsed;
        final fallback = ChineseNoticeParser.extractDateTime(trimmed, now);
        if (fallback != null) return fallback;
        continue;
      }
      final numeric = _toInt(v);
      if (numeric != null) {
        final dt = _fromUnixTimestamp(numeric);
        if (dt != null) return dt;
      }
    }
    return null;
  }

  static DateTime? _fromUnixTimestamp(int ts) {
    // 过滤 0 或极小无效值（2001-09-09 之前）
    if (ts <= 1000000000) return null;
    // 微秒级时间戳（16 位及以上）
    if (ts >= 100000000000000) {
      return DateTime.fromMillisecondsSinceEpoch(ts ~/ 1000);
    }
    // 毫秒级时间戳（>= 1e11）直接解析；秒级时间戳（10 位）乘以 1000
    final ms = ts >= 100000000000 ? ts : ts * 1000;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  static double? _extractScore(Map<String, dynamic> raw) {
    final direct = _toDouble(
      raw['score'] ?? raw['user_score'] ?? raw['student_score'],
    );
    if (direct != null) return direct;
    final scoreInfo = raw['score_info'];
    if (scoreInfo is Map<String, dynamic>) {
      return _toDouble(scoreInfo['score'] ?? scoreInfo['user_score']);
    }
    return null;
  }

  static String? _extractNote(Map<String, dynamic> raw) {
    for (final key in const ['content', 'description', 'summary']) {
      final t = _nonEmptyText(raw[key]);
      if (t != null) return t;
    }
    return null;
  }

  static bool _titleLooksExam(String title) =>
      title.contains('考试') ||
      title.contains('期中') ||
      title.contains('期末') ||
      title.contains('补考') ||
      title.contains('机考');

  static bool _titleLooksAnnouncement(String title) =>
      title.contains('公告') || title.contains('通知');

  static bool _isActivityFinished(Map<String, dynamic> raw) {
    final status = raw['status'];
    if (status == 1 ||
        status == 2 ||
        status == 'finished' ||
        status == 'completed' ||
        status == 'submitted') {
      return true;
    }
    if (raw['is_finished'] == true ||
        raw['submitted'] == true ||
        raw['is_submitted'] == true) {
      return true;
    }
    final doneCount = _toInt(raw['done_count']);
    final totalCount = _toInt(raw['total_count'] ?? raw['count']);
    if (doneCount != null &&
        totalCount != null &&
        totalCount > 0 &&
        doneCount >= totalCount) {
      return true;
    }
    return false;
  }

  static TaskStatus _resolveTaskStatus({
    required bool isFinished,
    required double? score,
    required DateTime? deadline,
    required DateTime now,
  }) {
    if (score != null) return TaskStatus.completed;
    if (isFinished) return TaskStatus.submitted;
    if (deadline != null && deadline.isBefore(now)) return TaskStatus.expired;
    return TaskStatus.pending;
  }

  static String? _nonEmptyId(Object? v) {
    if (v == null) return null;
    final s = v.toString().trim();
    if (s.isEmpty || s == 'null' || s == '0') return null;
    return s;
  }

  static String? _nonEmptyText(Object? v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  static int? _toInt(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  static double? _toDouble(Object? v) {
    if (v is double) return v;
    if (v is num) return v.toDouble();
    if (v is String) {
      final cleaned = v.trim().replaceAll('分', '');
      return double.tryParse(cleaned);
    }
    return null;
  }
}
