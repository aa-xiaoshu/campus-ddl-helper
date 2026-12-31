import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/task_item.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../../services/exam_week_helper.dart';
import '../../services/local_attachment_service.dart';
import '../widgets/add_task_sheet.dart';
import '../widgets/app_toast.dart';
import '../widgets/hidden_items_sheet.dart';
import 'calendar_view_page.dart';

class _ExamUndoAction {
  const _ExamUndoAction({
    required this.label,
    required this.undo,
  });

  final String label;
  final Future<void> Function() undo;
}

/// 考试周专属视图：
/// - 汇总全部考试（支持手动、识图导入及平台同步），按开考日期时间轴排布；
/// - 自动检测考试时间冲突（< 2 小时重叠即高亮告警）；
/// - 展示考场、座位号、精准倒计时、每科复习进度（0~100%）与复习资料附件一键打开；
/// - 内置页面级撤销栈（最多保留 20 步），支持一键撤销标记已考完、进度修改、隐藏、删除、编辑与移除资料。
class ExamWeekPage extends StatefulWidget {
  const ExamWeekPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<ExamWeekPage> createState() => _ExamWeekPageState();
}

class _ExamWeekPageState extends State<ExamWeekPage> {
  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  static const int _maxUndoStack = 20;

  final List<_ExamUndoAction> _undoStack = [];
  bool _isUndoing = false;

  AppController get controller => widget.controller;

  void _pushUndo(_ExamUndoAction action) {
    if (!mounted) return;
    setState(() {
      _undoStack.add(action);
      if (_undoStack.length > _maxUndoStack) {
        _undoStack.removeAt(0);
      }
    });
  }

