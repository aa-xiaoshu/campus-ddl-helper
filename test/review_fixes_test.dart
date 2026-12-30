import 'dart:convert';

import 'package:campus_ddl/adapters/chaoxing/chaoxing_adapter.dart';
import 'package:campus_ddl/adapters/platform_adapter.dart';
import 'package:campus_ddl/core/models/audit_log_entry.dart';
import 'package:campus_ddl/core/models/course_file.dart';
import 'package:campus_ddl/core/models/course_item.dart';
import 'package:campus_ddl/core/models/grade_item.dart';
import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/data/app_controller.dart';
import 'package:campus_ddl/data/local_database.dart';
import 'package:campus_ddl/data/secure_session_store.dart';
import 'package:campus_ddl/services/backup_service.dart';
import 'package:campus_ddl/services/chinese_notice_parser.dart';
import 'package:campus_ddl/services/exam_week_helper.dart';
import 'package:campus_ddl/services/local_reminder_service.dart';
import 'package:campus_ddl/services/share_intake_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemDb extends LocalDatabase {
  final List<CourseItem> courses = [];
  final List<TaskItem> tasks = [];
  final List<GradeItem> grades = [];
  final Map<String, String> prefs = {'chaoxing_grade_parser_ver': '2'};

  @override
  Future<List<CourseItem>> getAllCourses() async => List.of(courses);

  @override
  Future<void> upsertCoursesPreservingSettings(List<CourseItem> incoming) async {
    for (final c in incoming) {
      courses.removeWhere((e) => e.id == c.id);
      courses.add(c);
    }
  }

  @override
  Future<void> updateCourse(CourseItem course) async {
    courses.removeWhere((e) => e.id == course.id);
    courses.add(course);
  }

  @override
  Future<List<TaskItem>> getAllTasks() async => List.of(tasks);

  @override
  Future<void> saveTask(TaskItem task) async {
    tasks.removeWhere((e) => e.id == task.id);
    tasks.add(task);
  }

  @override
  Future<void> upsertTasksPreservingFlags(List<TaskItem> incoming) async {
    for (final t in incoming) {
      tasks.removeWhere((e) => e.id == t.id);
      tasks.add(t);
    }
  }

  @override
  Future<List<GradeItem>> getAllGrades() async => List.of(grades);

  @override
  Future<void> upsertGradeStubsPreservingCache(List<GradeItem> stubs) async {
    for (final g in stubs) {
      grades.removeWhere((e) => e.taskId == g.taskId);
      grades.add(g);
    }
  }

  @override
  Future<void> replaceCourseFiles(String courseId, List<CourseFileItem> files) async {}

  @override
  Future<List<AuditLogEntry>> getRecentAuditLogs({int limit = 80}) async => const [];

  @override
  Future<Map<String, String>> getAllPrefs() async => Map.of(prefs);

  @override
  Future<void> setPref(String key, String value) async {
    prefs[key] = value;
  }

  @override
  Future<void> clearChaoxingCachedScores() async {}
}

class _MemSession extends SecureSessionStore {
  @override
  Future<String?> readChaoxingCookie() async => 'fid=23112; _uid=1';
  @override
  Future<String?> readYuketangCookie() async => null;
  @override
  Future<String> readYuketangHost() async => 'changjiang.yuketang.cn';
  @override
  Future<String?> readCloudAiKey() async => null;
}

class _FakeChaoxingAdapter extends ChaoxingAdapter {
  int courseListCalls = 0;
  int examFetchCalls = 0;
  int extrasFetchCalls = 0;
  DateTime workDeadline = DateTime(2027, 1, 10, 23, 59);
  bool injectExamOnFetch = false;

