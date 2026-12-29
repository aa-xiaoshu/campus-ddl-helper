enum TaskKind {
  assignment('assignment', '作业'),
  exam('exam', '考试'),
  manual('manual', '待办');

  const TaskKind(this.code, this.label);
  final String code;
  final String label;

  static TaskKind fromCode(String? code) {
    return TaskKind.values.firstWhere(
      (e) => e.code == code,
      orElse: () => TaskKind.manual,
    );
  }
}

enum TaskSource {
  chaoxing('chaoxing', '学习通'),
  yuketang('yuketang', '雨课堂'),
  zhihuishu('zhihuishu', '知到/智慧树'),
  manual('manual', '手动添加'),
  textParse('text_parse', '文字提取'),
  ocrImport('ocr_import', '识图导入');

  const TaskSource(this.code, this.label);
  final String code;
  final String label;

  static TaskSource fromCode(String? code) {
    return TaskSource.values.firstWhere(
      (e) => e.code == code,
      orElse: () => TaskSource.manual,
    );
  }
}

enum TaskStatus {
  pending('pending', '待完成'),
  submitted('submitted', '待批阅'),
  completed('completed', '已完成'),
  expired('expired', '已过期');

  const TaskStatus(this.code, this.label);
  final String code;
  final String label;

  bool get isDone => this == TaskStatus.submitted || this == TaskStatus.completed;

  static TaskStatus fromCode(String? code) {
    return TaskStatus.values.firstWhere(
      (e) => e.code == code,
      orElse: () => TaskStatus.pending,
    );
  }
}

enum UrgencyBucket {
  overdue('已逾期'),
  within24h('24 小时内'),
  within72h('3 天内'),
  thisWeek('本周及更晚'),
  noDeadline('未设截止时间'),
  ended('已结束');

  const UrgencyBucket(this.label);
  final String label;
}

class TaskItem {
  const TaskItem({
    required this.id,
    required this.title,
    required this.kind,
    required this.source,
    required this.status,
    this.courseId,
    this.courseName,
    this.deadline,
    this.deadlineLabel,
    this.location,
    this.seatNumber,
    this.note,
    this.externalUrl,
    this.rawAnswerId,
    this.attachmentPath,
    this.attachmentName,
    this.isPinned = false,
    this.isHidden = false,
    required this.updatedAt,
  });

  /// 稳定主键：平台条目使用 `chaoxing:work:<courseId>:<workId>`，手动条目使用 `local:<uuid>`
  final String id;
  final String title;
  final TaskKind kind;
  final TaskSource source;
  final TaskStatus status;
  final String? courseId;
  final String? courseName;
  final DateTime? deadline;
  final String? deadlineLabel;
  final String? location;
  final String? seatNumber;
  final String? note;
  final String? externalUrl;
  final String? rawAnswerId;
  final String? attachmentPath;
  final String? attachmentName;
  final bool isPinned;
  final bool isHidden;
  final DateTime updatedAt;

  bool get hasAttachment =>
      attachmentPath != null &&
      attachmentPath!.trim().isNotEmpty &&
      attachmentName != null &&
      attachmentName!.trim().isNotEmpty;

  UrgencyBucket urgencyAt(DateTime now) {
    final due = deadline;
    if (due == null) {
      if (status == TaskStatus.completed ||
          status == TaskStatus.expired ||
          status == TaskStatus.submitted ||
          (deadlineLabel != null &&
              (deadlineLabel!.contains('已结束') ||
                  deadlineLabel!.contains('已截止') ||
                  deadlineLabel!.contains('已过期')))) {
        return UrgencyBucket.ended;
      }
      return UrgencyBucket.noDeadline;
    }
    final diff = due.difference(now);
    if (diff.isNegative) {
      return status.isDone ? UrgencyBucket.ended : UrgencyBucket.overdue;
    }
    if (diff.inHours < 24) return UrgencyBucket.within24h;
    if (diff.inHours < 72) return UrgencyBucket.within72h;
    return UrgencyBucket.thisWeek;
  }

