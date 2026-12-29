import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../core/models/audit_log_entry.dart';
import '../../core/models/course_file.dart';
import '../../core/models/course_item.dart';
import '../../core/models/grade_item.dart';
import '../../core/models/task_item.dart';
import '../platform_adapter.dart';
import 'chaoxing_parser.dart';

class RiskControlException implements Exception {
  const RiskControlException(this.message);
  final String message;
  @override
  String toString() => message;
}

class SessionExpiredException implements Exception {
  const SessionExpiredException(this.message);
  final String message;
  @override
  String toString() => message;
}

class _HttpGetResult {
  const _HttpGetResult({
    required this.finalUri,
    required this.statusCode,
    required this.body,
  });

  final Uri finalUri;
  final int statusCode;
  final String body;
}

class _CachedCourseTokens {
  const _CachedCourseTokens({
    required this.tokens,
    required this.effectiveCpi,
    required this.refererUrl,
    required this.cachedAt,
  });

  final ChaoxingCourseTokens tokens;
  final String effectiveCpi;
  final String refererUrl;
  final DateTime cachedAt;

  bool isFreshAt(DateTime now) => now.difference(cachedAt).inHours < 6;

  Map<String, Object?> toJson() => {
        'enc': tokens.enc,
        'openc': tokens.openc,
        'workEnc': tokens.workEnc,
        'examEnc': tokens.examEnc,
        'effectiveCpi': effectiveCpi,
        'refererUrl': refererUrl,
        'cachedAtMs': cachedAt.millisecondsSinceEpoch,
      };

  static _CachedCourseTokens? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final cachedAtMs = raw['cachedAtMs'];
    if (cachedAtMs is! int) return null;
    return _CachedCourseTokens(
      tokens: ChaoxingCourseTokens(
        enc: raw['enc']?.toString() ?? '',
        openc: raw['openc']?.toString() ?? '',
        workEnc: raw['workEnc']?.toString() ?? '',
        examEnc: raw['examEnc']?.toString() ?? '',
      ),
      effectiveCpi: raw['effectiveCpi']?.toString() ?? '',
      refererUrl: raw['refererUrl']?.toString() ?? 'https://i.chaoxing.com/',
      cachedAt: DateTime.fromMillisecondsSinceEpoch(cachedAtMs),
    );
  }
}

/// 超星学习通本地只读适配器。
/// - 全程仅发送低频 GET 只读请求，严禁任何写操作（交作业、签到、刷课）；
/// - 正确维护 .chaoxing.com CookieJar 与 302 跳转（避免 mooc1 -> mooc2-ans 丢 Cookie）；
/// - 遇 403/429/验证码页立即触发熔断保护并记录本地只读审计日志。
class ChaoxingAdapter implements LearningPlatformAdapter {
  ChaoxingAdapter({Duration? requestInterval})
      : _requestInterval = requestInterval ?? const Duration(milliseconds: 220);

  static const String desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  static const String mobileUa =
      'Mozilla/5.0 (Linux; Android 14; Pixel 6) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  final Duration _requestInterval;
  DateTime? _circuitBreakerUntil;
  HttpClient? _sharedClient;
  final Map<String, _CachedCourseTokens> _tokenCache = {};

  void clearTokenCache() => _tokenCache.clear();

  /// 导出未过期的课程入口令牌（仅含静态页面路由参数，不含任何密码或 Cookie），用于跨重启跳过重定向
  String exportTokenCacheJson({DateTime? now}) {
    final ts = now ?? DateTime.now();
    final map = <String, Object?>{};
    _tokenCache.forEach((courseId, entry) {
      if (entry.isFreshAt(ts)) {
        map[courseId] = entry.toJson();
      }
    });
    return jsonEncode(map);
  }

