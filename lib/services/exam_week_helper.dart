import '../core/models/task_item.dart';

class ExamConflict {
  const ExamConflict({
    required this.first,
    required this.second,
    required this.gapMinutes,
  });

  final TaskItem first;
  final TaskItem second;
  final int gapMinutes;
}

/// 考试周纯逻辑助手：时间冲突检测与倒计时/日期分组。
class ExamWeekHelper {
  ExamWeekHelper._();

  /// 检测两场未结束考试是否存在时间冲突（默认每场考试按 2 小时占档，间隔 < 120 分钟即告警）
  static List<ExamConflict> detectConflicts(
    List<TaskItem> exams, {
    Duration examDuration = const Duration(hours: 2),
  }) {
    final timed = exams
        .where((e) => !e.isHidden && !e.status.isDone && e.deadline != null)
        .toList()
      ..sort((a, b) => a.deadline!.compareTo(b.deadline!));

    final conflicts = <ExamConflict>[];
    for (var i = 0; i < timed.length; i++) {
      for (var j = i + 1; j < timed.length; j++) {
        final a = timed[i];
        final b = timed[j];
        final gap = b.deadline!.difference(a.deadline!);
        if (gap < examDuration) {
          conflicts.add(
            ExamConflict(
              first: a,
              second: b,
              gapMinutes: gap.inMinutes,
            ),
          );
        } else {
          // 列表已按开考时间升序，后续不可能再与 a 冲突
          break;
        }
      }
    }
    return conflicts;
  }

  /// 距离下一场未考考试的剩余时间文案
  static String? nextExamCountdown(List<TaskItem> exams, DateTime now) {
    final upcoming = exams
        .where((e) =>
            !e.isHidden &&
            !e.status.isDone &&
            e.deadline != null &&
            e.deadline!.isAfter(now))
        .toList()
      ..sort((a, b) => a.deadline!.compareTo(b.deadline!));
    if (upcoming.isEmpty) return null;
    final diff = upcoming.first.deadline!.difference(now);
    if (diff.inDays >= 1) {
      final h = diff.inHours % 24;
      return h > 0 ? '${diff.inDays}天$h小时' : '${diff.inDays}天';
    }
    if (diff.inHours >= 1) {
      final m = diff.inMinutes % 60;
      return m > 0 ? '${diff.inHours}小时$m分' : '${diff.inHours}小时';
    }
    return '${diff.inMinutes.clamp(1, 59)}分钟';
  }
}