  @override
  Future<List<CourseItem>> fetchCourses({
    required String cookieHeader,
    void Function(AuditLogEntry entry)? onAudit,
  }) async {
    courseListCalls++;
    return const [
      CourseItem(
        id: 'chaoxing:100',
        platform: 'chaoxing',
        courseId: '100',
        clazzId: '200',
        cpi: '300',
        name: '高等代数',
        teacher: '张老师',
      ),
    ];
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
    if (fetchExams) examFetchCalls++;
    if (fetchTaskPoints || fetchFiles) extrasFetchCalls++;

    final tasks = <TaskItem>[
      TaskItem(
        id: 'chaoxing:work:100:1',
        title: '第八次作业',
        kind: TaskKind.assignment,
        source: TaskSource.chaoxing,
        status: TaskStatus.pending,
        courseId: course.id,
        courseName: course.name,
        deadline: workDeadline,
        updatedAt: DateTime(2026, 12, 30),
      ),
      if (fetchExams && injectExamOnFetch)
        TaskItem(
          id: 'chaoxing:exam:100:9',
          title: '高等代数期末机考',
          kind: TaskKind.exam,
          source: TaskSource.chaoxing,
          status: TaskStatus.pending,
          courseId: course.id,
          courseName: course.name,
          deadline: DateTime(2027, 1, 12, 9, 0),
          updatedAt: DateTime(2026, 12, 30),
        ),
    ];
    return CourseSyncBundle(
      course: course.copyWith(lastSyncedAt: DateTime.now()),
      tasks: tasks,
      files: const [],
      gradeStubs: const [],
    );
  }
}

