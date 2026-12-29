class GradeItem {
  const GradeItem({
    required this.taskId,
    required this.courseId,
    required this.courseName,
    required this.title,
    required this.statusLabel,
    this.score,
    this.fullScore,
    this.ratingLabel,
    this.teacherComment,
    this.timeRangeText,
    this.detailUrl,
    this.isHidden = false,
    required this.cachedAt,
  });

  /// 与 TaskItem.id 对齐，例如 `chaoxing:work:<courseId>:<workId>`
  final String taskId;
  final String courseId;
  final String courseName;
  final String title;
  final String statusLabel; // 已完成 / 待批阅
  final double? score;
  final double? fullScore;
  final String? ratingLabel; // 兼容等级制（优/良/中/A/B 等）
  final String? teacherComment;
  final String? timeRangeText;
  final String? detailUrl;
  final bool isHidden;
  final DateTime cachedAt;

  bool get hasNumericScore => score != null;

  String get displayGrade {
    if (ratingLabel != null && ratingLabel!.isNotEmpty && score == null) {
      return ratingLabel!;
    }
    if (score != null) {
      final s = score! == score!.roundToDouble()
          ? score!.toInt().toString()
          : score!.toStringAsFixed(1);
      if (fullScore != null && fullScore! > 0) {
        final f = fullScore! == fullScore!.roundToDouble()
            ? fullScore!.toInt().toString()
            : fullScore!.toStringAsFixed(1);
        return '$s / $f';
      }
      return '$s 分';
    }
    return statusLabel;
  }

  GradeItem copyWith({
    String? statusLabel,
    double? score,
    double? fullScore,
    String? ratingLabel,
    String? teacherComment,
    String? timeRangeText,
    String? detailUrl,
    bool? isHidden,
    DateTime? cachedAt,
  }) {
    return GradeItem(
      taskId: taskId,
      courseId: courseId,
      courseName: courseName,
      title: title,
      statusLabel: statusLabel ?? this.statusLabel,
      score: score ?? this.score,
      fullScore: fullScore ?? this.fullScore,
      ratingLabel: ratingLabel ?? this.ratingLabel,
      teacherComment: teacherComment ?? this.teacherComment,
      timeRangeText: timeRangeText ?? this.timeRangeText,
      detailUrl: detailUrl ?? this.detailUrl,
      isHidden: isHidden ?? this.isHidden,
      cachedAt: cachedAt ?? this.cachedAt,
    );
  }

  Map<String, Object?> toMap() => {
        'task_id': taskId,
        'course_id': courseId,
        'course_name': courseName,
        'title': title,
        'status_label': statusLabel,
        'score': score,
        'full_score': fullScore,
        'rating_label': ratingLabel,
        'teacher_comment': teacherComment,
        'time_range_text': timeRangeText,
        'detail_url': detailUrl,
        'is_hidden': isHidden ? 1 : 0,
        'cached_at_ms': cachedAt.millisecondsSinceEpoch,
      };

  static GradeItem fromMap(Map<String, Object?> map) {
    final ms = map['cached_at_ms'] as int?;
    return GradeItem(
      taskId: map['task_id'] as String,
      courseId: map['course_id'] as String,
      courseName: map['course_name'] as String,
      title: map['title'] as String,
      statusLabel: map['status_label'] as String? ?? '已完成',
      score: (map['score'] as num?)?.toDouble(),
      fullScore: (map['full_score'] as num?)?.toDouble(),
      ratingLabel: map['rating_label'] as String?,
      teacherComment: map['teacher_comment'] as String?,
      timeRangeText: map['time_range_text'] as String?,
      detailUrl: map['detail_url'] as String?,
      isHidden: (map['is_hidden'] as int? ?? 0) == 1,
      cachedAt:
          ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : DateTime.now(),
    );
  }
}
