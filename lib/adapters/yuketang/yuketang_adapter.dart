import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../core/models/audit_log_entry.dart';
import '../../core/models/course_item.dart';
import '../../core/models/grade_item.dart';
import '../chaoxing/chaoxing_adapter.dart';
import '../platform_adapter.dart';
import 'yuketang_parser.dart';

/// 雨课堂站点配置（国内高校最常用长江雨课堂、标准雨课堂、荷塘雨课堂）
enum YuketangHost {
  changjiang('changjiang.yuketang.cn', '长江雨课堂（川大等多数高校）'),
  standard('www.yuketang.cn', '雨课堂标准版'),
  pro('pro.yuketang.cn', '荷塘雨课堂');

  const YuketangHost(this.domain, this.label);
  final String domain;
  final String label;

  static YuketangHost fromDomain(String? domain) {
    return YuketangHost.values.firstWhere(
      (h) => h.domain == domain,
      orElse: () => YuketangHost.changjiang,
    );
  }
}

/// 雨课堂本地只读 JSON 适配器。
/// - 仅调用官方 Web 端公开只读 JSON 接口（GET），不刷课、不代答、不代签；
/// - 自动附带 X-CSRFToken（从 Cookie 中的 csrftoken 提取）和 xtbz=ykt；
/// - 区分 HTTP 401（会话过期）与 403/429（风控熔断），全部请求落盘至本地只读审计日志。
class YuketangAdapter implements LearningPlatformAdapter {
  YuketangAdapter({
    this.host = 'changjiang.yuketang.cn',
    Duration? requestInterval,
  }) : _requestInterval = requestInterval ?? const Duration(milliseconds: 550);

  static const String desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  String host;
  final Duration _requestInterval;
  DateTime? _circuitBreakerUntil;

  @override
  String get platformId => 'yuketang';

  @override
  String get displayName => '雨课堂';

  bool get isCircuitBreakerOpen =>
      _circuitBreakerUntil != null &&
      DateTime.now().isBefore(_circuitBreakerUntil!);

  void _ensureNotTripped() {
    if (isCircuitBreakerOpen) {
      final mins =
          (_circuitBreakerUntil!.difference(DateTime.now()).inSeconds / 60)
              .ceil();
      throw RiskControlException('雨课堂触发限流熔断保护，请约 $mins 分钟后再试。');
    }
  }

  Map<String, String> _parseCookieMap(String cookieHeader) {
    final map = <String, String>{};
    for (final part in cookieHeader.split(';')) {
      final trimmed = part.trim();
      final eq = trimmed.indexOf('=');
      if (eq > 0) {
        map[trimmed.substring(0, eq).trim()] = trimmed.substring(eq + 1).trim();
      }
    }
    return map;
  }

