import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/models/audit_log_entry.dart';
import '../core/models/course_file.dart';
import '../core/models/course_item.dart';
import '../core/models/grade_item.dart';
import '../core/models/task_item.dart';

/// 本地 SQLite 持久化层（零云端服务器，所有数据仅保存在本机）。
/// 同步平台数据时保留用户的「单条隐藏」「置顶」「课程追踪模式」及「已缓存成绩」。
class LocalDatabase {
  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    final basePath = await getDatabasesPath();
    final dbPath = p.join(basePath, 'campus_ddl_v1.db');
    _db = await openDatabase(
      dbPath,
      version: 2,
      onUpgrade: (database, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          try {
            await database
                .execute('ALTER TABLE tasks ADD COLUMN attachment_path TEXT');
          } catch (_) {}
          try {
            await database
                .execute('ALTER TABLE tasks ADD COLUMN attachment_name TEXT');
          } catch (_) {}
        }
      },
      onCreate: (database, version) async {
        await database.execute('''
          CREATE TABLE courses (
            id TEXT PRIMARY KEY,
            platform TEXT NOT NULL,
            course_id TEXT NOT NULL,
            clazz_id TEXT NOT NULL,
            cpi TEXT NOT NULL,
            name TEXT NOT NULL,
            teacher TEXT NOT NULL,
            completed_tasks INTEGER NOT NULL DEFAULT 0,
            total_tasks INTEGER NOT NULL DEFAULT 0,
            tracking_mode TEXT NOT NULL DEFAULT 'full',
            last_synced_ms INTEGER
          )
        ''');

        await database.execute('''
          CREATE TABLE tasks (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            kind TEXT NOT NULL,
            source TEXT NOT NULL,
            status TEXT NOT NULL,
            course_id TEXT,
            course_name TEXT,
            deadline_ms INTEGER,
            deadline_label TEXT,
            location TEXT,
            seat_number TEXT,
            note TEXT,
            external_url TEXT,
            raw_answer_id TEXT,
            attachment_path TEXT,
            attachment_name TEXT,
            is_pinned INTEGER NOT NULL DEFAULT 0,
            is_hidden INTEGER NOT NULL DEFAULT 0,
            updated_at_ms INTEGER NOT NULL
          )
        ''');

        await database.execute('''
          CREATE TABLE grades (
            task_id TEXT PRIMARY KEY,
            course_id TEXT NOT NULL,
            course_name TEXT NOT NULL,
            title TEXT NOT NULL,
            status_label TEXT NOT NULL,
            score REAL,
            full_score REAL,
            rating_label TEXT,
            teacher_comment TEXT,
            time_range_text TEXT,
            detail_url TEXT,
            is_hidden INTEGER NOT NULL DEFAULT 0,
            cached_at_ms INTEGER NOT NULL
          )
        ''');

        await database.execute('''
          CREATE TABLE course_files (
            id TEXT PRIMARY KEY,
            course_id TEXT NOT NULL,
            data_id TEXT NOT NULL,
            name TEXT NOT NULL,
            file_type TEXT NOT NULL,
            is_folder INTEGER NOT NULL DEFAULT 0,
            open_url TEXT
          )
        ''');

        await database.execute('''
          CREATE TABLE audit_logs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ts_ms INTEGER NOT NULL,
            platform TEXT NOT NULL,
            method TEXT NOT NULL,
            endpoint TEXT NOT NULL,
            status_code INTEGER NOT NULL,
            summary TEXT NOT NULL,
            tripped INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await database.execute('''
          CREATE TABLE prefs (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  // -------------------- Courses --------------------

  Future<List<CourseItem>> getAllCourses() async {
    final database = await db;
    final rows = await database.query('courses', orderBy: 'name ASC');
    return rows.map(CourseItem.fromMap).toList();
  }

  /// 同步课程时保留用户已设置的 tracking_mode 与已有进度
  Future<void> upsertCoursesPreservingSettings(List<CourseItem> incoming) async {
    final database = await db;
    final existingRows = await database.query('courses');
    final existingMap = {
      for (final r in existingRows) r['id'] as String: CourseItem.fromMap(r),
    };

    final batch = database.batch();
    for (final c in incoming) {
      final prev = existingMap[c.id];
      final merged = prev == null
          ? c
          : c.copyWith(
              trackingMode: prev.trackingMode,
              completedTasks:
                  c.totalTasks > 0 ? c.completedTasks : prev.completedTasks,
              totalTasks: c.totalTasks > 0 ? c.totalTasks : prev.totalTasks,
            );
      batch.insert(
        'courses',
        merged.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> updateCourse(CourseItem course) async {
    final database = await db;
    await database.insert(
      'courses',
      course.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // -------------------- Tasks --------------------

  Future<List<TaskItem>> getAllTasks() async {
    final database = await db;
    final rows = await database.query('tasks');
    return rows.map(TaskItem.fromMap).toList();
  }

  /// 同步平台任务时保留用户对单条任务的 is_hidden、is_pinned 与本地附件绑定
  Future<void> upsertTasksPreservingFlags(List<TaskItem> incoming) async {
    final database = await db;
    final existingRows = await database.query(
      'tasks',
      columns: ['id', 'is_hidden', 'is_pinned', 'attachment_path', 'attachment_name'],
    );
    final hiddenMap = <String, bool>{};
    final pinnedMap = <String, bool>{};
    final attachPathMap = <String, String?>{};
    final attachNameMap = <String, String?>{};
    for (final r in existingRows) {
      final id = r['id'] as String;
      hiddenMap[id] = (r['is_hidden'] as int? ?? 0) == 1;
      pinnedMap[id] = (r['is_pinned'] as int? ?? 0) == 1;
      attachPathMap[id] = r['attachment_path'] as String?;
      attachNameMap[id] = r['attachment_name'] as String?;
    }

    final batch = database.batch();
    for (final t in incoming) {
      final merged = t.copyWith(
        isHidden: hiddenMap[t.id] ?? t.isHidden,
        isPinned: pinnedMap[t.id] ?? t.isPinned,
        attachmentPath: t.attachmentPath ?? attachPathMap[t.id],
        attachmentName: t.attachmentName ?? attachNameMap[t.id],
      );
      batch.insert(
        'tasks',
        merged.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> saveTask(TaskItem task) async {
    final database = await db;
    await database.insert(
      'tasks',
      task.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteTask(String id) async {
    final database = await db;
    await database.delete('tasks', where: 'id = ?', whereArgs: [id]);
  }

  // -------------------- Grades --------------------

  Future<List<GradeItem>> getAllGrades() async {
    final database = await db;
    final rows = await database.query('grades', orderBy: 'cached_at_ms DESC');
    return rows.map(GradeItem.fromMap).toList();
  }

  /// 写入成绩占位条时，如果本地已经缓存了分数/评语，绝不覆盖清空，同时保留 is_hidden
  Future<void> upsertGradeStubsPreservingCache(List<GradeItem> stubs) async {
    final database = await db;
    final existingRows = await database.query('grades');
    final existingMap = {
      for (final r in existingRows) r['task_id'] as String: GradeItem.fromMap(r),
    };

    final batch = database.batch();
    for (final s in stubs) {
      final prev = existingMap[s.taskId];
      if (prev != null) {
        final merged = prev.copyWith(
          detailUrl: s.detailUrl ?? prev.detailUrl,
          statusLabel:
              (prev.score != null || prev.ratingLabel != null) ? prev.statusLabel : s.statusLabel,
        );
        batch.insert(
          'grades',
          merged.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } else {
        batch.insert(
          'grades',
          s.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    }
    await batch.commit(noResult: true);
  }

  Future<void> saveGrade(GradeItem grade) async {
    final database = await db;
    await database.insert(
      'grades',
      grade.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 解析规则升级后重置学习通已缓存的分数，使下次同步自动按新规则校准总分
  Future<void> clearChaoxingCachedScores() async {
    final database = await db;
    await database.update(
      'grades',
      {'score': null, 'rating_label': null},
      where: "task_id LIKE 'chaoxing:%'",
    );
  }

  // -------------------- Course Files --------------------

  Future<void> replaceCourseFiles(String courseId, List<CourseFileItem> files) async {
    final database = await db;
    final batch = database.batch();
    batch.delete('course_files', where: 'course_id = ?', whereArgs: [courseId]);
    for (final f in files) {
      batch.insert(
        'course_files',
        f.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<CourseFileItem>> getCourseFiles(String courseId) async {
    final database = await db;
    final rows = await database.query(
      'course_files',
      where: 'course_id = ?',
      whereArgs: [courseId],
      orderBy: 'is_folder DESC, name ASC',
    );
    return rows.map(CourseFileItem.fromMap).toList();
  }

  // -------------------- Audit Logs --------------------

  Future<void> insertAuditLog(AuditLogEntry entry) async {
    final database = await db;
    await database.insert('audit_logs', entry.toMap());
    // 只保留最近 200 条日志，防止无限增长
    await database.execute('''
      DELETE FROM audit_logs WHERE id NOT IN (
        SELECT id FROM audit_logs ORDER BY id DESC LIMIT 200
      )
    ''');
  }

  Future<List<AuditLogEntry>> getRecentAuditLogs({int limit = 80}) async {
    final database = await db;
    final rows = await database.query(
      'audit_logs',
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.map(AuditLogEntry.fromMap).toList();
  }

  // -------------------- Preferences --------------------

  Future<Map<String, String>> getAllPrefs() async {
    final database = await db;
    final rows = await database.query('prefs');
    return {for (final r in rows) r['key'] as String: r['value'] as String};
  }

  Future<void> setPref(String key, String value) async {
    final database = await db;
    await database.insert(
      'prefs',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
