import 'dart:convert';

import '../core/brand.dart';
import '../core/models/course_item.dart';
import '../core/models/grade_item.dart';
import '../core/models/task_item.dart';

class BackupPayload {
  const BackupPayload({
    required this.schemaVersion,
    required this.exportedAt,
    required this.courses,
    required this.tasks,
    required this.grades,
    required this.prefs,
  });

  final int schemaVersion;
  final DateTime exportedAt;
  final List<CourseItem> courses;
  final List<TaskItem> tasks;
  final List<GradeItem> grades;
  final Map<String, String> prefs;
}

class BackupRestoreSummary {
  const BackupRestoreSummary({
    required this.tasksRestored,
    required this.coursesRestored,
    required this.gradesRestored,
    required this.skippedDuplicates,
  });

  final int tasksRestored;
  final int coursesRestored;
  final int gradesRestored;
  final int skippedDuplicates;
}

/// 版本化本地数据备份与恢复服务（纯 JSON，严格排除所有敏感凭证）。
/// - 绝不导出 Cookie、API Key、课程入口令牌（enc/workEnc）或带临时授权参数的平台链接；
/// - 用于换机、迁移版本或重装前保留手填待办、课程追踪开关、置顶/隐藏状态与本地已缓存成绩。
class BackupService {
  BackupService._();

  static const int currentSchemaVersion = 1;

  static const Set<String> _safePrefKeys = {
    'show_assignments',
    'show_exams',
    'show_manual',
    'show_completed',
    'show_task_points',
    'ai_preset_id',
    'ai_custom_base_url',
    'ai_custom_model',
    'reminder_enabled',
    'reminder_lead_3d',
    'reminder_lead_24h',
    'reminder_lead_2h',
    'reminder_lead_30m',
    'reminder_custom_min',
    'exam_review_progress_v1',
    'ui_bg_preset',
    'ui_bg_overlay_opacity',
    'ui_card_opacity',
    'appearance_exam_preset_id',
    'appearance_exam_overlay_opacity',
  };

  /// 清理可能含临时授权参数（enc / cpi / token / vc3）的 URL，禁止写入备份文件
  static String? sanitizeUrlForBackup(String? url) {
    if (url == null || url.trim().isEmpty) return null;
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;
    final hasSensitiveQuery = uri.queryParameters.keys.any((k) {
      final lower = k.toLowerCase();
      return lower.contains('enc') ||
          lower.contains('token') ||
          lower.contains('cpi') ||
          lower.contains('cookie') ||
          lower.contains('auth') ||
          lower.contains('sign') ||
          lower.contains('key');
    });
    if (hasSensitiveQuery) return null;
    return url.trim();
  }

  static String encodeBackupJson({
    required List<CourseItem> courses,
    required List<TaskItem> tasks,
    required List<GradeItem> grades,
    required Map<String, String> prefs,
    DateTime? exportedAt,
  }) {
    final ts = exportedAt ?? DateTime.now();

    final safePrefs = <String, String>{};
    for (final entry in prefs.entries) {
      if (_safePrefKeys.contains(entry.key)) {
        safePrefs[entry.key] = entry.value;
      }
    }

    final safeTasks = tasks.map((t) {
      final map = t.toMap();
      map['external_url'] = sanitizeUrlForBackup(t.externalUrl);
      // 附件路径为本机私有目录，跨设备不可直接复用，保留文件名作提示
      map['attachment_path'] = null;
      return map;
    }).toList();

    final safeGrades = grades.map((g) {
      final map = g.toMap();
      map['detail_url'] = sanitizeUrlForBackup(g.detailUrl);
      return map;
    }).toList();

    final safeCourses = courses.map((c) {
      final map = c.toMap();
      // 清除临时 cpi 参数，重登后自动刷新
      map['cpi'] = '';
      return map;
    }).toList();

    final root = <String, Object?>{
      'schemaVersion': currentSchemaVersion,
      'app': AppBrand.codename,
      'appVersion': AppBrand.version,
      'exportedAt': ts.toIso8601String(),
      'excludesSecrets': true,
      'prefs': safePrefs,
      'courses': safeCourses,
      'tasks': safeTasks,
      'grades': safeGrades,
    };

    return const JsonEncoder.withIndent('  ').convert(root);
  }

  static BackupPayload decodeBackupJson(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('备份文件格式无效（非 JSON 对象）');
    }
    final schemaVersion = decoded['schemaVersion'];
    if (schemaVersion is! int || schemaVersion < 1) {
      throw const FormatException('缺少有效的 schemaVersion 字段，无法识别为高校 DDL 助手备份');
    }

    final exportedAtRaw = decoded['exportedAt']?.toString();
    final exportedAt =
        (exportedAtRaw != null ? DateTime.tryParse(exportedAtRaw) : null) ??
            DateTime.now();

    final coursesRaw = decoded['courses'];
    final tasksRaw = decoded['tasks'];
    final gradesRaw = decoded['grades'];
    final prefsRaw = decoded['prefs'];

    final courses = <CourseItem>[];
    if (coursesRaw is List) {
      for (final item in coursesRaw) {
        if (item is Map) {
          courses.add(CourseItem.fromMap(item.cast<String, Object?>()));
        }
      }
    }

    final tasks = <TaskItem>[];
    if (tasksRaw is List) {
      for (final item in tasksRaw) {
        if (item is Map) {
          tasks.add(TaskItem.fromMap(item.cast<String, Object?>()));
        }
      }
    }

    final grades = <GradeItem>[];
    if (gradesRaw is List) {
      for (final item in gradesRaw) {
        if (item is Map) {
          grades.add(GradeItem.fromMap(item.cast<String, Object?>()));
        }
      }
    }

    final prefs = <String, String>{};
    if (prefsRaw is Map) {
      prefsRaw.forEach((k, v) {
        final key = k.toString();
        if (_safePrefKeys.contains(key) && v != null) {
          prefs[key] = v.toString();
        }
      });
    }

    return BackupPayload(
      schemaVersion: schemaVersion,
      exportedAt: exportedAt,
      courses: courses,
      tasks: tasks,
      grades: grades,
      prefs: prefs,
    );
  }
}