  Future<String> _safeGetJson({
    required Uri uri,
    required String cookieHeader,
    void Function(AuditLogEntry entry)? onAudit,
    required String summary,
  }) async {
    _ensureNotTripped();
    final cookies = _parseCookieMap(cookieHeader);
    final csrf = cookies['csrftoken'] ?? '';

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..autoUncompress = true;

    try {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, desktopUa);
      req.headers.set(HttpHeaders.refererHeader, 'https://$host/v2/web/index');
      req.headers
          .set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
      req.headers.set('xtbz', 'ykt');
      if (csrf.isNotEmpty) {
        req.headers.set('X-CSRFToken', csrf);
      }
      req.headers.set(HttpHeaders.cookieHeader, cookieHeader);

      final resp = await req.close().timeout(const Duration(seconds: 15));
      final bytes = await resp.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      final body = utf8.decode(bytes, allowMalformed: true);
      final status = resp.statusCode;

      if (status == 401) {
        throw const SessionExpiredException('雨课堂登录态已过期，请重新在官方页面登录。');
      }
      if (status == 403 || status == 429) {
        _circuitBreakerUntil = DateTime.now().add(const Duration(minutes: 15));
        onAudit?.call(
          AuditLogEntry(
            timestamp: DateTime.now(),
            platform: platformId,
            method: 'GET',
            endpoint: '${uri.host}${uri.path}',
            statusCode: status,
            summary: '触发限流或校验（HTTP $status），已自动熔断 15 分钟',
            trippedCircuitBreaker: true,
          ),
        );
        throw RiskControlException('雨课堂触发限流/校验（HTTP $status），已自动熔断停止。');
      }

      onAudit?.call(
        AuditLogEntry(
          timestamp: DateTime.now(),
          platform: platformId,
          method: 'GET',
          endpoint: '${uri.host}${uri.path}',
          statusCode: status,
          summary: summary,
        ),
      );
      return body;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<List<CourseItem>> fetchCourses({
    required String cookieHeader,
    void Function(AuditLogEntry entry)? onAudit,
  }) async {
    final now = DateTime.now();
    Object? primaryError;
    List<CourseItem> courses = const [];

    try {
      final body = await _safeGetJson(
        uri: Uri.https(host, '/v2/api/web/courses/list', {'identity': '2'}),
        cookieHeader: cookieHeader,
        onAudit: onAudit,
        summary: '拉取雨课堂课程列表',
      );
      courses = YuketangParser.parseCourseList(
        body,
        host: host,
        now: now,
      );
    } on SessionExpiredException {
      rethrow;
    } on RiskControlException {
      rethrow;
    } on FormatException catch (e) {
      primaryError = e;
    }

    if (courses.isNotEmpty) return courses;

    // 兜底：部分长江雨课堂 / LMS 课程通过 mooc-api/v1/lms/user/user-courses 返回
    await Future<void>.delayed(_requestInterval);
    try {
      final fallbackBody = await _safeGetJson(
        uri: Uri.https(
          host,
          '/mooc-api/v1/lms/user/user-courses/',
          {
            'status': '1',
            'page': '1',
            'no_page': '1',
            'term': 'latest',
          },
        ),
        cookieHeader: cookieHeader,
        onAudit: onAudit,
        summary: '兜底拉取雨课堂 LMS 课程列表',
      );
      return YuketangParser.parseCourseList(
        fallbackBody,
        host: host,
        now: now,
      );
    } on SessionExpiredException {
      rethrow;
    } on RiskControlException {
      rethrow;
    } catch (_) {
      if (primaryError != null) throw primaryError;
      return courses;
    }
  }

  @override
  Future<CourseSyncBundle> syncCourse({
    required CourseItem course,
    required String cookieHeader,
    required bool fetchTaskPoints,
    required bool fetchFiles,
    void Function(AuditLogEntry entry)? onAudit,
  }) async {
    await Future<void>.delayed(_requestInterval);
    final activeHost = course.cpi.isNotEmpty ? course.cpi : host;
    final now = DateTime.now();

    final body = await _safeGetJson(
      uri: Uri.https(
        activeHost,
        '/v2/api/web/logs/learn/${course.clazzId}',
        {
          'actype': '-1',
          'page': '0',
          'offset': '40',
          'sort': '-1',
        },
      ),
      cookieHeader: cookieHeader,
      onAudit: onAudit,
      summary: '拉取雨课堂学习日志与作业（${course.name}）',
    );

    final parsed = YuketangParser.parseLearnLogs(
      jsonBody: body,
      course: course,
      host: activeHost,
      now: now,
    );

    final updatedCourse = course.copyWith(
      completedTasks:
          fetchTaskPoints ? parsed.completedCount : course.completedTasks,
      totalTasks: fetchTaskPoints ? parsed.totalCount : course.totalTasks,
      lastSyncedAt: now,
    );

    return CourseSyncBundle(
      course: updatedCourse,
      tasks: parsed.tasks,
      files: fetchFiles ? parsed.files : const [],
      gradeStubs: parsed.gradeStubs,
    );
  }

  @override
  Future<GradeItem?> fetchGradeDetail({
    required GradeItem stub,
    required String cookieHeader,
    void Function(AuditLogEntry entry)? onAudit,
  }) async {
    // 雨课堂学习日志里已直接带出分数，无需二次请求单条详情
    return stub;
  }
}