  String countdownText(DateTime now) {
    final due = deadline;
    if (due == null) {
      if (deadlineLabel != null && deadlineLabel!.isNotEmpty) {
        return deadlineLabel!;
      }
      if (status == TaskStatus.completed || status == TaskStatus.expired) {
        return '已结束';
      }
      if (status == TaskStatus.submitted) {
        return '已结束 · 待批阅';
      }
      return '未设截止时间';
    }
    final diff = due.difference(now);
    if (diff.isNegative) {
      if (status.isDone) return '已结束';
      final ago = diff.abs();
      if (ago.inDays >= 1) return '已逾期 ${ago.inDays} 天';
      if (ago.inHours >= 1) return '已逾期 ${ago.inHours} 小时';
      return '已逾期 ${ago.inMinutes} 分钟';
    }
    if (diff.inDays >= 1) {
      final remHours = diff.inHours % 24;
      return '剩 ${diff.inDays} 天 $remHours 小时';
    }
    if (diff.inHours >= 1) {
      final remMins = diff.inMinutes % 60;
      return '剩 ${diff.inHours} 小时 $remMins 分钟';
    }
    return '剩 ${diff.inMinutes.clamp(1, 59)} 分钟';
  }

  TaskItem copyWith({
    String? id,
    String? title,
    TaskKind? kind,
    TaskSource? source,
    TaskStatus? status,
    String? courseId,
    String? courseName,
    DateTime? deadline,
    bool clearDeadline = false,
    String? deadlineLabel,
    String? location,
    String? seatNumber,
    String? note,
    String? externalUrl,
    String? rawAnswerId,
    String? attachmentPath,
    String? attachmentName,
    bool clearAttachment = false,
    bool? isPinned,
    bool? isHidden,
    DateTime? updatedAt,
  }) {
    return TaskItem(
      id: id ?? this.id,
      title: title ?? this.title,
      kind: kind ?? this.kind,
      source: source ?? this.source,
      status: status ?? this.status,
      courseId: courseId ?? this.courseId,
      courseName: courseName ?? this.courseName,
      deadline: clearDeadline ? null : (deadline ?? this.deadline),
      deadlineLabel: deadlineLabel ?? this.deadlineLabel,
      location: location ?? this.location,
      seatNumber: seatNumber ?? this.seatNumber,
      note: note ?? this.note,
      externalUrl: externalUrl ?? this.externalUrl,
      rawAnswerId: rawAnswerId ?? this.rawAnswerId,
      attachmentPath:
          clearAttachment ? null : (attachmentPath ?? this.attachmentPath),
      attachmentName:
          clearAttachment ? null : (attachmentName ?? this.attachmentName),
      isPinned: isPinned ?? this.isPinned,
      isHidden: isHidden ?? this.isHidden,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'kind': kind.code,
        'source': source.code,
        'status': status.code,
        'course_id': courseId,
        'course_name': courseName,
        'deadline_ms': deadline?.millisecondsSinceEpoch,
        'deadline_label': deadlineLabel,
        'location': location,
        'seat_number': seatNumber,
        'note': note,
        'external_url': externalUrl,
        'raw_answer_id': rawAnswerId,
        'attachment_path': attachmentPath,
        'attachment_name': attachmentName,
        'is_pinned': isPinned ? 1 : 0,
        'is_hidden': isHidden ? 1 : 0,
        'updated_at_ms': updatedAt.millisecondsSinceEpoch,
      };

  static TaskItem fromMap(Map<String, Object?> map) {
    final dueMs = map['deadline_ms'] as int?;
    final updMs = map['updated_at_ms'] as int?;
    return TaskItem(
      id: map['id'] as String,
      title: map['title'] as String,
      kind: TaskKind.fromCode(map['kind'] as String?),
      source: TaskSource.fromCode(map['source'] as String?),
      status: TaskStatus.fromCode(map['status'] as String?),
      courseId: map['course_id'] as String?,
      courseName: map['course_name'] as String?,
      deadline: dueMs != null ? DateTime.fromMillisecondsSinceEpoch(dueMs) : null,
      deadlineLabel: map['deadline_label'] as String?,
      location: map['location'] as String?,
      seatNumber: map['seat_number'] as String?,
      note: map['note'] as String?,
      externalUrl: map['external_url'] as String?,
      rawAnswerId: map['raw_answer_id'] as String?,
      attachmentPath: map['attachment_path'] as String?,
      attachmentName: map['attachment_name'] as String?,
      isPinned: (map['is_pinned'] as int? ?? 0) == 1,
      isHidden: (map['is_hidden'] as int? ?? 0) == 1,
      updatedAt: updMs != null
          ? DateTime.fromMillisecondsSinceEpoch(updMs)
          : DateTime.now(),
    );
  }
}