  /// 启动时恢复持久化的课程入口令牌，冷启动后首次下拉刷新也能直接命中秒级快路径
  void importTokenCacheJson(String? raw, {DateTime? now}) {
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final ts = now ?? DateTime.now();
      decoded.forEach((key, value) {
        final parsed = _CachedCourseTokens.fromJson(value);
        if (parsed != null && parsed.isFreshAt(ts)) {
          _tokenCache[key.toString()] = parsed;
        }
      });
    } catch (_) {
      // 损坏的缓存静默忽略，下次同步自动重建
    }
  }

  int get cachedTokenCount => _tokenCache.length;

  /// 复用 Keep-Alive 长连接，避免每次请求重新做 TCP/TLS 握手，显著提速并降低断连率
  HttpClient _getClient() {
    _sharedClient ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..idleTimeout = const Duration(seconds: 25)
      ..maxConnectionsPerHost = 6
      ..autoUncompress = true;
    return _sharedClient!;
  }

  void _resetClient() {
    try {
      _sharedClient?.close(force: true);
    } catch (_) {}
    _sharedClient = null;
  }

  @override
  String get platformId => 'chaoxing';

  @override
  String get displayName => '超星学习通';

  bool get isCircuitBreakerOpen =>
      _circuitBreakerUntil != null &&
      DateTime.now().isBefore(_circuitBreakerUntil!);

  Duration? get remainingCooldown => isCircuitBreakerOpen
      ? _circuitBreakerUntil!.difference(DateTime.now())
      : null;

  void _ensureNotTripped() {
    if (isCircuitBreakerOpen) {
      final mins = (remainingCooldown!.inSeconds / 60).ceil();
      throw RiskControlException('已触发防风控熔断保护，请约 $mins 分钟后再试。');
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

  String _serializeCookieMap(Map<String, String> cookies) =>
      cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  Future<_HttpGetResult> _safeGet({
    required Uri uri,
    required Map<String, String> cookies,
    required String userAgent,
    String referer = 'https://i.chaoxing.com/',
    void Function(AuditLogEntry entry)? onAudit,
    String summary = '',
  }) async {
    _ensureNotTripped();

    Object? lastTransientError;
    for (var attempt = 0; attempt < 2; attempt++) {
      final client = _getClient();
      try {
        var currentUri = uri;
        var currentReferer = referer;

        for (var hops = 0; hops < 6; hops++) {
          final req = await client.getUrl(currentUri);
          req.followRedirects = false;
          req.headers.set(HttpHeaders.userAgentHeader, userAgent);
          req.headers.set(HttpHeaders.refererHeader, currentReferer);
          req.headers.set(HttpHeaders.acceptLanguageHeader, 'zh-CN,zh;q=0.9');
          req.headers.set(HttpHeaders.connectionHeader, 'keep-alive');
          if (cookies.isNotEmpty) {
            req.headers
                .set(HttpHeaders.cookieHeader, _serializeCookieMap(cookies));
          }

          final resp = await req.close().timeout(const Duration(seconds: 12));
          for (final c in resp.cookies) {
            if (c.value.isNotEmpty) {
              cookies[c.name] = c.value;
            }
          }

          final status = resp.statusCode;
          if ((status == 301 ||
                  status == 302 ||
                  status == 303 ||
                  status == 307) &&
              resp.headers.value(HttpHeaders.locationHeader) != null) {
            await resp.drain<void>();
            final loc = resp.headers.value(HttpHeaders.locationHeader)!;
            currentReferer = currentUri.toString();
            currentUri = currentUri.resolve(loc);
            continue;
          }

          final bytes = await resp.fold<List<int>>(
            <int>[],
            (acc, chunk) => acc..addAll(chunk),
          );
          final body = utf8.decode(bytes, allowMalformed: true);
          final result = _HttpGetResult(
            finalUri: currentUri,
            statusCode: status,
            body: body,
          );
          _checkRiskAndAuth(result, onAudit: onAudit, summary: summary);
          onAudit?.call(
            AuditLogEntry(
              timestamp: DateTime.now(),
              platform: platformId,
              method: 'GET',
              endpoint: '${currentUri.host}${currentUri.path}',
              statusCode: status,
              summary: summary.isEmpty ? '查询成功' : summary,
            ),
          );
          return result;
        }

        throw const HttpException('重定向次数过多，已停止请求');
      } on RiskControlException {
        rethrow;
      } on SessionExpiredException {
        rethrow;
      } catch (e) {
        // 仅对网络超时/连接重置自动重建长连接并重试 1 次
        lastTransientError = e;
        _resetClient();
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
          continue;
        }
        rethrow;
      }
    }

    throw lastTransientError ?? const HttpException('网络请求失败');
  }

  void _checkRiskAndAuth(
    _HttpGetResult res, {
    void Function(AuditLogEntry entry)? onAudit,
    required String summary,
  }) {
    final url = res.finalUri.toString();
    final isRisk = res.statusCode == 403 ||
        res.statusCode == 429 ||
        url.contains('antispiderShowVerify') ||
        res.body.contains('访问过于频繁');

    if (isRisk) {
      _circuitBreakerUntil = DateTime.now().add(const Duration(minutes: 15));
      onAudit?.call(
        AuditLogEntry(
          timestamp: DateTime.now(),
          platform: platformId,
          method: 'GET',
          endpoint: '${res.finalUri.host}${res.finalUri.path}',
          statusCode: res.statusCode,
          summary: '触发防风控/限流，已自动熔断暂停 15 分钟',
          trippedCircuitBreaker: true,
        ),
      );
      throw RiskControlException('触发学习通风控/限流（HTTP ${res.statusCode}），已自动熔断停止。');
    }

    final isExpired = url.contains('passport2.chaoxing.com/login') ||
        url.contains('passport2.chaoxing.com/mlogin') ||
        res.body.contains('<title>用户登录');
    if (isExpired) {
      throw const SessionExpiredException('学习通登录状态已失效，请重新在官方登录页登录。');
    }
  }

  @override
  Future<List<CourseItem>> fetchCourses({
    required String cookieHeader,
    void Function(AuditLogEntry entry)? onAudit,
  }) async {
    final cookies = _parseCookieMap(cookieHeader);
    final uid = cookies['_uid'] ?? cookies['UID'] ?? '未知';
    final fid = cookies['fid'] ?? cookies['spaceFid'] ?? '未知';
    final keySummary = cookies.keys.take(6).join(',');

    final res = await _safeGet(
      uri: Uri.parse(
        'https://mooc1-api.chaoxing.com/mycourse/backclazzdata?view=json&getTchClazzType=1&mcode=',
      ),
      cookies: cookies,
      userAgent: mobileUa,
      onAudit: onAudit,
      summary: '拉取课程列表（uid=$uid, fid=$fid, keys=$keySummary）',
    );
    var courses = ChaoxingParser.parseCourseList(res.body, now: DateTime.now());

    // 兜底 1：桌面端 mooc2-ans/visit/courses/list（我学的课 courseType=1）
    if (courses.isEmpty) {
      await Future<void>.delayed(_requestInterval);
      final htmlRes = await _safeGet(
        uri: Uri.https(
          'mooc2-ans.chaoxing.com',
          '/mooc2-ans/visit/courses/list',
          {
            'v': '${DateTime.now().millisecondsSinceEpoch}',
            'rss': '1',
            'start': '0',
            'size': '500',
            'catalogId': '0',
            'searchname': '',
            'courseType': '1',
          },
        ),
        cookies: cookies,
        userAgent: desktopUa,
        referer: 'https://i.chaoxing.com/',
        onAudit: onAudit,
        summary: '兜底拉取新版桌面课程页（uid=$uid, fid=$fid）',
      );
      courses =
          ChaoxingParser.parseCourseListHtml(htmlRes.body, now: DateTime.now());
    }

    // 兜底 2：旧版 mooc1.chaoxing.com/visit/courses/list
    if (courses.isEmpty) {
      await Future<void>.delayed(_requestInterval);
      final legacyRes = await _safeGet(
        uri: Uri.https(
          'mooc1.chaoxing.com',
          '/visit/courses/list',
          {
            'v': '${DateTime.now().millisecondsSinceEpoch}',
            'rss': '1',
            'start': '0',
            'size': '500',
            'catalogId': '0',
            'searchname': '',
          },
        ),
        cookies: cookies,
        userAgent: desktopUa,
        referer: 'https://i.chaoxing.com/',
        onAudit: onAudit,
        summary: '兜底拉取旧版课程页（uid=$uid, fid=$fid）',
      );
      courses = ChaoxingParser.parseCourseListLegacyHtml(
        legacyRes.body,
        now: DateTime.now(),
      );
    }

    return courses;
  }

  Future<_CachedCourseTokens> _fetchFreshCourseTokens({
    required CourseItem course,
    required Map<String, String> cookies,
    required DateTime now,
    void Function(AuditLogEntry entry)? onAudit,
  }) async {
    final midRes = await _safeGet(
      uri: Uri.https('mooc1.chaoxing.com', '/visit/stucoursemiddle', {
        'courseid': course.courseId,
        'clazzid': course.clazzId,
        'cpi': course.cpi,
        'ismooc2': '1',
        'v': '2',
      }),
      cookies: cookies,
      userAgent: desktopUa,
      onAudit: onAudit,
      summary: '读取课程入口令牌（${course.name}）',
    );
    final parsedTokens = ChaoxingParser.parseCourseTokens(midRes.body);
    final resolvedCpi = course.cpi.isNotEmpty
        ? course.cpi
        : (midRes.finalUri.queryParameters['cpi'] ??
            ChaoxingParser.extractCpiFromHtml(midRes.body));
    final fresh = _CachedCourseTokens(
      tokens: parsedTokens,
      effectiveCpi: resolvedCpi,
      refererUrl: midRes.finalUri.toString(),
      cachedAt: now,
    );
    _tokenCache[course.id] = fresh;
    return fresh;
  }

  /// 判断缓存的 workEnc/examEnc 是否疑似提前失效（若失效则自动回源刷新令牌并重试一次）
  bool _looksLikeInvalidTokenResponse(_HttpGetResult res) {
    if (res.statusCode != 200) return true;
    final body = res.body;
    if (body.contains('参数错误') ||
        body.contains('校验失败') ||
        body.contains('非法请求') ||
        body.contains('验签失败')) {
      return true;
    }
    return body.trim().length < 200 &&
        !body.contains('bottomList') &&
        !body.contains('暂无');
  }

  @override
  Future<CourseSyncBundle> syncCourse({
    required CourseItem course,
    required String cookieHeader,
    required bool fetchTaskPoints,
    required bool fetchFiles,
    bool fetchExams = true,
    void Function(AuditLogEntry entry)? onAudit,
  }) async {
    final cookies = _parseCookieMap(cookieHeader);
    final now = DateTime.now();

    // 1. 优先复用持久化 + 内存的 6 小时课程入口令牌（跳过耗时的 stucoursemiddle 跳转）
    var cached = _tokenCache[course.id];
    var usedCachedToken = cached != null && cached.isFreshAt(now);
    if (!usedCachedToken) {
      cached = await _fetchFreshCourseTokens(
        course: course,
        cookies: cookies,
        now: now,
        onAudit: onAudit,
      );
    }

    var activeCache = cached;
    final tasks = <TaskItem>[];
    final gradeStubs = <GradeItem>[];

    Future<_HttpGetResult?> fetchWork(_CachedCourseTokens entry) {
      if (entry.tokens.workEnc.isEmpty) return Future.value(null);
      return _safeGet(
        uri: Uri.https('mooc1.chaoxing.com', '/mooc2/work/list', {
          'courseId': course.courseId,
          'classId': course.clazzId,
          'cpi': entry.effectiveCpi,
          'ut': 's',
          'enc': entry.tokens.workEnc,
        }),
        cookies: cookies,
        userAgent: desktopUa,
        referer: entry.refererUrl,
        onAudit: onAudit,
        summary: '拉取作业与 DDL（${course.name}）',
      );
    }

    Future<_HttpGetResult?> fetchExam(_CachedCourseTokens entry) {
      if (!fetchExams || entry.tokens.examEnc.isEmpty) {
        return Future.value(null);
      }
      return _safeGet(
        uri: Uri.https('mooc1.chaoxing.com', '/mooc2/exam/list', {
          'courseId': course.courseId,
          'classId': course.clazzId,
          'cpi': entry.effectiveCpi,
          'ut': 's',
          'enc': entry.tokens.examEnc,
        }),
        cookies: cookies,
        userAgent: desktopUa,
        referer: entry.refererUrl,
        onAudit: onAudit,
        summary: '拉取课程考试（${course.name}）',
      );
    }

    // 2 & 3. 作业列表始终实时拉取（确保刚交的作业立刻识别）；考试列表按需与作业并行拉取
    var pair = await Future.wait<_HttpGetResult?>([
      fetchWork(activeCache),
      fetchExam(activeCache),
    ]);
    var workRes = pair[0];
    var examRes = pair[1];

    // 自愈兜底：若缓存令牌被学习通提前失效，自动回源刷新一次 stucoursemiddle 并重试
    if (usedCachedToken &&
        ((workRes != null && _looksLikeInvalidTokenResponse(workRes)) ||
            (examRes != null && _looksLikeInvalidTokenResponse(examRes)))) {
      _tokenCache.remove(course.id);
      activeCache = await _fetchFreshCourseTokens(
        course: course,
        cookies: cookies,
        now: now,
        onAudit: onAudit,
      );
      pair = await Future.wait<_HttpGetResult?>([
        fetchWork(activeCache),
        fetchExam(activeCache),
      ]);
      workRes = pair[0];
      examRes = pair[1];
    }

    if (workRes != null) {
      final parsed = ChaoxingParser.parseWorkOrExamList(
        html: workRes.body,
        course: course,
        kind: TaskKind.assignment,
        now: now,
      );
      tasks.addAll(parsed.tasks);
      gradeStubs.addAll(parsed.gradeStubs);
    }

    if (examRes != null) {
      final parsedExams = ChaoxingParser.parseWorkOrExamList(
        html: examRes.body,
        course: course,
        kind: TaskKind.exam,
        now: now,
      );
      tasks.addAll(parsedExams.tasks);
    }

    final tokens = activeCache.tokens;
    final effectiveCpi = activeCache.effectiveCpi;
    final refererUrl = activeCache.refererUrl;

    // 4. 任务点完成进度（仅「完整追踪」且缓存过期时拉取）
    var updatedCourse = course.copyWith(lastSyncedAt: now);
    if (fetchTaskPoints && tokens.enc.isNotEmpty && tokens.openc.isNotEmpty) {
      await Future<void>.delayed(_requestInterval);
      final chapRes = await _safeGet(
        uri: Uri.https(
          'mooc2-ans.chaoxing.com',
          '/mooc2-ans/mycourse/studentcourse',
          {
            'courseid': course.courseId,
            'clazzid': course.clazzId,
            'cpi': effectiveCpi,
            'enc': tokens.enc,
            'openc': tokens.openc,
            'fromMiddle': '1',
            'ut': 's',
            't': '${now.millisecondsSinceEpoch}',
          },
        ),
        cookies: cookies,
        userAgent: desktopUa,
        referer: refererUrl,
        onAudit: onAudit,
        summary: '拉取任务点进度（${course.name}）',
      );
      final progress = ChaoxingParser.parseTaskPointProgress(chapRes.body);
      if (progress != null) {
        updatedCourse = updatedCourse.copyWith(
          completedTasks: progress.completed,
          totalTasks: progress.total,
        );
      }
    }

    // 5. 课程资料根目录文件（仅缓存过期时拉取）
    var files = <CourseFileItem>[];
    if (fetchFiles) {
      await Future<void>.delayed(_requestInterval);
      final fileRes = await _safeGet(
        uri: Uri.https(
          'mooc2-ans.chaoxing.com',
          '/mooc2-ans/coursedata/stu-datalist',
          {
            'courseid': course.courseId,
            'clazzid': course.clazzId,
            'cpi': effectiveCpi,
            'ut': 's',
          },
        ),
        cookies: cookies,
        userAgent: desktopUa,
        referer: refererUrl,
        onAudit: onAudit,
        summary: '拉取课程资料目录（${course.name}）',
      );
      files = ChaoxingParser.parseCourseFiles(html: fileRes.body, course: course);
    }

    return CourseSyncBundle(
      course: updatedCourse,
      tasks: tasks,
      files: files,
      gradeStubs: gradeStubs,
    );
  }

  @override
  Future<GradeItem?> fetchGradeDetail({
    required GradeItem stub,
    required String cookieHeader,
    void Function(AuditLogEntry entry)? onAudit,
  }) async {
    final url = stub.detailUrl;
    if (url == null || url.isEmpty) return null;

    final cookies = _parseCookieMap(cookieHeader);
    await Future<void>.delayed(_requestInterval);
    final res = await _safeGet(
      uri: Uri.parse(url),
      cookies: cookies,
      userAgent: desktopUa,
      referer: 'https://mooc1.chaoxing.com/',
      onAudit: onAudit,
      summary: '按需读取已交作业批阅与分数（${stub.title}）',
    );
    return ChaoxingParser.parseGradeDetail(
      html: res.body,
      stub: stub,
      now: DateTime.now(),
    );
  }
}