void main() {
  test('频繁刷新不会推迟新考试：08:00 初查后在 08:10/08:20 刷作业，08:30 仍必须查考试', () async {
    final db = _MemDb();
    final fakeCx = _FakeChaoxingAdapter();
    final ctrl = AppController(
      database: db,
      sessionStore: _MemSession(),
      chaoxingAdapter: fakeCx,
    );
    await ctrl.initialize();

    final t0800 = DateTime(2026, 12, 30, 8, 0);
    await ctrl.syncChaoxing(nowOverride: t0800);
    expect(fakeCx.courseListCalls, 1);
    expect(fakeCx.examFetchCalls, 1);
    expect(fakeCx.extrasFetchCalls, 1);

    // 08:05 老师发布新考试；08:10 和 08:20 普通刷新只刷作业，不应推进考试时间戳
    fakeCx.injectExamOnFetch = true;
    await ctrl.syncChaoxing(nowOverride: DateTime(2026, 12, 30, 8, 10));
    await ctrl.syncChaoxing(nowOverride: DateTime(2026, 12, 30, 8, 20));
    expect(fakeCx.examFetchCalls, 1);
    expect(ctrl.lastExamSyncedAtFor('chaoxing:100'), t0800);

    // 08:30 满 30 分钟：必须触发考试拉取并成功发现新考试
    await ctrl.syncChaoxing(nowOverride: DateTime(2026, 12, 30, 8, 30));
    expect(fakeCx.examFetchCalls, 2);
    expect(
      ctrl.visibleAgendaTasks.any((t) => t.title == '高等代数期末机考'),
      isTrue,
    );
  });

  test('同步检测到老师把作业截止时间提前时，生成 DDL 变更告警与摘要', () async {
    final db = _MemDb();
    final fakeCx = _FakeChaoxingAdapter();
    final ctrl = AppController(
      database: db,
      sessionStore: _MemSession(),
      chaoxingAdapter: fakeCx,
    );
    await ctrl.initialize();

    await ctrl.syncChaoxing(nowOverride: DateTime(2026, 12, 30, 8, 0));
    expect(ctrl.recentDeadlineChanges, isEmpty);

    // 老师把第八次作业从 1月10日 23:59 提前到 1月8日 18:00
    fakeCx.workDeadline = DateTime(2027, 1, 8, 18, 0);
    await ctrl.syncChaoxing(nowOverride: DateTime(2026, 12, 30, 8, 15));

    expect(ctrl.recentDeadlineChanges, hasLength(1));
    final change = ctrl.recentDeadlineChanges.first;
    expect(change.title, '第八次作业');
    expect(change.isEarlier, isTrue);
    expect(change.formatDelta(), '2天5小时');
    expect(ctrl.statusBanner, contains('1 项截止提前'));
  });

  test('重复导入自动去重，改期再次导入原地更新截止时间不产生重复卡片', () async {
    final db = _MemDb();
    final ctrl = AppController(
      database: db,
      sessionStore: _MemSession(),
    );
    await ctrl.initialize();

    final first = await ctrl.importDrafts(
      [
        ParsedTaskDraft(
          title: '高代期末考试',
          kind: TaskKind.exam,
          courseName: '高等代数',
          deadline: DateTime(2027, 1, 8, 14, 30),
        ),
      ],
      source: TaskSource.ocrImport,
    );
    expect(first.added, 1);
    expect(first.skippedDuplicates, 0);

    // 第二次导入完全相同条目 -> 跳过重复
    final second = await ctrl.importDrafts(
      [
        ParsedTaskDraft(
          title: '高代期末考试',
          kind: TaskKind.exam,
          courseName: '高等代数',
          deadline: DateTime(2027, 1, 8, 14, 30),
        ),
      ],
      source: TaskSource.ocrImport,
    );
    expect(second.added, 0);
    expect(second.skippedDuplicates, 1);
    expect(ctrl.visibleAgendaTasks, hasLength(1));

    // 第三次改期为 1月11日 -> 原地更新，仍然只有 1 条
    final third = await ctrl.importDrafts(
      [
        ParsedTaskDraft(
          title: '高代期末考试',
          kind: TaskKind.exam,
          courseName: '高等代数',
          deadline: DateTime(2027, 1, 11, 8, 30),
        ),
      ],
      source: TaskSource.textParse,
    );
    expect(third.added, 0);
    expect(third.updated, 1);
    expect(ctrl.visibleAgendaTasks, hasLength(1));
    expect(ctrl.visibleAgendaTasks.first.deadline, DateTime(2027, 1, 11, 8, 30));
  });

  test('BackupService 备份严格排除 Cookie/Key/临时授权链接并能无损往返恢复', () {
    final now = DateTime(2026, 12, 30, 15, 0);
    final raw = BackupService.encodeBackupJson(
      courses: const [
        CourseItem(
          id: 'chaoxing:100',
          platform: 'chaoxing',
          courseId: '100',
          clazzId: '200',
          cpi: 'SECRET_CPI_999',
          name: '高等代数',
          teacher: '张老师',
          trackingMode: CourseTrackingMode.ddlOnly,
        ),
      ],
      tasks: [
        TaskItem(
          id: 'local:1',
          title: '实验报告',
          kind: TaskKind.assignment,
          source: TaskSource.manual,
          status: TaskStatus.pending,
          deadline: DateTime(2027, 1, 5, 23, 59),
          externalUrl:
              'https://mooc1.chaoxing.com/mooc2/work/task?workId=1&enc=SECRET_ENC&cpi=999',
          attachmentPath: '/data/user/0/app/files/attachments/a.pdf',
          attachmentName: 'a.pdf',
          isPinned: true,
          updatedAt: now,
        ),
      ],
      grades: [
        GradeItem(
          taskId: 'chaoxing:work:100:1',
          courseId: 'chaoxing:100',
          courseName: '高等代数',
          title: '小测4',
          statusLabel: '已出分',
          score: 80,
          fullScore: 100,
          detailUrl: 'https://mooc1.chaoxing.com/work/view?enc=SECRET_ENC',
          cachedAt: now,
        ),
      ],
      prefs: const {
        'show_exams': '1',
        'chaoxing_token_cache_v1': '{"secret":"token"}',
        'session_chaoxing_cookie_v1': 'fid=23112; vc3=secret',
      },
      exportedAt: now,
    );

    // 严禁包含任何敏感词或临时令牌
    expect(raw, isNot(contains('SECRET_ENC')));
    expect(raw, isNot(contains('SECRET_CPI_999')));
    expect(raw, isNot(contains('chaoxing_token_cache_v1')));
    expect(raw, isNot(contains('session_chaoxing_cookie_v1')));
    expect(jsonDecode(raw)['schemaVersion'], 1);

    final restored = BackupService.decodeBackupJson(raw);
    expect(restored.tasks, hasLength(1));
    expect(restored.tasks.first.title, '实验报告');
    expect(restored.tasks.first.isPinned, isTrue);
    expect(restored.tasks.first.externalUrl, isNull);
    expect(restored.courses.first.trackingMode, CourseTrackingMode.ddlOnly);
    expect(restored.grades.first.score, 80);
    expect(restored.prefs, {'show_exams': '1'});
  });

  test('LocalReminderService 准确计算提前 3天/24h/2h/30m 及自定义提醒点并跳过已完成/已过期', () {
    final now = DateTime(2026, 12, 30, 16, 0);
    final tasks = [
      TaskItem(
        id: 'local:exam1',
        title: '高等代数期末',
        kind: TaskKind.exam,
        source: TaskSource.manual,
        status: TaskStatus.pending,
        courseName: '高等代数',
        deadline: DateTime(2027, 1, 5, 9, 0),
        location: '江安一教A座302',
        seatNumber: '18号',
        updatedAt: now,
      ),
      TaskItem(
        id: 'local:done1',
        title: '已提交作业',
        kind: TaskKind.assignment,
        source: TaskSource.manual,
        status: TaskStatus.completed,
        deadline: DateTime(2027, 1, 3, 23, 59),
        updatedAt: now,
      ),
    ];

    const cfg = ReminderConfig(
      enabled: true,
      lead3Days: true,
      lead24Hours: true,
      lead2Hours: true,
      lead30Minutes: true,
      customLeadMinutes: 360, // 提前 6 小时
    );

    final triggers = LocalReminderService.buildUpcomingTriggers(
      visiblePendingTasks: tasks,
      config: cfg,
      now: now,
    );
    expect(triggers, hasLength(5));
    expect(triggers.first.title, contains('距开考还有 3 天'));
    expect(triggers.first.body, contains('江安一教A座302（座18号）'));
    expect(triggers.any((t) => t.title.contains('6 小时')), isTrue);
    expect(triggers.last.title, contains('30 分钟'));

    // 总开关默认关闭且关闭时返回 0 条
    expect(const ReminderConfig().enabled, isFalse);
    expect(ReminderConfig.fromPrefs(const {}).enabled, isFalse);
    final disabled = LocalReminderService.buildUpcomingTriggers(
      visiblePendingTasks: tasks,
      config: cfg.copyWith(enabled: false),
      now: now,
    );
    expect(disabled, isEmpty);
  });

  test('ExamWeekHelper 准确检测 2 小时内重叠的考试冲突，不误报间隔充足的考试', () {
    final now = DateTime(2026, 12, 30, 16, 0);
    final exams = [
      TaskItem(
        id: 'local:e1',
        title: '高等代数',
        kind: TaskKind.exam,
        source: TaskSource.manual,
        status: TaskStatus.pending,
        deadline: DateTime(2027, 1, 8, 8, 30),
        updatedAt: now,
      ),
      TaskItem(
        id: 'local:e2',
        title: '离散数学',
        kind: TaskKind.exam,
        source: TaskSource.manual,
        status: TaskStatus.pending,
        deadline: DateTime(2027, 1, 8, 9, 30),
        updatedAt: now,
      ),
      TaskItem(
        id: 'local:e3',
        title: '大学英语',
        kind: TaskKind.exam,
        source: TaskSource.manual,
        status: TaskStatus.pending,
        deadline: DateTime(2027, 1, 8, 14, 30),
        updatedAt: now,
      ),
    ];

    final conflicts = ExamWeekHelper.detectConflicts(exams);
    expect(conflicts, hasLength(1));
    expect(conflicts.first.first.title, '高等代数');
    expect(conflicts.first.second.title, '离散数学');
    expect(conflicts.first.gapMinutes, 60);
  });

  test('IncomingSharePayload 正确解析微信/QQ 分享的文字与图片载荷', () {
    final textPayload = IncomingSharePayload.fromMap({
      'type': 'text',
      'text': '明晚8:00交计算机网络实验报告',
    });
    expect(textPayload, isNotNull);
    expect(textPayload!.type, IncomingShareType.text);
    expect(textPayload.text, '明晚8:00交计算机网络实验报告');

    final imgPayload = IncomingSharePayload.fromMap({
      'type': 'image',
      'path': '/data/user/0/app/cache/shared_intake/share_1.jpg',
    });
    expect(imgPayload, isNotNull);
    expect(imgPayload!.type, IncomingShareType.image);
    expect(imgPayload.imagePath, endsWith('share_1.jpg'));
  });
}
