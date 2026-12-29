import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../adapters/chaoxing/chaoxing_adapter.dart';
import '../adapters/yuketang/yuketang_adapter.dart';
import '../adapters/zhihuishu/zhihuishu_parser.dart';
import '../core/models/audit_log_entry.dart';
import '../core/models/course_file.dart';
import '../core/models/course_item.dart';
import '../core/models/grade_item.dart';
import '../core/models/task_item.dart';
import '../services/chinese_notice_parser.dart';
import '../services/cloud_ai_service.dart';
import '../services/home_widget_service.dart';
import '../services/ics_export_service.dart';
import '../services/local_attachment_service.dart';
import 'local_database.dart';
import 'secure_session_store.dart';

class ZhihuishuImportSummary {
  const ZhihuishuImportSummary({
    required this.coursesImported,
    required this.tasksImported,
  });

  final int coursesImported;
  final int tasksImported;
}

/// 全局状态控制器：协调本地 SQLite、Keystore 会话、三级展示开关、
/// 学习通 + 雨课堂低频只读同步、知到本页可视内容导入与成绩按需缓存。
class AppController extends ChangeNotifier {
  AppController({
    LocalDatabase? database,
    SecureSessionStore? sessionStore,
    ChaoxingAdapter? chaoxingAdapter,
    YuketangAdapter? yuketangAdapter,
    CloudAiService? cloudAiService,
  })  : _db = database ?? LocalDatabase(),
        _sessionStore = sessionStore ?? SecureSessionStore(),
        _chaoxing = chaoxingAdapter ?? ChaoxingAdapter(),
        _yuketang = yuketangAdapter ?? YuketangAdapter(),
        _cloudAi = cloudAiService ?? CloudAiService();

  final LocalDatabase _db;
  final SecureSessionStore _sessionStore;
  final ChaoxingAdapter _chaoxing;
  final YuketangAdapter _yuketang;
  final CloudAiService _cloudAi;

  bool isInitialized = false;
  bool isSyncing = false;
  bool isLoadingGrades = false;
  bool hasChaoxingSession = false;
  bool hasYuketangSession = false;
  String yuketangHost = 'changjiang.yuketang.cn';
  String? lastError;
  String? statusBanner;

  // 可选 AI 整理引擎状态（官方免费 / 自配 API Key）
  CloudAiConfig cloudAiConfig = const CloudAiConfig();
  bool hasCloudAiKey = false;

  String get aiEngineSummary {
    if (hasCloudAiKey) {
      return '已启用：${cloudAiConfig.preset.name}';
    }
    return '可选启用：免费官方视觉模型（智谱 GLM-4V-Flash 等）';
  }

  List<CourseItem> _courses = const [];
  List<TaskItem> _tasks = const [];
  List<GradeItem> _grades = const [];
  List<AuditLogEntry> _auditLogs = const [];

  // 全局模块级展示开关（持久化在 SQLite prefs）
  bool showAssignments = true;
  bool showExams = true;
  bool showManualTodos = true;
  bool showCompletedInAgenda = false;
  bool showTaskPointBars = true;

  List<CourseItem> get allCourses => _courses;
  List<CourseItem> get visibleCourses =>
      _courses.where((c) => c.trackingMode != CourseTrackingMode.hidden).toList();
  List<AuditLogEntry> get auditLogs => _auditLogs;
  bool get hasAnyConnectedPlatform => hasChaoxingSession || hasYuketangSession;

  Set<String> get _hiddenCourseIds => _courses
      .where((c) => c.trackingMode == CourseTrackingMode.hidden)
      .map((c) => c.id)
      .toSet();

