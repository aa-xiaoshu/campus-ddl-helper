import '../core/models/audit_log_entry.dart';
import '../core/models/course_file.dart';
import '../core/models/course_item.dart';
import '../core/models/grade_item.dart';
import '../core/models/task_item.dart';

/// 单门课程的只读同步快照
class CourseSyncBundle {
  const CourseSyncBundle({
    required this.course,
    required this.tasks,
    required this.files,
    required this.gradeStubs,
  });

  final CourseItem course;
  final List<TaskItem> tasks;
  final List<CourseFileItem> files;
  final List<GradeItem> gradeStubs;
}

/// 平台只读适配器抽象接口。
/// 后续接入雨课堂（v1.1）或其他高校教务/慕课平台，只需实现本接口即可接入看板。
abstract class LearningPlatformAdapter {
  String get platformId;
  String get displayName;

  /// 验证本地保存的会话 Cookie 是否有效，并返回课程清单
  Future<List<CourseItem>> fetchCourses({
    required String cookieHeader,
    void Function(AuditLogEntry entry)? onAudit,
  });

  /// 对单门课程执行低频只读同步（作业、考试、任务点进度、资料根目录）
  Future<CourseSyncBundle> syncCourse({
    required CourseItem course,
    required String cookieHeader,
    required bool fetchTaskPoints,
    required bool fetchFiles,
    void Function(AuditLogEntry entry)? onAudit,
  });

  /// 按需拉取单条已完成作业的分数、评级与教师批语（调用方负责本地缓存，避免重复请求）
  Future<GradeItem?> fetchGradeDetail({
    required GradeItem stub,
    required String cookieHeader,
    void Function(AuditLogEntry entry)? onAudit,
  });
}
