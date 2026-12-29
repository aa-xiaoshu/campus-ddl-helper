enum CourseTrackingMode {
  full('full', '完整追踪', '同步作业、考试、任务点进度与资料'),
  ddlOnly('ddl_only', '仅看作业与考试', '隐藏任务点进度，只看截止时间'),
  hidden('hidden', '隐藏课程', '看板与成绩页中不展示该课程');

  const CourseTrackingMode(this.code, this.label, this.description);
  final String code;
  final String label;
  final String description;

  static CourseTrackingMode fromCode(String? code) {
    return CourseTrackingMode.values.firstWhere(
      (e) => e.code == code,
      orElse: () => CourseTrackingMode.full,
    );
  }
}

class CourseItem {
  const CourseItem({
    required this.id,
    required this.platform,
    required this.courseId,
    required this.clazzId,
    required this.cpi,
    required this.name,
    required this.teacher,
    this.completedTasks = 0,
    this.totalTasks = 0,
    this.trackingMode = CourseTrackingMode.full,
    this.lastSyncedAt,
  });

  /// 稳定主键，例如 `chaoxing:266900369:154167627`
  final String id;
  final String platform;
  final String courseId;
  final String clazzId;
  final String cpi;
  final String name;
  final String teacher;
  final int completedTasks;
  final int totalTasks;
  final CourseTrackingMode trackingMode;
  final DateTime? lastSyncedAt;

  double? get progressRatio =>
      totalTasks > 0 ? (completedTasks / totalTasks).clamp(0.0, 1.0) : null;

  CourseItem copyWith({
    int? completedTasks,
    int? totalTasks,
    CourseTrackingMode? trackingMode,
    DateTime? lastSyncedAt,
  }) {
    return CourseItem(
      id: id,
      platform: platform,
      courseId: courseId,
      clazzId: clazzId,
      cpi: cpi,
      name: name,
      teacher: teacher,
      completedTasks: completedTasks ?? this.completedTasks,
      totalTasks: totalTasks ?? this.totalTasks,
      trackingMode: trackingMode ?? this.trackingMode,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'platform': platform,
        'course_id': courseId,
        'clazz_id': clazzId,
        'cpi': cpi,
        'name': name,
        'teacher': teacher,
        'completed_tasks': completedTasks,
        'total_tasks': totalTasks,
        'tracking_mode': trackingMode.code,
        'last_synced_ms': lastSyncedAt?.millisecondsSinceEpoch,
      };

  static CourseItem fromMap(Map<String, Object?> map) {
    final syncedMs = map['last_synced_ms'] as int?;
    return CourseItem(
      id: map['id'] as String,
      platform: map['platform'] as String? ?? 'chaoxing',
      courseId: map['course_id'] as String,
      clazzId: map['clazz_id'] as String,
      cpi: map['cpi'] as String? ?? '',
      name: map['name'] as String,
      teacher: map['teacher'] as String? ?? '',
      completedTasks: map['completed_tasks'] as int? ?? 0,
      totalTasks: map['total_tasks'] as int? ?? 0,
      trackingMode: CourseTrackingMode.fromCode(map['tracking_mode'] as String?),
      lastSyncedAt:
          syncedMs != null ? DateTime.fromMillisecondsSinceEpoch(syncedMs) : null,
    );
  }
}
