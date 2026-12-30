import 'package:flutter/material.dart';

import '../../core/models/task_item.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../../services/local_attachment_service.dart';
import '../widgets/app_toast.dart';
import '../widgets/task_card.dart';
import 'webview_launcher_page.dart';

enum _CalendarKindFilter {
  all('全部'),
  assignments('仅作业'),
  exams('仅考试');

  const _CalendarKindFilter(this.label);
  final String label;
}

/// 日历视图：按月网格直观展示作业、考试与待办分布，点击日期即看当日日程。
class CalendarViewPage extends StatefulWidget {
  const CalendarViewPage({
    super.key,
    required this.controller,
    this.initialDate,
  });

  final AppController controller;
  final DateTime? initialDate;

  @override
  State<CalendarViewPage> createState() => _CalendarViewPageState();
}

class _CalendarViewPageState extends State<CalendarViewPage> {
  static const List<String> _weekdayLabels = [
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  late DateTime _displayedMonth;
  late DateTime _selectedDay;
  _CalendarKindFilter _kindFilter = _CalendarKindFilter.all;

  @override
  void initState() {
    super.initState();
    final seed = _normalizeDay(widget.initialDate ?? DateTime.now());
    _selectedDay = seed;
    _displayedMonth = DateTime(seed.year, seed.month, 1);
  }

  static DateTime _normalizeDay(DateTime dt) =>
      DateTime(dt.year, dt.month, dt.day);

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static int _dayKey(DateTime dt) => dt.year * 10000 + dt.month * 100 + dt.day;

  void _jumpToToday() {
    final today = _normalizeDay(DateTime.now());
    setState(() {
      _displayedMonth = DateTime(today.year, today.month, 1);
      _selectedDay = today;
    });
  }

  void _shiftMonth(int delta) {
    final nextMonth =
        DateTime(_displayedMonth.year, _displayedMonth.month + delta, 1);
    final today = _normalizeDay(DateTime.now());
    final isTodayMonth =
        nextMonth.year == today.year && nextMonth.month == today.month;
    setState(() {
      _displayedMonth = nextMonth;
      _selectedDay = isTodayMonth ? today : nextMonth;
    });
  }

  void _selectDay(DateTime day) {
    final normalized = _normalizeDay(day);
    setState(() {
      _selectedDay = normalized;
      if (normalized.year != _displayedMonth.year ||
          normalized.month != _displayedMonth.month) {
        _displayedMonth = DateTime(normalized.year, normalized.month, 1);
      }
    });
  }

  List<TaskItem> _collectFilteredTasks(
    AppController controller,
    bool includeCompleted,
  ) {
    final byId = <String, TaskItem>{};
    for (final t in controller.visibleAgendaTasks) {
      byId[t.id] = t;
    }
    for (final t in controller.visibleExamTasks) {
      byId.putIfAbsent(t.id, () => t);
    }

    return byId.values.where((t) {
      if (t.deadline == null) return false;
      if (!includeCompleted && t.status.isDone) return false;
      switch (_kindFilter) {
        case _CalendarKindFilter.all:
          return true;
        case _CalendarKindFilter.assignments:
          return t.kind == TaskKind.assignment;
        case _CalendarKindFilter.exams:
          return t.kind == TaskKind.exam;
      }
    }).toList();
  }

  List<DateTime> _buildMonthGridDays(DateTime monthStart) {
    final leadingDays = monthStart.weekday - 1; // 周一 = 0
    final daysInMonth = DateTime(monthStart.year, monthStart.month + 1, 0).day;
    final totalCells = ((leadingDays + daysInMonth + 6) ~/ 7) * 7;
    return List<DateTime>.generate(
      totalCells,
      (index) => DateTime(
        monthStart.year,
        monthStart.month,
        1 - leadingDays + index,
      ),
    );
  }

  List<Color> _indicatorColorsForDay(
    List<TaskItem> dayTasks,
    DateTime now,
    bool includeCompleted,
  ) {
    if (dayTasks.isEmpty) return const [];
    var hasPendingExam = false;
    var hasUrgentPending = false;
    var hasOtherPending = false;
    var hasCompleted = false;

    for (final t in dayTasks) {
      if (t.status.isDone) {
        hasCompleted = true;
        continue;
      }
      final bucket = t.urgencyAt(now);
      final isUrgent =
          bucket == UrgencyBucket.overdue || bucket == UrgencyBucket.within24h;
      if (t.kind == TaskKind.exam) {
        hasPendingExam = true;
        if (isUrgent) hasUrgentPending = true;
      } else if (isUrgent) {
        hasUrgentPending = true;
      } else {
        hasOtherPending = true;
      }
    }

    final dots = <Color>[];
    if (hasPendingExam) dots.add(AppPalette.examViolet);
    if (hasUrgentPending) dots.add(AppPalette.urgencyRed);
    if (hasOtherPending) dots.add(AppPalette.cobaltBrand);
    if (dots.isEmpty && includeCompleted && hasCompleted) {
      dots.add(AppPalette.calmTeal);
    }
    return dots.take(3).toList();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final now = DateTime.now();
        final today = _normalizeDay(now);
        final includeCompleted = controller.showCompletedInAgenda;
        final tasks = _collectFilteredTasks(controller, includeCompleted);

        final tasksByDay = <int, List<TaskItem>>{};
        var monthExamCount = 0;
        var monthAssignmentCount = 0;

        for (final t in tasks) {
          final due = t.deadline!;
          tasksByDay.putIfAbsent(_dayKey(due), () => <TaskItem>[]).add(t);
          if (due.year == _displayedMonth.year &&
              due.month == _displayedMonth.month) {
            if (t.kind == TaskKind.exam) {
              monthExamCount++;
            } else if (t.kind == TaskKind.assignment) {
              monthAssignmentCount++;
            }
          }
        }

        final selectedTasks = List<TaskItem>.from(
          tasksByDay[_dayKey(_selectedDay)] ?? const <TaskItem>[],
        )..sort((a, b) {
            final cmp = a.deadline!.compareTo(b.deadline!);
            if (cmp != 0) return cmp;
            return a.title.compareTo(b.title);
          });

        final gridDays = _buildMonthGridDays(_displayedMonth);
        final cardColor =
            Theme.of(context).cardTheme.color ?? AppPalette.surfaceCard;
        final weekdayText = _weekdayLabels[_selectedDay.weekday - 1];

        return Scaffold(
          appBar: AppBar(
            title: const Text('日历视图'),
            actions: [
              TextButton(
                onPressed: _jumpToToday,
                style: TextButton.styleFrom(
                  foregroundColor: AppPalette.cobaltBrand,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: const Text(
                  '今天',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(0, 6, 0, 32),
            children: [
              // 顶部紧凑筛选条
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    for (final filter in _CalendarKindFilter.values) ...[
                      ChoiceChip(
                        label: Text(
                          filter.label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: _kindFilter == filter
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: _kindFilter == filter
                                ? AppPalette.cobaltBrand
                                : AppPalette.inkPrimary,
                          ),
                        ),
                        selected: _kindFilter == filter,
                        showCheckmark: false,
                        selectedColor: AppPalette.cobaltSoft,
                        backgroundColor: cardColor,
                        side: BorderSide(
                          color: _kindFilter == filter
                              ? AppPalette.cobaltBrand.withValues(alpha: 0.4)
                              : AppPalette.hairline,
                        ),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) =>
                            setState(() => _kindFilter = filter),
                      ),
                      const SizedBox(width: 8),
                    ],
                    FilterChip(
                      label: const Text('含已完成'),
                      selected: includeCompleted,
                      backgroundColor: cardColor,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onSelected: (v) =>
                          controller.setCategoryVisibility(completedInAgenda: v),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // 月历卡片
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppPalette.hairline),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 月份切换与月度统计
                      Row(
                        children: [
                          IconButton(
                            tooltip: '上个月',
                            onPressed: () => _shiftMonth(-1),
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.chevron_left_rounded,
                              size: 24,
                              color: AppPalette.inkPrimary,
                            ),
                          ),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${_displayedMonth.year}年${_displayedMonth.month}月',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: AppPalette.inkPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '本月 $monthExamCount 场考试 · $monthAssignmentCount 项作业',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: AppPalette.inkSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '下个月',
                            onPressed: () => _shiftMonth(1),
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.chevron_right_rounded,
                              size: 24,
                              color: AppPalette.inkPrimary,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 8),

                      // 周一至周日表头
                      Row(
                        children: List<Widget>.generate(
                          _weekdayLabels.length,
                          (i) => Expanded(
                            child: Center(
                              child: Text(
                                _weekdayLabels[i],
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: i >= 5
                                      ? AppPalette.inkMuted
                                      : AppPalette.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 6),

                      // 日期网格
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: gridDays.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          mainAxisExtent: 46,
                          mainAxisSpacing: 4,
                          crossAxisSpacing: 2,
                        ),
                        itemBuilder: (context, index) {
                          final cellDate = gridDays[index];
                          final isCurrentMonth =
                              cellDate.year == _displayedMonth.year &&
                                  cellDate.month == _displayedMonth.month;
                          final isToday = _isSameDay(cellDate, today);
                          final isSelected = _isSameDay(cellDate, _selectedDay);
                          final dayTasks =
                              tasksByDay[_dayKey(cellDate)] ?? const <TaskItem>[];
                          final dots = _indicatorColorsForDay(
                            dayTasks,
                            now,
                            includeCompleted,
                          );

                          Color textColor;
                          if (isSelected) {
                            textColor = Colors.white;
                          } else if (isToday) {
                            textColor = AppPalette.cobaltBrand;
                          } else if (!isCurrentMonth) {
                            textColor =
                                AppPalette.inkMuted.withValues(alpha: 0.55);
                          } else {
                            textColor = AppPalette.inkPrimary;
                          }

                          return Material(
                            color: Colors.transparent,
                            child: InkWell(
                              key: ValueKey<String>(
                                'calendar_day_${cellDate.year}_${cellDate.month}_${cellDate.day}',
                              ),
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _selectDay(cellDate),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 30,
                                    height: 30,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? AppPalette.cobaltBrand
                                          : Colors.transparent,
                                      shape: BoxShape.circle,
                                      border: !isSelected && isToday
                                          ? Border.all(
                                              color: AppPalette.cobaltBrand,
                                              width: 1.5,
                                            )
                                          : null,
                                    ),
                                    child: Text(
                                      '${cellDate.day}',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        height: 1.0,
                                        fontWeight: (isSelected || isToday)
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: textColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  SizedBox(
                                    height: 5,
                                    child: dots.isEmpty
                                        ? null
                                        : Row(
                                            mainAxisSize: MainAxisSize.min,
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              for (var i = 0;
                                                  i < dots.length;
                                                  i++) ...[
                                                if (i > 0)
                                                  const SizedBox(width: 2.5),
                                                Container(
                                                  width: 5,
                                                  height: 5,
                                                  decoration: BoxDecoration(
                                                    color: isCurrentMonth
                                                        ? dots[i]
                                                        : dots[i].withValues(
                                                            alpha: 0.45,
                                                          ),
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),

                      const SizedBox(height: 8),
                      const Divider(height: 1),
                      const SizedBox(height: 8),

                      // 紧凑圆点图例
                      const Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        alignment: WrapAlignment.center,
                        children: [
                          _DotLegend(color: AppPalette.examViolet, label: '考试'),
                          _DotLegend(
                            color: AppPalette.urgencyRed,
                            label: '24h/逾期',
                          ),
                          _DotLegend(
                            color: AppPalette.cobaltBrand,
                            label: '待办/作业',
                          ),
                          _DotLegend(color: AppPalette.calmTeal, label: '已完成'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // 选中日期日程小节标题
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                child: Text(
                  '${_selectedDay.month}月${_selectedDay.day}日 · 周$weekdayText · 共 ${selectedTasks.length} 项',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.inkSecondary,
                  ),
                ),
              ),

              if (selectedTasks.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 24,
                    ),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppPalette.hairline),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.event_available_outlined,
                          size: 18,
                          color: AppPalette.inkMuted,
                        ),
                        SizedBox(width: 8),
                        Text(
                          '当天暂无待办或考试安排',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppPalette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...selectedTasks.map(
                  (task) => Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: TaskCard(
                      task: task,
                      now: now,
                      onHide: () {
                        controller.setTaskHidden(task, true);
                        showAppToast(
                          context,
                          '已隐藏「${task.title}」',
                          actionLabel: '撤销',
                          onAction: () => controller.setTaskHidden(task, false),
                        );
                      },
                      onTogglePin: () =>
                          controller.setTaskPinned(task, !task.isPinned),
                      onToggleDone: () => controller.toggleTaskDone(task),
                      onOpenExternal: task.externalUrl == null
                          ? null
                          : () {
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => WebViewLauncherPage(
                                    title: task.title,
                                    url: task.externalUrl!,
                                  ),
                                ),
                              );
                            },
                      onOpenAttachment: !task.hasAttachment
                          ? null
                          : () async {
                              try {
                                await LocalAttachmentService.openAttachment(
                                  task.attachmentPath!,
                                );
                              } catch (e) {
                                if (!context.mounted) return;
                                showAppToast(context, '无法打开附件：$e');
                              }
                            },
                      onDeleteLocal: task.id.startsWith('local:')
                          ? () => controller.deleteLocalTask(task)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _DotLegend extends StatelessWidget {
  const _DotLegend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            color: AppPalette.inkMuted,
          ),
        ),
      ],
    );
  }
}