  /// 当前看板中应该展示的待办/作业/考试列表（已应用课程开关 + 分类开关 + 单条隐藏）
  List<TaskItem> get visibleAgendaTasks {
    final hiddenCourses = _hiddenCourseIds;
    final list = _tasks.where((t) {
      if (t.isHidden) return false;
      if (t.courseId != null && hiddenCourses.contains(t.courseId)) return false;
      if (!showCompletedInAgenda && t.status.isDone) return false;
      switch (t.kind) {
        case TaskKind.assignment:
          return showAssignments;
        case TaskKind.exam:
          return showExams;
        case TaskKind.manual:
          return showManualTodos;
      }
    }).toList();

    list.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      if (a.status.isDone != b.status.isDone) return a.status.isDone ? 1 : -1;
      if (a.deadline != null && b.deadline != null) {
        return a.deadline!.compareTo(b.deadline!);
      }
      if (a.deadline != null) return -1;
      if (b.deadline != null) return 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return list;
  }

  /// 所有被单条隐藏的任务（用于「已隐藏项目」一键恢复）
  List<TaskItem> get hiddenTasks => _tasks.where((t) => t.isHidden).toList();

  /// 「成绩与批阅」页展示的已交作业列表（遵循课程隐藏与单条隐藏）
  List<GradeItem> get visibleGrades {
    final hiddenCourses = _hiddenCourseIds;
    return _grades
        .where((g) => !g.isHidden && !hiddenCourses.contains(g.courseId))
        .toList();
  }

  List<GradeItem> get hiddenGrades => _grades.where((g) => g.isHidden).toList();

  Future<void> initialize() async {
    try {
      final cxCookie = await _sessionStore.readChaoxingCookie();
      hasChaoxingSession = cxCookie != null && cxCookie.isNotEmpty;

      final yktCookie = await _sessionStore.readYuketangCookie();
      hasYuketangSession = yktCookie != null && yktCookie.isNotEmpty;
      yuketangHost = await _sessionStore.readYuketangHost();
      _yuketang.host = yuketangHost;

      final prefs = await _db.getAllPrefs();
      showAssignments = prefs['show_assignments'] != '0';
      showExams = prefs['show_exams'] != '0';
      showManualTodos = prefs['show_manual'] != '0';
      showCompletedInAgenda = prefs['show_completed'] == '1';
      showTaskPointBars = prefs['show_task_points'] != '0';
      _chaoxing.importTokenCacheJson(prefs['chaoxing_token_cache_v1']);

      cloudAiConfig = CloudAiConfig(
        presetId: prefs['ai_preset_id'] ?? 'zhipu_free',
        customBaseUrl: prefs['ai_custom_base_url'] ?? '',
        customModel: prefs['ai_custom_model'] ?? '',
      );
      final savedKey = await _sessionStore.readCloudAiKey();
      hasCloudAiKey = savedKey != null && savedKey.isNotEmpty;

      // 升级到 v2 总分校准规则时，自动清一次旧版可能误读单题分的缓存，下次拉取自动校准
      if (prefs['chaoxing_grade_parser_ver'] != '2') {
        await _db.clearChaoxingCachedScores();
        await _db.setPref('chaoxing_grade_parser_ver', '2');
      }

      await _reloadFromDb();
    } catch (e) {
      lastError = '本地初始化异常（已安全降级）：$e';
    } finally {
      isInitialized = true;
      notifyListeners();
    }
  }

  Future<void> _reloadFromDb() async {
    _courses = await _db.getAllCourses();
    _tasks = await _db.getAllTasks();
    _grades = await _db.getAllGrades();
    _auditLogs = await _db.getRecentAuditLogs();
    await _syncWidget();
  }

  Future<void> _syncWidget() async {
    final pending = visibleAgendaTasks.where((t) => !t.status.isDone).toList();
    await HomeWidgetService.syncTopTasks(pending);
  }

  // -------------------- 三级展示开关控制 --------------------

  Future<void> setCategoryVisibility({
    bool? assignments,
    bool? exams,
    bool? manualTodos,
    bool? completedInAgenda,
    bool? taskPointBars,
  }) async {
    if (assignments != null) {
      showAssignments = assignments;
      await _db.setPref('show_assignments', assignments ? '1' : '0');
    }
    if (exams != null) {
      showExams = exams;
      await _db.setPref('show_exams', exams ? '1' : '0');
    }
    if (manualTodos != null) {
      showManualTodos = manualTodos;
      await _db.setPref('show_manual', manualTodos ? '1' : '0');
    }
    if (completedInAgenda != null) {
      showCompletedInAgenda = completedInAgenda;
      await _db.setPref('show_completed', completedInAgenda ? '1' : '0');
    }
    if (taskPointBars != null) {
      showTaskPointBars = taskPointBars;
      await _db.setPref('show_task_points', taskPointBars ? '1' : '0');
    }
    await _syncWidget();
    notifyListeners();
  }

