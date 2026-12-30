import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/models/task_item.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../../services/exam_week_helper.dart';
import '../../services/local_attachment_service.dart';
import '../widgets/add_task_sheet.dart';
import '../widgets/app_toast.dart';

/// 考试周专属视图：
/// - 汇总全部考试（支持手动、识图导入及平台同步），按开考日期时间轴排布；
/// - 自动检测考试时间冲突（< 2 小时重叠即高亮告警）；
/// - 展示考场、座位号、精准倒计时、每科复习进度（0~100%）与复习资料附件一键打开。
class ExamWeekPage extends StatelessWidget {
  const ExamWeekPage({super.key, required this.controller});

  final AppController controller;

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  void _openAddExamSheet(BuildContext context, {int tabIndex = 0}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => AddTaskSheet(
        controller: controller,
        initialTabIndex: tabIndex,
        initialKind: TaskKind.exam,
      ),
    );
  }

  String _formatDateHeader(DateTime dt, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(dt.year, dt.month, dt.day);
    final diffDays = day.difference(today).inDays;
    final wd = '周${_weekdays[dt.weekday - 1]}';
    final rel = switch (diffDays) {
      0 => '今天',
      1 => '明天',
      2 => '后天',
      < 0 => '已过 ${diffDays.abs()} 天',
      _ => '还有 $diffDays 天',
    };
    return '${dt.month}月${dt.day}日 · $wd · $rel';
  }

  String _formatClock(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final now = DateTime.now();
        final exams = controller.visibleExamTasks;
        final pendingExams = exams.where((e) => !e.status.isDone).toList();
        final doneExams = exams.where((e) => e.status.isDone).toList();
        final conflicts = ExamWeekHelper.detectConflicts(pendingExams);
        final conflictIds = <String>{
          for (final c in conflicts) ...[c.first.id, c.second.id],
        };
        final nextCountdown = ExamWeekHelper.nextExamCountdown(pendingExams, now);

        // 按日期分组待考科目
        final groupedPending = <String, List<TaskItem>>{};
        final untimedPending = <TaskItem>[];
        for (final e in pendingExams) {
          final d = e.deadline;
          if (d == null) {
            untimedPending.add(e);
          } else {
            final key = _formatDateHeader(d, now);
            groupedPending.putIfAbsent(key, () => []).add(e);
          }
        }

        final appearance = controller.appearanceConfig;
        final examBgPath = appearance.examBackgroundImagePath;
        final examBgFile = (examBgPath != null && examBgPath.isNotEmpty)
            ? File(examBgPath)
            : null;
        final hasExistingExamBg = examBgFile != null && examBgFile.existsSync();
        final hasExamPreset = appearance.examPresetId != null &&
            appearance.examPresetId!.trim().isNotEmpty;
        final useCustomExamBackdrop = hasExistingExamBg || hasExamPreset;

        final baseTheme = Theme.of(context);
        final examCardAlpha = hasExistingExamBg ? appearance.cardOpacity : 1.0;
        final examBarAlpha =
            hasExistingExamBg ? appearance.cardOpacity.clamp(0.75, 0.96) : 1.0;
        final examCardColor =
            AppPalette.surfaceCard.withValues(alpha: examCardAlpha);
        final examBarColor = hasExistingExamBg
            ? AppPalette.surfaceCard.withValues(alpha: examBarAlpha)
            : appearance.effectiveExamPreset.color;
        final effectiveSummaryCardColor = useCustomExamBackdrop
            ? examCardColor
            : (baseTheme.cardTheme.color ?? AppPalette.surfaceCard);

        final scaffold = Scaffold(
          backgroundColor: useCustomExamBackdrop ? Colors.transparent : null,
          appBar: AppBar(
            title: const Text('考试周'),
            actions: [
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => _openAddExamSheet(context, tabIndex: 2),
                icon: const Icon(Icons.document_scanner_outlined, size: 17),
                label: const Text('识图导考表', style: TextStyle(fontSize: 12.5)),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'exam_week_add_fab',
            onPressed: () => _openAddExamSheet(context, tabIndex: 0),
            backgroundColor: AppPalette.examViolet,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.add),
            label: const Text('记一场考试'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
            children: [
              // 顶部考试周总览指标卡
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                decoration: BoxDecoration(
                  color: effectiveSummaryCardColor,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppPalette.hairline),
                ),
                child: IntrinsicHeight(
                  child: Row(
                    children: [
                      Expanded(
                        child: _ExamMetric(
                          label: '待考场次',
                          value: '${pendingExams.length}',
                          accent: pendingExams.isNotEmpty
                              ? AppPalette.examViolet
                              : AppPalette.inkPrimary,
                        ),
                      ),
                      const VerticalDivider(width: 1, thickness: 1),
                      Expanded(
                        child: _ExamMetric(
                          label: '距下一场',
                          value: nextCountdown ?? '--',
                          accent: nextCountdown != null
                              ? AppPalette.cobaltBrand
                              : AppPalette.inkMuted,
                        ),
                      ),
                      const VerticalDivider(width: 1, thickness: 1),
                      Expanded(
                        child: _ExamMetric(
                          label: '时间冲突',
                          value: '${conflicts.length}',
                          accent: conflicts.isNotEmpty
                              ? AppPalette.urgencyRed
                              : AppPalette.calmTeal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 冲突检测告警卡片
              if (conflicts.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppPalette.urgencyRedSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppPalette.urgencyRed.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: AppPalette.urgencyRed,
                          ),
                          SizedBox(width: 6),
                          Text(
                            '检测到考试时间冲突，请立即核对教务安排',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppPalette.urgencyRed,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ...conflicts.map((c) {
                        final t1 = c.first.deadline != null
                            ? '${c.first.deadline!.month}月${c.first.deadline!.day}日 ${_formatClock(c.first.deadline!)}'
                            : '';
                        final t2 = c.second.deadline != null
                            ? _formatClock(c.second.deadline!)
                            : '';
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Text(
                            '• 「${c.first.title}」($t1) 与「${c.second.title}」($t2) 间隔仅 ${c.gapMinutes} 分钟',
                            style: const TextStyle(
                              fontSize: 12.3,
                              color: AppPalette.inkPrimary,
                              height: 1.35,
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 14),
              if (exams.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 34,
                    ),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.event_note_outlined,
                          size: 38,
                          color: AppPalette.examViolet,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          '还没有考试安排',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          '点右上角「识图导考表」可直接拍/选教务处考试安排截图，或点右下角手动录入考场和座位号。',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppPalette.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.tonalIcon(
                          onPressed: () =>
                              _openAddExamSheet(context, tabIndex: 2),
                          icon: const Icon(Icons.photo_library_outlined,
                              size: 18),
                          label: const Text('一键识图导入考试表'),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                for (final entry in groupedPending.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
                    child: Text(
                      entry.key,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.inkSecondary,
                      ),
                    ),
                  ),
                  for (final exam in entry.value)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ExamWeekCard(
                        exam: exam,
                        now: now,
                        hasConflict: conflictIds.contains(exam.id),
                        reviewProgress:
                            controller.examReviewProgressFor(exam.id),
                        onSetProgress: (p) =>
                            controller.setExamReviewProgress(exam.id, p),
                        onToggleDone: () => controller.toggleTaskDone(exam),
                        onAttachFile: () => _pickAndAttach(context, exam),
                        onOpenFile: () => _openAttachment(context, exam),
                        onRemoveFile: () =>
                            controller.setTaskAttachment(exam),
                      ),
                    ),
                ],
                if (untimedPending.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(2, 6, 2, 8),
                    child: Text(
                      '待定时间',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.inkSecondary,
                      ),
                    ),
                  ),
                  for (final exam in untimedPending)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ExamWeekCard(
                        exam: exam,
                        now: now,
                        hasConflict: false,
                        reviewProgress:
                            controller.examReviewProgressFor(exam.id),
                        onSetProgress: (p) =>
                            controller.setExamReviewProgress(exam.id, p),
                        onToggleDone: () => controller.toggleTaskDone(exam),
                        onAttachFile: () => _pickAndAttach(context, exam),
                        onOpenFile: () => _openAttachment(context, exam),
                        onRemoveFile: () =>
                            controller.setTaskAttachment(exam),
                      ),
                    ),
                ],
                if (doneExams.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 10, 2, 8),
                    child: Text(
                      '已考完（${doneExams.length}）',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.inkMuted,
                      ),
                    ),
                  ),
                  for (final exam in doneExams)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ExamWeekCard(
                        exam: exam,
                        now: now,
                        hasConflict: false,
                        reviewProgress:
                            controller.examReviewProgressFor(exam.id),
                        onSetProgress: (p) =>
                            controller.setExamReviewProgress(exam.id, p),
                        onToggleDone: () => controller.toggleTaskDone(exam),
                        onAttachFile: () => _pickAndAttach(context, exam),
                        onOpenFile: () => _openAttachment(context, exam),
                        onRemoveFile: () =>
                            controller.setTaskAttachment(exam),
                      ),
                    ),
                ],
              ],
            ],
          ),
        );

        if (!useCustomExamBackdrop) {
          return scaffold;
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: ColoredBox(color: appearance.effectiveExamPreset.color),
            ),
            if (hasExistingExamBg) ...[
              Positioned.fill(
                child: Image.file(
                  examBgFile,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) =>
                      ColoredBox(color: appearance.effectiveExamPreset.color),
                ),
              ),
              Positioned.fill(
                child: ColoredBox(
                  color: Colors.white.withValues(
                    alpha: appearance.effectiveExamOverlayOpacity,
                  ),
                ),
              ),
            ],
            Theme(
              data: baseTheme.copyWith(
                appBarTheme: baseTheme.appBarTheme.copyWith(
                  backgroundColor: examBarColor,
                ),
                cardTheme: baseTheme.cardTheme.copyWith(
                  color: examCardColor,
                ),
                chipTheme: baseTheme.chipTheme.copyWith(
                  backgroundColor: examCardColor,
                ),
              ),
              child: scaffold,
            ),
          ],
        );
      },
    );
  }

  Future<void> _pickAndAttach(BuildContext context, TaskItem exam) async {
    try {
      final picked = await LocalAttachmentService.pickAttachment();
      if (picked == null) return;
      await controller.setTaskAttachment(
        exam,
        attachmentPath: picked.path,
        attachmentName: picked.name,
      );
      if (context.mounted) {
        showAppToast(context, '已绑定复习资料：${picked.name}');
      }
    } catch (e) {
      if (context.mounted) {
        showAppToast(context, '导入资料失败：$e');
      }
    }
  }

  Future<void> _openAttachment(BuildContext context, TaskItem exam) async {
    if (!exam.hasAttachment) return;
    try {
      await LocalAttachmentService.openAttachment(exam.attachmentPath!);
    } catch (e) {
      if (context.mounted) {
        showAppToast(context, '无法打开资料：$e');
      }
    }
  }
}

