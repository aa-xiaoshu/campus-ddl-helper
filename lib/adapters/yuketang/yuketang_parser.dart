import 'dart:convert';

import '../../core/models/course_file.dart';
import '../../core/models/course_item.dart';
import '../../core/models/grade_item.dart';
import '../../core/models/task_item.dart';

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

  /// 解析 `GET /v2/api/web/courses/list?identity=2`
  static List<CourseItem> parseCourseList(
    String jsonBody, {
    required String host,
    DateTime? now,
  }) {
    final decoded = jsonDecode(jsonBody);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('雨课堂课程列表响应格式异常');
    }
    final errcode = decoded['errcode'];
    if (errcode != null && errcode != 0) {
      throw FormatException('雨课堂接口返回异常（errcode=$errcode）：${decoded['errmsg'] ?? ''}');
    }

    final data = decoded['data'];
    final list = data is Map<String, dynamic> ? data['list'] : null;
    if (list is! List) return const [];

    final courses = <CourseItem>[];
    final seen = <String>{};

    for (final raw in list) {
      if (raw is! Map<String, dynamic>) continue;
      final classroomId = raw['classroom_id']?.toString() ?? '';
      final courseMap = raw['course'] as Map<String, dynamic>?;
      final teacherMap = raw['teacher'] as Map<String, dynamic>?;
      final courseId = courseMap?['id']?.toString() ?? classroomId;
      if (classroomId.isEmpty) continue;

      final stableId = 'yuketang:$classroomId';
      if (!seen.add(stableId)) continue;

      final courseName = (courseMap?['name'] ?? raw['name'] ?? '未命名课程').toString().trim();
      final className = (raw['name'] ?? '').toString().trim();
      final displayName = (className.isNotEmpty && className != courseName)
          ? '$courseName（$className）'
          : courseName;
      final teacherName = (teacherMap?['name'] ?? '').toString().trim();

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
  /// 雨课堂常见 actype/type：
  /// - 2 / 3 / 15: 课件 / 视频 / 慕课单元（计入资料或任务进度）
  /// - 4 / 14 / 19: 测验 / 新版作业 / 课后作业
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
    final errcode = decoded['errcode'];
    if (errcode != null && errcode != 0) {
      throw FormatException('雨课堂日志接口异常（errcode=$errcode）：${decoded['errmsg'] ?? ''}');
    }

    final data = decoded['data'];
    final activities =
        data is Map<String, dynamic> ? (data['activities'] as List?) : null;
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
      final title = (raw['title'] ?? '').toString().trim();
      if (title.isEmpty) continue;

      final coursewareId =
          (raw['courseware_id'] ?? raw['id'] ?? title.hashCode).toString();
      final deadlineMs = _toInt(raw['deadline'] ?? raw['end_time']);
      final deadline = (deadlineMs != null && deadlineMs > 1000000000)
          ? DateTime.fromMillisecondsSinceEpoch(
              deadlineMs > 1000000000000 ? deadlineMs : deadlineMs * 1000,
            )
          : null;

      final isFinished = _isActivityFinished(raw);
      final score = _toDouble(raw['score'] ?? raw['user_score']);
      final fullScore = _toDouble(raw['total_score'] ?? raw['full_score']);
      final officialUrl =
          'https://$host/v2/web/studentLog/${course.clazzId}';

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

      // 作业 / 测验 / 考试
      final isExam = type == 17 || type == 20 || title.contains('考试') || title.contains('期中') || title.contains('期末');
      final isHomework = type == 4 || type == 14 || type == 19 || isExam;
      if (!isHomework) continue;

      final stableId = 'yuketang:act:${course.clazzId}:$coursewareId';
      if (!seenTaskIds.add(stableId)) continue;

      final status = _resolveTaskStatus(
        isFinished: isFinished,
        score: score,
        deadline: deadline,
        now: now,
      );

      tasks.add(
        TaskItem(
          id: stableId,
          title: title,
          kind: isExam ? TaskKind.exam : TaskKind.assignment,
          source: TaskSource.yuketang,
          status: status,
          courseId: course.id,
          courseName: course.name,
          deadline: deadline,
          externalUrl: officialUrl,
          updatedAt: now,
        ),
      );

      // 已完成或已有分数的条目自动进入「成绩与批阅」页
      if (status.isDone || score != null) {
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

  static bool _isActivityFinished(Map<String, dynamic> raw) {
    final status = raw['status'];
    if (status == 1 || status == 2 || status == 'finished' || status == 'completed') {
      return true;
    }
    if (raw['is_finished'] == true || raw['submitted'] == true) return true;
    final doneCount = _toInt(raw['done_count']);
    final totalCount = _toInt(raw['total_count'] ?? raw['count']);
    if (doneCount != null && totalCount != null && totalCount > 0 && doneCount >= totalCount) {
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

  static int? _toInt(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  static double? _toDouble(Object? v) {
    if (v is double) return v;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }
}