  Future<void> setCourseTrackingMode(
    CourseItem course,
    CourseTrackingMode mode,
  ) async {
    final updated = course.copyWith(trackingMode: mode);
    await _db.updateCourse(updated);
    await _reloadFromDb();
    notifyListeners();
  }

  Future<void> setTaskHidden(TaskItem task, bool hidden) async {
    await _db.saveTask(task.copyWith(isHidden: hidden));
    await _reloadFromDb();
    notifyListeners();
  }

  Future<void> setTaskPinned(TaskItem task, bool pinned) async {
    await _db.saveTask(task.copyWith(isPinned: pinned));
    await _reloadFromDb();
    notifyListeners();
  }

  Future<void> toggleTaskDone(TaskItem task) async {
    final next = task.status.isDone ? TaskStatus.pending : TaskStatus.completed;
    await _db.saveTask(task.copyWith(status: next, updatedAt: DateTime.now()));
    await _reloadFromDb();
    notifyListeners();
  }

  Future<void> setGradeHidden(GradeItem grade, bool hidden) async {
    await _db.saveGrade(grade.copyWith(isHidden: hidden));
    await _reloadFromDb();
    notifyListeners();
  }

  // -------------------- 手动 / 文字解析 / 离线 OCR / 知到本页导入 --------------------

  Future<void> addManualTask({
    required String title,
    required TaskKind kind,
    required TaskSource source,
    String? courseName,
    DateTime? deadline,
    String? location,
    String? seatNumber,
    String? note,
    String? attachmentPath,
    String? attachmentName,
  }) async {
    final now = DateTime.now();
    final id = 'local:${now.microsecondsSinceEpoch}_${title.hashCode.abs()}';
    final task = TaskItem(
      id: id,
      title: title.trim(),
      kind: kind,
      source: source,
      status: TaskStatus.pending,
      courseName: courseName?.trim().isEmpty == true ? null : courseName?.trim(),
      deadline: deadline,
      location: location?.trim().isEmpty == true ? null : location?.trim(),
      seatNumber: seatNumber?.trim().isEmpty == true ? null : seatNumber?.trim(),
      note: note?.trim().isEmpty == true ? null : note?.trim(),
      attachmentPath:
          attachmentPath?.trim().isEmpty == true ? null : attachmentPath?.trim(),
      attachmentName:
          attachmentName?.trim().isEmpty == true ? null : attachmentName?.trim(),
      updatedAt: now,
    );
    await _db.saveTask(task);
    await _reloadFromDb();
    notifyListeners();
  }

  Future<int> importDrafts(
    List<ParsedTaskDraft> drafts, {
    required TaskSource source,
    String? attachmentPath,
    String? attachmentName,
  }) async {
    for (final d in drafts) {
      await addManualTask(
        title: d.title,
        kind: d.kind,
        source: source,
        courseName: d.courseName,
        deadline: d.deadline,
        location: d.location,
        seatNumber: d.seatNumber,
        note: d.note,
        attachmentPath: attachmentPath,
        attachmentName: attachmentName,
      );
    }
    return drafts.length;
  }