  Future<void> _performUndo() async {
    if (_isUndoing || _undoStack.isEmpty) return;
    HapticFeedback.lightImpact();
    final action = _undoStack.removeLast();
    _isUndoing = true;
    if (mounted) setState(() {});
    try {
      await action.undo();
      if (mounted) {
        showAppToast(context, '已撤销：${action.label}');
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, '撤销失败：$e');
      }
    } finally {
      _isUndoing = false;
      if (mounted) setState(() {});
    }
  }

  TaskItem? _findExamById(String id) {
    for (final t in controller.visibleExamTasks) {
      if (t.id == id) return t;
    }
    for (final t in controller.hiddenTasks) {
      if (t.id == id) return t;
    }
    return null;
  }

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

  void _openHiddenSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => HiddenItemsSheet(controller: controller),
    );
  }

  Future<void> _handleToggleDone(TaskItem exam) async {
    HapticFeedback.lightImpact();
    final wasDone = exam.status.isDone;
    await controller.toggleTaskDone(exam);
    final label = wasDone ? '恢复待考「${exam.title}」' : '标记「${exam.title}」已考完';
    _pushUndo(
      _ExamUndoAction(
        label: label,
        undo: () async {
          final current = _findExamById(exam.id) ??
              exam.copyWith(
                status: wasDone ? TaskStatus.pending : TaskStatus.completed,
              );
          if (current.status.isDone != wasDone) {
            await controller.toggleTaskDone(current);
          }
        },
      ),
    );
    if (mounted) {
      showAppToast(
        context,
        wasDone ? '已恢复待考「${exam.title}」' : '已标记「${exam.title}」已考完',
        actionLabel: '撤销',
        onAction: _performUndo,
      );
    }
  }

  Future<void> _handleSetProgress(TaskItem exam, int nextProgress) async {
    final prevProgress = controller.examReviewProgressFor(exam.id);
    if (prevProgress == nextProgress) return;
    HapticFeedback.selectionClick();
    await controller.setExamReviewProgress(exam.id, nextProgress);
    final label = '「${exam.title}」进度设为 $nextProgress%';
    _pushUndo(
      _ExamUndoAction(
        label: label,
        undo: () => controller.setExamReviewProgress(exam.id, prevProgress),
      ),
    );
    if (mounted) {
      showAppToast(
        context,
        '「${exam.title}」复习进度已设为 $nextProgress%',
        actionLabel: '撤销',
        onAction: _performUndo,
      );
    }
  }

  Future<void> _handleHideExam(TaskItem exam) async {
    await controller.setTaskHidden(exam, true);
    final label = '隐藏「${exam.title}」';
    _pushUndo(
      _ExamUndoAction(
        label: label,
        undo: () async {
          final latest = _findExamById(exam.id) ?? exam;
          await controller.setTaskHidden(latest, false);
        },
      ),
    );
    if (mounted) {
      showAppToast(
        context,
        '已隐藏「${exam.title}」',
        actionLabel: '撤销',
        onAction: _performUndo,
      );
    }
  }

  Future<void> _handleDeleteLocalExam(TaskItem exam) async {
    if (!exam.id.startsWith('local:')) return;
    final prevExam = exam;
    final prevProgress = controller.examReviewProgressFor(exam.id);
    await controller.deleteLocalTask(exam);
    final label = '删除「${prevExam.title}」';
    _pushUndo(
      _ExamUndoAction(
        label: label,
        undo: () async {
          final hasValidAttachment = prevExam.hasAttachment &&
              File(prevExam.attachmentPath!).existsSync();
          final restored = hasValidAttachment
              ? prevExam
              : prevExam.copyWith(clearAttachment: true);
          await controller.updateLocalTask(restored);
          if (prevProgress > 0) {
            await controller.setExamReviewProgress(prevExam.id, prevProgress);
          }
        },
      ),
    );
    if (mounted) {
      showAppToast(
        context,
        '已删除「${prevExam.title}」',
        actionLabel: '撤销',
        onAction: _performUndo,
      );
    }
  }

  Future<void> _handleRemoveAttachment(TaskItem exam) async {
    if (!exam.hasAttachment) return;
    final prevPath = exam.attachmentPath!;
    final prevName = exam.attachmentName!;
    await controller.setTaskAttachment(exam);
    final label = '移除「${exam.title}」资料';
    _pushUndo(
      _ExamUndoAction(
        label: label,
        undo: () async {
          final current = _findExamById(exam.id) ?? exam;
          await controller.setTaskAttachment(
            current,
            attachmentPath: prevPath,
            attachmentName: prevName,
          );
        },
      ),
    );
    if (mounted) {
      showAppToast(
        context,
        '已移除复习资料「$prevName」',
        actionLabel: '撤销',
        onAction: _performUndo,
      );
    }
  }

  Future<void> _handleEditLocalExam(TaskItem exam) async {
    if (!exam.id.startsWith('local:')) return;
    final prevExam = exam;
    final updated = await showModalBottomSheet<TaskItem>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _EditLocalExamSheet(exam: exam),
    );
    if (updated == null) return;
    await controller.updateLocalTask(updated);
    final label = '编辑「${updated.title}」';
    _pushUndo(
      _ExamUndoAction(
        label: label,
        undo: () => controller.updateLocalTask(prevExam),
      ),
    );
    if (mounted) {
      showAppToast(
        context,
        '已更新「${updated.title}」',
        actionLabel: '撤销',
        onAction: _performUndo,
      );
    }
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

  String _formatHeroDateClock(DateTime dt) {
    final wd = '周${_weekdays[dt.weekday - 1]}';
    return '${dt.month}月${dt.day}日 $wd ${_formatClock(dt)}';
  }

  String _formatHeroCountdown(DateTime deadline, DateTime now) {
    final diff = deadline.difference(now);
    if (diff.isNegative) {
      final ago = diff.abs();
      if (ago.inDays >= 1) return '已过 ${ago.inDays} 天';
      if (ago.inHours >= 1) return '已过 ${ago.inHours} 小时';
      return '已过 ${ago.inMinutes.clamp(1, 59)} 分';
    }
    if (diff.inDays >= 1) {
      final h = diff.inHours % 24;
      return h > 0 ? '${diff.inDays} 天 $h 小时' : '${diff.inDays} 天';
    }
    if (diff.inHours >= 1) {
      final m = diff.inMinutes % 60;
      return m > 0 ? '${diff.inHours} 小时 $m 分' : '${diff.inHours} 小时';
    }
    return '${diff.inMinutes.clamp(1, 59)} 分钟';
  }

  TaskItem? _pickNextExam(List<TaskItem> pendingExams, DateTime now) {
    final timed = pendingExams.where((e) => e.deadline != null).toList()
      ..sort((a, b) => a.deadline!.compareTo(b.deadline!));
    if (timed.isEmpty) return null;
    for (final e in timed) {
      if (e.deadline!.isAfter(now)) return e;
    }
    return timed.last;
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
        final nextExam = _pickNextExam(pendingExams, now);
        final hiddenExamCount = controller.hiddenTasks
            .where((t) => t.kind == TaskKind.exam)
            .length;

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
        final heroSurfaceAlpha =
            hasExistingExamBg ? appearance.cardOpacity.clamp(0.88, 0.98) : 1.0;

        final scaffold = Scaffold(
          backgroundColor: useCustomExamBackdrop ? Colors.transparent : null,
          appBar: AppBar(
            titleSpacing: 12,
            title: const Text(
              '考试周',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (_undoStack.isNotEmpty)
                Tooltip(
                  message: '撤销上一步',
                  child: TextButton.icon(
                    key: const Key('exam_week_appbar_undo'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: const Size(0, 34),
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _isUndoing ? null : _performUndo,
                    icon: const Icon(Icons.undo_rounded, size: 16),
                    label: const Text('撤销', style: TextStyle(fontSize: 12)),
                  ),
                ),
              if (hiddenExamCount > 0)
                TextButton.icon(
                  key: const Key('exam_week_appbar_hidden'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(0, 34),
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => _openHiddenSheet(context),
                  icon: const Icon(Icons.visibility_off_outlined, size: 15),
                  label: Text(
                    '已隐藏($hiddenExamCount)',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
              IconButton(
                key: const Key('exam_week_appbar_calendar'),
                tooltip: '考试周表 / 月历',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 36),
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => CalendarViewPage(
                        controller: controller,
                        scope: CalendarViewScope.examsOnly,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.calendar_month_outlined, size: 20),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  minimumSize: const Size(0, 34),
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => _openAddExamSheet(context, tabIndex: 2),
                icon: const Icon(Icons.document_scanner_outlined, size: 16),
                label: const Text('识图导考表', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 2),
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
              // 顶部期末作战主视觉：有即将到来的定时待考时展示 Hero 倒计时卡；否则展示简洁三联指标卡
              if (nextExam != null)
                _NextExamHeroCard(
                  key: const Key('exam_week_next_hero'),
                  exam: nextExam,
                  dateClockLabel: _formatHeroDateClock(nextExam.deadline!),
                  countdownLabel: _formatHeroCountdown(nextExam.deadline!, now),
                  isOverdue: nextExam.deadline!.isBefore(now),
                  hasConflict: conflictIds.contains(nextExam.id),
                  pendingCount: pendingExams.length,
                  doneCount: doneExams.length,
                  reviewProgress: controller.examReviewProgressFor(nextExam.id),
                  surfaceAlpha: heroSurfaceAlpha,
                )
              else
                Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                  decoration: BoxDecoration(
                    color: effectiveSummaryCardColor,
                    borderRadius: BorderRadius.circular(16),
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
                    borderRadius: BorderRadius.circular(14),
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
                          Expanded(
                            child: Text(
                              '检测到考试时间冲突，请立即核对教务安排',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.urgencyRed,
                              ),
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
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: AppPalette.hairline),
                  ),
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
                  _TimelineDateHeader(
                    label: entry.key,
                    count: entry.value.length,
                    accent: entry.value.any((e) => conflictIds.contains(e.id))
                        ? AppPalette.urgencyRed
                        : AppPalette.examViolet,
                  ),
                  for (var i = 0; i < entry.value.length; i++)
                    _TimelineExamRow(
                      nodeState: conflictIds.contains(entry.value[i].id)
                          ? _TimelineNodeState.conflict
                          : _TimelineNodeState.upcoming,
                      isLastInGroup: i == entry.value.length - 1,
                      child: _buildExamCard(
                        context,
                        exam: entry.value[i],
                        now: now,
                        hasConflict: conflictIds.contains(entry.value[i].id),
                      ),
                    ),
                ],
                if (untimedPending.isNotEmpty) ...[
                  _TimelineDateHeader(
                    label: '待定时间',
                    count: untimedPending.length,
                    accent: AppPalette.inkSecondary,
                  ),
                  for (var i = 0; i < untimedPending.length; i++)
                    _TimelineExamRow(
                      nodeState: _TimelineNodeState.upcoming,
                      isLastInGroup: i == untimedPending.length - 1,
                      child: _buildExamCard(
                        context,
                        exam: untimedPending[i],
                        now: now,
                        hasConflict: false,
                      ),
                    ),
                ],
                if (doneExams.isNotEmpty) ...[
                  _TimelineDateHeader(
                    label: '已考完（${doneExams.length}）',
                    accent: AppPalette.calmTeal,
                    muted: true,
                  ),
                  for (var i = 0; i < doneExams.length; i++)
                    _TimelineExamRow(
                      nodeState: _TimelineNodeState.completed,
                      isLastInGroup: i == doneExams.length - 1,
                      child: _buildExamCard(
                        context,
                        exam: doneExams[i],
                        now: now,
                        hasConflict: false,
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

  Widget _buildExamCard(
    BuildContext context, {
    required TaskItem exam,
    required DateTime now,
    required bool hasConflict,
  }) {
    final isLocal = exam.id.startsWith('local:');
    return _ExamWeekCard(
      exam: exam,
      now: now,
      hasConflict: hasConflict,
      reviewProgress: controller.examReviewProgressFor(exam.id),
      onSetProgress: (p) => _handleSetProgress(exam, p),
      onToggleDone: () => _handleToggleDone(exam),
      onHide: () => _handleHideExam(exam),
      onEditLocal: isLocal ? () => _handleEditLocalExam(exam) : null,
      onDeleteLocal: isLocal ? () => _handleDeleteLocalExam(exam) : null,
      onAttachFile: () => _pickAndAttach(context, exam),
      onOpenFile: () => _openAttachment(context, exam),
      onRemoveFile: () => _handleRemoveAttachment(exam),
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
            fontFeatures: const [FontFeature.tabularFigures()],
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

/// 期末作战主视觉 Hero 倒计时卡：
/// 深靛墨学术质感表面 + 左侧紫罗兰/警戒细光轨 + 等宽大号倒计时 + 考场/座位速览 + 复习进度条。
class _NextExamHeroCard extends StatelessWidget {
  const _NextExamHeroCard({
    super.key,
    required this.exam,
    required this.dateClockLabel,
    required this.countdownLabel,
    required this.isOverdue,
    required this.hasConflict,
    required this.pendingCount,
    required this.doneCount,
    required this.reviewProgress,
    required this.surfaceAlpha,
  });

  final TaskItem exam;
  final String dateClockLabel;
  final String countdownLabel;
  final bool isOverdue;
  final bool hasConflict;
  final int pendingCount;
  final int doneCount;
  final int reviewProgress;
  final double surfaceAlpha;

  @override
  Widget build(BuildContext context) {
    final accentColor = (hasConflict || isOverdue)
        ? const Color(0xFFF87171)
        : const Color(0xFFA78BFA);
    final hasLocation =
        exam.location != null && exam.location!.trim().isNotEmpty;
    final hasSeat =
        exam.seatNumber != null && exam.seatNumber!.trim().isNotEmpty;
    final baseFont = DefaultTextStyle.of(context).style;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF191E34).withValues(alpha: surfaceAlpha),
            const Color(0xFF262348).withValues(alpha: surfaceAlpha),
          ],
        ),
        border: Border.all(
          color: (hasConflict || isOverdue)
              ? const Color(0xFFF87171).withValues(alpha: 0.42)
              : Colors.white.withValues(alpha: 0.10),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x22191E34),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Stack(
          children: [
            // 左侧 3.5px 细腻强调光轨
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 3.5,
              child: DecoratedBox(
                decoration: BoxDecoration(color: accentColor),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(17, 14, 15, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 顶部眉标：下一场考试 + 待考/已考摘要
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: accentColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '下一场考试',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                          color: accentColor,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '待考 $pendingCount 场 · 已考 $doneCount 场',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.86),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // 焦点考试标题（使用 RichText 保持字体缩放与无障碍一致，且不干扰单考试测试中的精确文本断言）
                  RichText(
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textScaler: MediaQuery.textScalerOf(context),
                    text: TextSpan(
                      text: exam.title,
                      style: baseFont.copyWith(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1.24,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  // 大号等宽倒计时 + 精准日期时刻
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        countdownLabel,
                        style: TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                          letterSpacing: -0.4,
                          color: (hasConflict || isOverdue)
                              ? const Color(0xFFFCA5A5)
                              : Colors.white,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          dateClockLabel,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.82),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (hasConflict)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF87171)
                                .withValues(alpha: 0.20),
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: const Color(0xFFF87171)
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                size: 12,
                                color: Color(0xFFFCA5A5),
                              ),
                              SizedBox(width: 3),
                              Text(
                                '时间冲突',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFFCA5A5),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  if (hasLocation || hasSeat) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 7,
                      runSpacing: 6,
                      children: [
                        if (hasLocation)
                          _HeroMetaPill(
                            icon: Icons.place_outlined,
                            label: exam.location!.trim(),
                            highlight: false,
                          ),
                        if (hasSeat)
                          _HeroMetaPill(
                            icon: Icons.event_seat_outlined,
                            label: '座位 ${exam.seatNumber!.trim()}',
                            highlight: true,
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 11),
                  // 复习进度条
                  Row(
                    children: [
                      Text(
                        '复习进度 $reviewProgress%',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.82),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: reviewProgress / 100.0,
                            minHeight: 5.5,
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.14),
                            color: reviewProgress >= 100
                                ? const Color(0xFF2DD4BF)
                                : const Color(0xFFA78BFA),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroMetaPill extends StatelessWidget {
  const _HeroMetaPill({
    required this.icon,
    required this.label,
    required this.highlight,
  });

  final IconData icon;
  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 4.5),
      decoration: BoxDecoration(
        color: highlight
            ? const Color(0xFFA78BFA).withValues(alpha: 0.22)
            : Colors.white.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: highlight
              ? const Color(0xFFC4B5FD).withValues(alpha: 0.35)
              : Colors.white.withValues(alpha: 0.14),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13.5,
            color: highlight
                ? const Color(0xFFDDD6FE)
                : Colors.white.withValues(alpha: 0.85),
          ),
          const SizedBox(width: 4.5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: highlight ? FontWeight.w700 : FontWeight.w600,
                color: highlight ? const Color(0xFFEDE9FE) : Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _TimelineNodeState { conflict, upcoming, completed }

class _TimelineDateHeader extends StatelessWidget {
  const _TimelineDateHeader({
    required this.label,
    required this.accent,
    this.count,
    this.muted = false,
  });

  final String label;
  final Color accent;
  final int? count;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Center(
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: muted ? 0.5 : 0.7),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: muted ? AppPalette.inkMuted : AppPalette.inkSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (count != null && count! > 1)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count 场',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 纵向时间轴行：左侧 22px 细轨 + 语义节点，右侧承载考试卡片；
/// 采用 Stack + Positioned 避免 IntrinsicHeight 在流式列表中的额外布局开销与溢出风险。
class _TimelineExamRow extends StatelessWidget {
  const _TimelineExamRow({
    required this.nodeState,
    required this.isLastInGroup,
    required this.child,
  });

  final _TimelineNodeState nodeState;
  final bool isLastInGroup;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final railColor = switch (nodeState) {
      _TimelineNodeState.conflict =>
        AppPalette.urgencyRed.withValues(alpha: 0.28),
      _TimelineNodeState.upcoming =>
        AppPalette.examViolet.withValues(alpha: 0.20),
      _TimelineNodeState.completed =>
        AppPalette.calmTeal.withValues(alpha: 0.22),
    };

    return Stack(
      children: [
        // 上段连接轨：从日期头 / 上一张卡片底部衔接至本节点中心
        Positioned(
          left: 10.25,
          top: 0,
          height: 22,
          width: 1.5,
          child: DecoratedBox(
            decoration: BoxDecoration(color: railColor),
          ),
        ),
        // 下段连接轨：同组还有后续考试时向下延续至行底
        if (!isLastInGroup)
          Positioned(
            left: 10.25,
            top: 22,
            bottom: 0,
            width: 1.5,
            child: DecoratedBox(
              decoration: BoxDecoration(color: railColor),
            ),
          ),
        // 右侧考试卡片主体
        Padding(
          padding: const EdgeInsets.only(left: 26, bottom: 10),
          child: child,
        ),
        // 左侧语义圆点节点（与卡片顶部时间徽章齐平）
        Positioned(
          left: 0,
          top: 11,
          width: 22,
          height: 22,
          child: Center(child: _TimelineNode(state: nodeState)),
        ),
      ],
    );
  }
}

class _TimelineNode extends StatelessWidget {
  const _TimelineNode({required this.state});

  final _TimelineNodeState state;

  @override
  Widget build(BuildContext context) {
    switch (state) {
      case _TimelineNodeState.conflict:
        return Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: AppPalette.urgencyRed.withValues(alpha: 0.16),
            shape: BoxShape.circle,
            border: Border.all(
              color: AppPalette.urgencyRed.withValues(alpha: 0.50),
              width: 1.5,
            ),
          ),
          child: Center(
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: AppPalette.urgencyRed,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.2),
              ),
            ),
          ),
        );
      case _TimelineNodeState.upcoming:
        return Container(
          width: 15,
          height: 15,
          decoration: BoxDecoration(
            color: AppPalette.examVioletSoft,
            shape: BoxShape.circle,
            border: Border.all(color: AppPalette.examViolet, width: 2),
          ),
          child: Center(
            child: Container(
              width: 5,
              height: 5,
              decoration: const BoxDecoration(
                color: AppPalette.examViolet,
                shape: BoxShape.circle,
              ),
            ),
          ),
        );
      case _TimelineNodeState.completed:
        return Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: AppPalette.calmTealSoft,
            shape: BoxShape.circle,
            border: Border.all(
              color: AppPalette.calmTeal.withValues(alpha: 0.65),
              width: 1.5,
            ),
          ),
          child: const Icon(
            Icons.check_rounded,
            size: 11.5,
            color: AppPalette.calmTeal,
          ),
        );
    }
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
    required this.onHide,
    required this.onAttachFile,
    required this.onOpenFile,
    required this.onRemoveFile,
    this.onEditLocal,
    this.onDeleteLocal,
  });

  final TaskItem exam;
  final DateTime now;
  final bool hasConflict;
  final int reviewProgress;
  final ValueChanged<int> onSetProgress;
  final VoidCallback onToggleDone;
  final VoidCallback onHide;
  final VoidCallback? onEditLocal;
  final VoidCallback? onDeleteLocal;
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
      elevation: hasConflict ? 0 : 0.6,
      shadowColor: AppPalette.inkPrimary.withValues(alpha: 0.08),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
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
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      _formatClock(exam.deadline!),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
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
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (hasConflict)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: AppPalette.urgencyRedSoft,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: AppPalette.urgencyRed
                                      .withValues(alpha: 0.32),
                                ),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    size: 12,
                                    color: AppPalette.urgencyRed,
                                  ),
                                  SizedBox(width: 2.5),
                                  Text(
                                    '时间冲突',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: AppPalette.urgencyRed,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          Text(
                            isDone ? '已考完' : exam.countdownText(now),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              color: hasConflict
                                  ? AppPalette.urgencyRed
                                  : (isDone
                                      ? AppPalette.calmTeal
                                      : AppPalette.examViolet),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  key: Key('exam_card_more_${exam.id}'),
                  tooltip: '更多操作',
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    size: 20,
                    color: AppPalette.inkSecondary,
                  ),
                  onSelected: (value) {
                    switch (value) {
                      case 'toggle_done':
                        onToggleDone();
                        break;
                      case 'edit':
                        onEditLocal?.call();
                        break;
                      case 'hide':
                        onHide();
                        break;
                      case 'delete':
                        onDeleteLocal?.call();
                        break;
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem<String>(
                      value: 'toggle_done',
                      child: Row(
                        children: [
                          Icon(
                            isDone
                                ? Icons.replay_rounded
                                : Icons.check_circle_outline,
                            size: 17,
                            color: isDone
                                ? AppPalette.examViolet
                                : AppPalette.calmTeal,
                          ),
                          const SizedBox(width: 8),
                          Text(isDone ? '恢复待考' : '标记已考完'),
                        ],
                      ),
                    ),
                    if (onEditLocal != null)
                      const PopupMenuItem<String>(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(Icons.edit_outlined, size: 17),
                            SizedBox(width: 8),
                            Text('编辑考试'),
                          ],
                        ),
                      ),
                    const PopupMenuItem<String>(
                      value: 'hide',
                      child: Row(
                        children: [
                          Icon(Icons.visibility_off_outlined, size: 17),
                          SizedBox(width: 8),
                          Text('隐藏此考试'),
                        ],
                      ),
                    ),
                    if (onDeleteLocal != null)
                      const PopupMenuItem<String>(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 17,
                              color: AppPalette.urgencyRed,
                            ),
                            SizedBox(width: 8),
                            Text(
                              '删除此考试',
                              style: TextStyle(color: AppPalette.urgencyRed),
                            ),
                          ],
                        ),
                      ),
                  ],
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
                      fontFeatures: [FontFeature.tabularFigures()],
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

class _EditLocalExamSheet extends StatefulWidget {
  const _EditLocalExamSheet({required this.exam});

  final TaskItem exam;

  @override
  State<_EditLocalExamSheet> createState() => _EditLocalExamSheetState();
}

class _EditLocalExamSheetState extends State<_EditLocalExamSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _courseCtrl;
  late final TextEditingController _locationCtrl;
  late final TextEditingController _seatCtrl;
  late final TextEditingController _noteCtrl;
  DateTime? _deadline;

  @override
  void initState() {
    super.initState();
    final e = widget.exam;
    _titleCtrl = TextEditingController(text: e.title);
    _courseCtrl = TextEditingController(text: e.courseName ?? '');
    _locationCtrl = TextEditingController(text: e.location ?? '');
    _seatCtrl = TextEditingController(text: e.seatNumber ?? '');
    _noteCtrl = TextEditingController(text: e.note ?? '');
    _deadline = e.deadline;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _courseCtrl.dispose();
    _locationCtrl.dispose();
    _seatCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  String _formatDateTime(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _deadline ?? now,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 365 * 2)),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: _deadline != null
          ? TimeOfDay.fromDateTime(_deadline!)
          : const TimeOfDay(hour: 9, minute: 0),
    );
    if (pickedTime == null || !mounted) return;
    setState(() {
      _deadline = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime.hour,
        pickedTime.minute,
      );
    });
  }

  void _save() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      showAppToast(context, '考试名称不能为空');
      return;
    }
    final e = widget.exam;
    final courseTrim = _courseCtrl.text.trim();
    final locationTrim = _locationCtrl.text.trim();
    final seatTrim = _seatCtrl.text.trim();
    final noteTrim = _noteCtrl.text.trim();

    final updated = TaskItem(
      id: e.id,
      title: title,
      kind: e.kind,
      source: e.source,
      status: e.status,
      courseId: e.courseId,
      courseName: courseTrim.isEmpty ? null : courseTrim,
      deadline: _deadline,
      deadlineLabel: e.deadlineLabel,
      location: locationTrim.isEmpty ? null : locationTrim,
      seatNumber: seatTrim.isEmpty ? null : seatTrim,
      note: noteTrim.isEmpty ? null : noteTrim,
      externalUrl: e.externalUrl,
      rawAnswerId: e.rawAnswerId,
      attachmentPath: e.attachmentPath,
      attachmentName: e.attachmentName,
      isPinned: e.isPinned,
      isHidden: e.isHidden,
      updatedAt: DateTime.now(),
    );
    Navigator.pop(context, updated);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: AppPalette.hairline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '编辑考试',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.inkPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(
                  labelText: '考试名称',
                  hintText: '例如：高等代数期末考试',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _courseCtrl,
                decoration: const InputDecoration(
                  labelText: '课程名称（选填）',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDateTime,
                      icon: const Icon(Icons.schedule_outlined, size: 17),
                      label: Text(
                        _deadline == null
                            ? '设置开考时间'
                            : '开考：${_formatDateTime(_deadline!)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  if (_deadline != null) ...[
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: '清除开考时间',
                      onPressed: () => setState(() => _deadline = null),
                      icon: const Icon(Icons.close, size: 18),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _locationCtrl,
                      decoration: const InputDecoration(
                        labelText: '考场地点（选填）',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _seatCtrl,
                      decoration: const InputDecoration(
                        labelText: '座位号（选填）',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _noteCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '备注（选填）',
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: _save,
                style: FilledButton.styleFrom(
                  backgroundColor: AppPalette.examViolet,
                ),
                child: const Text('保存修改'),
              ),
            ],
          ),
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