class _ExamMetric extends StatelessWidget {
  const _ExamMetric({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w700,
            color: accent,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          style: const TextStyle(
            fontSize: 11.5,
            color: AppPalette.inkSecondary,
          ),
        ),
      ],
    );
  }
}

class _ExamWeekCard extends StatelessWidget {
  const _ExamWeekCard({
    required this.exam,
    required this.now,
    required this.hasConflict,
    required this.reviewProgress,
    required this.onSetProgress,
    required this.onToggleDone,
    required this.onAttachFile,
    required this.onOpenFile,
    required this.onRemoveFile,
  });

  final TaskItem exam;
  final DateTime now;
  final bool hasConflict;
  final int reviewProgress;
  final ValueChanged<int> onSetProgress;
  final VoidCallback onToggleDone;
  final VoidCallback onAttachFile;
  final VoidCallback onOpenFile;
  final VoidCallback onRemoveFile;

  String _formatClock(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final isDone = exam.status.isDone;
    final borderColor = hasConflict
        ? AppPalette.urgencyRed.withValues(alpha: 0.55)
        : AppPalette.hairline;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (exam.deadline != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: hasConflict
                          ? AppPalette.urgencyRedSoft
                          : (isDone
                              ? AppPalette.calmTealSoft
                              : AppPalette.examVioletSoft),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _formatClock(exam.deadline!),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: hasConflict
                            ? AppPalette.urgencyRed
                            : (isDone
                                ? AppPalette.calmTeal
                                : AppPalette.examViolet),
                      ),
                    ),
                  ),
                if (exam.deadline != null) const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        exam.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: isDone
                              ? AppPalette.inkMuted
                              : AppPalette.inkPrimary,
                          decoration:
                              isDone ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        isDone ? '已考完' : exam.countdownText(now),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: hasConflict
                              ? AppPalette.urgencyRed
                              : (isDone
                                  ? AppPalette.calmTeal
                                  : AppPalette.examViolet),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onToggleDone,
                  child: Text(isDone ? '恢复待考' : '已考完'),
                ),
              ],
            ),
            if ((exam.location != null && exam.location!.isNotEmpty) ||
                (exam.seatNumber != null && exam.seatNumber!.isNotEmpty)) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (exam.location != null && exam.location!.isNotEmpty)
                    _InfoBadge(
                      icon: Icons.place_outlined,
                      label: exam.location!,
                    ),
                  if (exam.seatNumber != null && exam.seatNumber!.isNotEmpty)
                    _InfoBadge(
                      icon: Icons.event_seat_outlined,
                      label: '座位 ${exam.seatNumber!}',
                    ),
                ],
              ),
            ],
            if (exam.note != null && exam.note!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                exam.note!,
                style: const TextStyle(
                  fontSize: 12.2,
                  color: AppPalette.inkSecondary,
                  height: 1.35,
                ),
              ),
            ],
            if (!isDone) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text(
                    '复习进度',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppPalette.inkSecondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: reviewProgress / 100.0,
                        minHeight: 6,
                        backgroundColor: AppPalette.paperCanvas,
                        color: reviewProgress >= 100
                            ? AppPalette.calmTeal
                            : AppPalette.examViolet,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$reviewProgress%',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.inkPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [0, 25, 50, 75, 100].map((step) {
                  final selected = reviewProgress == step;
                  return ChoiceChip(
                    label: Text('$step%'),
                    selected: selected,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    labelStyle: TextStyle(
                      fontSize: 11.5,
                      color: selected
                          ? AppPalette.examViolet
                          : AppPalette.inkSecondary,
                      fontWeight:
                          selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                    onSelected: (_) => onSetProgress(step),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 8),
            if (exam.hasAttachment)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppPalette.cobaltSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.attach_file_rounded,
                      size: 15,
                      color: AppPalette.cobaltBrand,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: GestureDetector(
                        onTap: onOpenFile,
                        child: Text(
                          exam.attachmentName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppPalette.cobaltBrand,
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: onOpenFile,
                      child: const Text('打开'),
                    ),
                    IconButton(
                      tooltip: '移除资料',
                      onPressed: onRemoveFile,
                      icon: const Icon(Icons.close, size: 16),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 26, minHeight: 26),
                    ),
                  ],
                ),
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onAttachFile,
                  icon: const Icon(Icons.attach_file_rounded, size: 15),
                  label: const Text(
                    '添加复习资料 / 复习提纲附件',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _InfoBadge extends StatelessWidget {
  const _InfoBadge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppPalette.paperCanvas,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppPalette.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: AppPalette.inkSecondary),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppPalette.inkPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