  /// 将用户在知到官方网页主动提取的可视课程与 DDL 合并入库（保留隐藏/追踪设置）
  Future<ZhihuishuImportSummary> importZhihuishuSnapshot(
    ZhihuishuPageSnapshot snapshot,
  ) async {
    if (snapshot.courses.isNotEmpty) {
      await _db.upsertCoursesPreservingSettings(snapshot.courses);
    }
    final now = DateTime.now();
    final incomingTasks = snapshot.drafts.map((d) {
      final stableKey = '${d.title}_${d.deadline?.millisecondsSinceEpoch ?? 0}'.hashCode.abs();
      return TaskItem(
        id: 'zhihuishu:item:$stableKey',
        title: d.title,
        kind: d.kind,
        source: TaskSource.zhihuishu,
        status: TaskStatus.pending,
        courseName: d.courseName,
        deadline: d.deadline,
        note: d.note,
        externalUrl: 'https://onlineweb.zhihuishu.com/onlinestuh5',
        updatedAt: now,
      );
    }).toList();

    if (incomingTasks.isNotEmpty) {
      await _db.upsertTasksPreservingFlags(incomingTasks);
    }
    if (snapshot.grades.isNotEmpty) {
      await _db.upsertGradeStubsPreservingCache(snapshot.grades);
    }
    await _reloadFromDb();
    notifyListeners();
    return ZhihuishuImportSummary(
      coursesImported: snapshot.courses.length,
      tasksImported: incomingTasks.length,
    );
  }

  Future<void> updateLocalTask(TaskItem updated) async {
    if (!updated.id.startsWith('local:')) return;
    await _db.saveTask(updated.copyWith(updatedAt: DateTime.now()));
    await _reloadFromDb();
    notifyListeners();
  }

  Future<void> deleteLocalTask(TaskItem task) async {
    if (!task.id.startsWith('local:')) return;
    await LocalAttachmentService.deleteAttachmentFileIfPrivate(
      task.attachmentPath,
    );
    await _db.deleteTask(task.id);
    await _reloadFromDb();
    notifyListeners();
  }

  // -------------------- 审计日志 --------------------

  Future<void> _recordAudit(AuditLogEntry entry) async {
    await _db.insertAuditLog(entry);
    _auditLogs = await _db.getRecentAuditLogs();
  }

  // -------------------- 学习通与雨课堂会话管理 + 低频只读同步 --------------------

  Future<void> saveChaoxingCookieAndSync(String cookie) async {
    _chaoxing.clearTokenCache();
    await _db.setPref('chaoxing_token_cache_v1', '');
    await _sessionStore.saveChaoxingCookie(cookie);
    hasChaoxingSession = true;
    lastError = null;
    notifyListeners();
    await syncChaoxing(forceFull: true);
  }

  Future<void> disconnectChaoxing() async {
    _chaoxing.clearTokenCache();
    await _db.setPref('chaoxing_token_cache_v1', '');
    await _sessionStore.clearChaoxingCookie();
    hasChaoxingSession = false;
    statusBanner = '已清除本地学习通登录态';
    notifyListeners();
  }

  Future<void> saveYuketangSessionAndSync({
    required String cookie,
    required String host,
  }) async {
    yuketangHost = host;
    _yuketang.host = host;
    await _sessionStore.saveYuketangSession(cookie: cookie, host: host);
    hasYuketangSession = true;
    lastError = null;
    notifyListeners();
    await syncYuketang();
  }

  Future<void> disconnectYuketang() async {
    await _sessionStore.clearYuketangSession();
    hasYuketangSession = false;
    statusBanner = '已清除本地雨课堂登录态';
    notifyListeners();
  }

  /// 同步所有已连接平台（学习通 + 雨课堂）
  Future<void> syncAllConnected() async {
    if (!hasChaoxingSession && !hasYuketangSession) {
      lastError = '尚未连接学习通或雨课堂，请先在「工具」页通过官方网页登录。';
      notifyListeners();
      return;
    }
    if (hasChaoxingSession) {
      await syncChaoxing();
    }
    if (hasYuketangSession) {
      await syncYuketang();
    }
  }

  /// 增量字段比对：忽略相对倒计时秒级抖动，仅在状态/标题/链接/真实截止时间变化时写入数据库
  static bool hasTaskMeaningfulChange(TaskItem prev, TaskItem next) {
    if (prev.status != next.status) return true;
    if (prev.title != next.title) return true;
    if (prev.courseName != next.courseName) return true;
    if (prev.externalUrl != next.externalUrl) return true;
    if (prev.note != next.note) return true;
    if (prev.deadlineLabel != next.deadlineLabel) return true;
    if ((prev.deadline == null) != (next.deadline == null)) return true;
    if (prev.deadline != null && next.deadline != null) {
      if (prev.deadline!.difference(next.deadline!).inMinutes.abs() >= 2) {
        return true;
      }
    }
    return false;
  }

  static bool _hasGradeStubChange(GradeItem prev, GradeItem next) {
    if (next.detailUrl != null && prev.detailUrl != next.detailUrl) return true;
    if (prev.score == null &&
        prev.ratingLabel == null &&
        prev.statusLabel != next.statusLabel) {
      return true;
    }
    return false;
  }

  Future<void> syncChaoxing({bool forceFull = false}) async {
    if (isSyncing) return;
    final cookie = await _sessionStore.readChaoxingCookie();
    if (cookie == null || cookie.isEmpty) {
      lastError = '尚未连接学习通，请先在「工具」页登录。';
      notifyListeners();
      return;
    }

    final sw = Stopwatch()..start();
    isSyncing = true;
    lastError = null;
    statusBanner = '正在增量同步学习通…';
    notifyListeners();

    var failedCourses = 0;
    var addedTasksCount = 0;
    var newlySubmittedCount = 0;
    var otherUpdatedCount = 0;

    try {
      final existingChaoxing =
          _courses.where((c) => c.platform == 'chaoxing').toList();
      final needRefreshCourseList = forceFull ||
          existingChaoxing.isEmpty ||
          existingChaoxing.every(
            (c) =>
                c.lastSyncedAt == null ||
                DateTime.now().difference(c.lastSyncedAt!).inHours >= 6,
          );

      if (needRefreshCourseList) {
        final fetchedCourses = await _chaoxing.fetchCourses(
          cookieHeader: cookie,
          onAudit: _recordAudit,
        );
        await _db.upsertCoursesPreservingSettings(fetchedCourses);
        _courses = await _db.getAllCourses();
        notifyListeners();
      }

      // 优先同步「当前有未交作业/考试」的课程，让刚提交的作业在第一批（<1秒）就立刻翻状态
      final pendingCourseIds = <String>{};
      final pendingExamCourseIds = <String>{};
      for (final t in _tasks) {
        if (t.courseId != null && !t.status.isDone && t.status != TaskStatus.expired) {
          pendingCourseIds.add(t.courseId!);
          if (t.kind == TaskKind.exam) {
            pendingExamCourseIds.add(t.courseId!);
          }
        }
      }

      final activeCourses = _courses
          .where((c) =>
              c.platform == 'chaoxing' &&
              c.trackingMode != CourseTrackingMode.hidden)
          .toList()
        ..sort((a, b) {
          final aHasPending = pendingCourseIds.contains(a.id) ? 0 : 1;
          final bHasPending = pendingCourseIds.contains(b.id) ? 0 : 1;
          if (aHasPending != bHasPending) return aHasPending.compareTo(bHasPending);
          return a.name.compareTo(b.name);
        });

      final prevTasksMap = <String, TaskItem>{
        for (final t in _tasks) t.id: t,
      };
      final prevGradesMap = <String, GradeItem>{
        for (final g in _grades) g.taskId: g,
      };

      final now = DateTime.now();
      if (forceFull) {
        _chaoxing.clearTokenCache();
      }

      // 3 路受控并发 + 持久化令牌缓存 + 字段级增量比对 + 分批即时刷新 UI
      var doneCount = 0;
      const chunkSize = 3;
      for (var start = 0; start < activeCourses.length; start += chunkSize) {
        final end = (start + chunkSize).clamp(0, activeCourses.length);
        final chunk = activeCourses.sublist(start, end);

        statusBanner = '同步中（$doneCount/${activeCourses.length}）…';
        notifyListeners();

        final results = await Future.wait(
          chunk.map((c) async {
            final staleExtras = forceFull ||
                c.lastSyncedAt == null ||
                now.difference(c.lastSyncedAt!).inHours >= 12;
            final shouldFetchExtras =
                c.trackingMode == CourseTrackingMode.full && staleExtras;
            final shouldFetchExams = forceFull ||
                c.lastSyncedAt == null ||
                now.difference(c.lastSyncedAt!).inMinutes >= 30 ||
                pendingExamCourseIds.contains(c.id);

            try {
              final bundle = await _chaoxing.syncCourse(
                course: c,
                cookieHeader: cookie,
                fetchTaskPoints: shouldFetchExtras,
                fetchFiles: shouldFetchExtras,
                fetchExams: shouldFetchExams,
                onAudit: _recordAudit,
              );
              return (
                course: c,
                bundle: bundle,
                fetchExtras: shouldFetchExtras,
                error: null as Object?,
              );
            } on SessionExpiredException {
              rethrow;
            } on RiskControlException {
              rethrow;
            } catch (e) {
              return (
                course: c,
                bundle: null,
                fetchExtras: false,
                error: e as Object?,
              );
            }
          }),
        );

        final changedTasks = <TaskItem>[];
        final changedStubs = <GradeItem>[];
        var chunkUiDirty = false;

        for (final r in results) {
          doneCount++;
          if (r.bundle != null) {
            await _db.updateCourse(r.bundle!.course);
            for (final incoming in r.bundle!.tasks) {
              final prev = prevTasksMap[incoming.id];
              if (prev == null) {
                addedTasksCount++;
                changedTasks.add(incoming);
                prevTasksMap[incoming.id] = incoming;
              } else if (hasTaskMeaningfulChange(prev, incoming)) {
                if (!prev.status.isDone && incoming.status.isDone) {
                  newlySubmittedCount++;
                } else {
                  otherUpdatedCount++;
                }
                changedTasks.add(incoming);
                prevTasksMap[incoming.id] = incoming;
              }
            }
            for (final stub in r.bundle!.gradeStubs) {
              final prevGrade = prevGradesMap[stub.taskId];
              if (prevGrade == null || _hasGradeStubChange(prevGrade, stub)) {
                changedStubs.add(stub);
                prevGradesMap[stub.taskId] = stub;
              }
            }
            if (r.fetchExtras) {
              await _db.replaceCourseFiles(r.course.id, r.bundle!.files);
              chunkUiDirty = true;
            }
          } else {
            failedCourses++;
          }
        }

        if (changedTasks.isNotEmpty) {
          await _db.upsertTasksPreservingFlags(changedTasks);
          chunkUiDirty = true;
        }
        if (changedStubs.isNotEmpty) {
          await _db.upsertGradeStubsPreservingCache(changedStubs);
          chunkUiDirty = true;
        }

        // 本批有真实变动（例如刚交的作业已变状态）立刻刷新界面，无需等剩余批次
        if (chunkUiDirty) {
          await _reloadFromDb();
          notifyListeners();
        }
      }

      // 持久化 6 小时课程入口令牌，下次冷启动依然直连 work/list
      await _db.setPref(
        'chaoxing_token_cache_v1',
        _chaoxing.exportTokenCacheJson(),
      );

      await _reloadFromDb();
      final elapsedSec = (sw.elapsedMilliseconds / 1000).toStringAsFixed(1);
      if (activeCourses.isEmpty) {
        statusBanner = '学习通同步完成（0 门课程，可在「工具」页同步日志核对账号）';
      } else if (failedCourses > 0) {
        statusBanner =
            '同步完成（${elapsedSec}s，${activeCourses.length - failedCourses}/${activeCourses.length} 门成功）';
      } else {
        final diffParts = <String>[];
        if (newlySubmittedCount > 0) diffParts.add('$newlySubmittedCount 项已交更新');
        if (addedTasksCount > 0) diffParts.add('新增 $addedTasksCount 项');
        if (otherUpdatedCount > 0) diffParts.add('变动 $otherUpdatedCount 项');
        statusBanner = diffParts.isEmpty
            ? '学习通已是最新（${elapsedSec}s）'
            : '同步完成（${elapsedSec}s）：${diffParts.join(' · ')}';
      }
    } on SessionExpiredException catch (e) {
      lastError = e.message;
      hasChaoxingSession = false;
      statusBanner = null;
    } on RiskControlException catch (e) {
      lastError = e.message;
      statusBanner = null;
    } catch (e) {
      lastError = '学习通同步出错：$e';
      statusBanner = null;
    } finally {
      isSyncing = false;
      notifyListeners();
    }

    // 不阻塞主刷新提示：后台静默补齐未缓存分数的「已完成」作业
    if (hasChaoxingSession && lastError == null) {
      unawaited(fetchMissingGrades(maxBatch: 15, completedOnly: true));
    }
  }

  Future<void> syncYuketang() async {
    if (isSyncing) return;
    final cookie = await _sessionStore.readYuketangCookie();
    if (cookie == null || cookie.isEmpty) {
      lastError = '尚未连接雨课堂，请先在「工具」页通过官方网页登录。';
      notifyListeners();
      return;
    }

    _yuketang.host = yuketangHost;
    isSyncing = true;
    lastError = null;
    statusBanner = '正在同步雨课堂课程…';
    notifyListeners();

    try {
      final fetchedCourses = await _yuketang.fetchCourses(
        cookieHeader: cookie,
        onAudit: _recordAudit,
      );
      await _db.upsertCoursesPreservingSettings(fetchedCourses);
      _courses = await _db.getAllCourses();
      notifyListeners();

      final activeCourses = _courses
          .where((c) =>
              c.platform == 'yuketang' &&
              c.trackingMode != CourseTrackingMode.hidden)
          .toList();

      for (var i = 0; i < activeCourses.length; i++) {
        final c = activeCourses[i];
        statusBanner =
            '雨课堂同步中（${i + 1}/${activeCourses.length}）：${c.name}';
        notifyListeners();

        final bundle = await _yuketang.syncCourse(
          course: c,
          cookieHeader: cookie,
          fetchTaskPoints: c.trackingMode == CourseTrackingMode.full,
          fetchFiles: c.trackingMode == CourseTrackingMode.full,
          onAudit: _recordAudit,
        );
        await _db.updateCourse(bundle.course);
        await _db.upsertTasksPreservingFlags(bundle.tasks);
        await _db.upsertGradeStubsPreservingCache(bundle.gradeStubs);
        if (c.trackingMode == CourseTrackingMode.full) {
          await _db.replaceCourseFiles(c.id, bundle.files);
        }
      }

      await _reloadFromDb();
      statusBanner = '雨课堂同步完成（${activeCourses.length} 门课程）';
    } on SessionExpiredException catch (e) {
      lastError = e.message;
      hasYuketangSession = false;
      statusBanner = null;
    } on RiskControlException catch (e) {
      lastError = e.message;
      statusBanner = null;
    } catch (e) {
      lastError = '雨课堂同步出错：$e';
      statusBanner = null;
    } finally {
      isSyncing = false;
      notifyListeners();
    }
  }

  /// 按需拉取尚未缓存分数的已交作业详情（优先拉取「已完成」条目，已缓存条目 0 网络请求）
  Future<int> fetchMissingGrades({
    int maxBatch = 25,
    bool completedOnly = false,
  }) async {
    if (isLoadingGrades) return 0;
    final cookie = await _sessionStore.readChaoxingCookie();
    if (cookie == null || cookie.isEmpty) {
      lastError = '请先连接学习通账号后再拉取批阅分数（雨课堂分数在同步课程时已自动带出）。';
      notifyListeners();
      return 0;
    }

    final candidates = visibleGrades
        .where((g) =>
            g.taskId.startsWith('chaoxing:') &&
            g.score == null &&
            g.ratingLabel == null &&
            g.detailUrl != null &&
            g.detailUrl!.isNotEmpty &&
            (!completedOnly || !g.statusLabel.contains('待批')))
        .toList();

    // 优先拉取已批阅（已完成），再核对「待批阅」条目是否已出分
    candidates.sort((a, b) {
      final aPending = a.statusLabel.contains('待批') ? 1 : 0;
      final bPending = b.statusLabel.contains('待批') ? 1 : 0;
      return aPending.compareTo(bPending);
    });

    final targets = candidates.take(maxBatch).toList();
    if (targets.isEmpty) return 0;

    isLoadingGrades = true;
    lastError = null;
    notifyListeners();

    var updatedCount = 0;
    try {
      for (final stub in targets) {
        final detail = await _chaoxing.fetchGradeDetail(
          stub: stub,
          cookieHeader: cookie,
          onAudit: _recordAudit,
        );
        if (detail != null) {
          await _db.saveGrade(detail);
          updatedCount++;
        }
      }
      await _reloadFromDb();
    } on SessionExpiredException catch (e) {
      lastError = e.message;
      hasChaoxingSession = false;
    } on RiskControlException catch (e) {
      lastError = e.message;
    } catch (e) {
      lastError = '拉取分数失败：$e';
    } finally {
      isLoadingGrades = false;
      notifyListeners();
    }
    return updatedCount;
  }

  Future<void> refreshSingleGrade(GradeItem item) async {
    if (!item.taskId.startsWith('chaoxing:')) return;
    final cookie = await _sessionStore.readChaoxingCookie();
    if (cookie == null || cookie.isEmpty) return;
    isLoadingGrades = true;
    notifyListeners();
    try {
      final detail = await _chaoxing.fetchGradeDetail(
        stub: item,
        cookieHeader: cookie,
        onAudit: _recordAudit,
      );
      if (detail != null) {
        await _db.saveGrade(detail);
        await _reloadFromDb();
      }
    } finally {
      isLoadingGrades = false;
      notifyListeners();
    }
  }

  Future<List<CourseFileItem>> loadCourseFiles(String courseId) =>
      _db.getCourseFiles(courseId);

  /// 导出可见待办为 .ics 日历文件并调起系统分享导入日历
  Future<int> exportAndShareIcs() async {
    final targets = visibleAgendaTasks
        .where((t) => !t.status.isDone && t.deadline != null)
        .toList();
    if (targets.isEmpty) return 0;

    final icsContent = IcsExportService.generateCalendar(targets);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/campus_ddl_schedule.ics');
    await file.writeAsString(icsContent);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'text/calendar')],
      subject: '高校 DDL 助手 · 作业与考试日历',
    );
    return targets.length;
  }

  // -------------------- AI 整理与识图引擎（云端官方 Key + 本地离线小模型） --------------------

  Future<void> saveCloudAiSettings({
    required CloudAiConfig config,
    String? apiKey,
  }) async {
    cloudAiConfig = config;
    await _db.setPref('ai_preset_id', config.presetId);
    await _db.setPref('ai_custom_base_url', config.customBaseUrl.trim());
    await _db.setPref('ai_custom_model', config.customModel.trim());
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      await _sessionStore.saveCloudAiKey(apiKey.trim());
      hasCloudAiKey = true;
    }
    notifyListeners();
  }

  Future<void> clearCloudAiKey() async {
    await _sessionStore.clearCloudAiKey();
    hasCloudAiKey = false;
    notifyListeners();
  }

  Future<String> testCloudAiConnection({
    CloudAiConfig? overrideConfig,
    String? overrideApiKey,
  }) async {
    final cfg = overrideConfig ?? cloudAiConfig;
    final key = (overrideApiKey != null && overrideApiKey.trim().isNotEmpty)
        ? overrideApiKey.trim()
        : (await _sessionStore.readCloudAiKey() ?? '');
    return _cloudAi.testConnection(config: cfg, apiKey: key);
  }

  Future<List<ParsedTaskDraft>> extractWithCloudAiText(String rawText) async {
    final key = await _sessionStore.readCloudAiKey() ?? '';
    return _cloudAi.extractFromText(
      config: cloudAiConfig,
      apiKey: key,
      text: rawText,
    );
  }

  Future<List<ParsedTaskDraft>> extractWithCloudAiImage({
    required String imagePath,
    String? fallbackOcrText,
  }) async {
    final key = await _sessionStore.readCloudAiKey() ?? '';
    return _cloudAi.extractFromImage(
      config: cloudAiConfig,
      apiKey: key,
      imagePath: imagePath,
      fallbackOcrText: fallbackOcrText,
    );
  }
}
