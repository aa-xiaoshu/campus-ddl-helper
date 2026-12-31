import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/task_item.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../../services/local_attachment_service.dart';
import '../widgets/app_toast.dart';
import '../widgets/task_card.dart';
import 'webview_launcher_page.dart';

/// 日历视图的数据范围：将「待办/作业」与「考试周」彻底分离。
enum CalendarViewScope {
  /// 仅展示作业与手动待办（不含考试）
  agendaOnly,

  /// 仅展示考试安排（不含作业与手动待办）
  examsOnly,
}

enum _CalendarDisplayMode {
  weekly('周表'),
  monthly('月历');

  const _CalendarDisplayMode(this.label);
  final String label;
}

class _BlockTone {
  const _BlockTone({
    required this.accent,
  });

  final Color accent;
}

class _PositionedBlock {
  const _PositionedBlock({
    required this.task,
    required this.startMin,
    required this.endMin,
    required this.colIndex,
    required this.colCount,
  });

  final TaskItem task;
  final int startMin;
  final int endMin;
  final int colIndex;
  final int colCount;
}

/// 高校 DDL 助手原创日历视图：默认呈现克制纸感风格的周时间块网格（周表），
/// 并保留紧凑的「月历」总览切换；严格按 [CalendarViewScope] 区分「待办周历」与「考试周日历」。
class CalendarViewPage extends StatefulWidget {
  const CalendarViewPage({
    super.key,
    required this.controller,
    this.scope = CalendarViewScope.agendaOnly,
    this.initialDate,
  });

  final AppController controller;
  final CalendarViewScope scope;
  final DateTime? initialDate;

  @override
  State<CalendarViewPage> createState() => _CalendarViewPageState();
}

class _CalendarViewPageState extends State<CalendarViewPage> {
  static const List<String> _weekdayShort = [
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  static const int _gridStartHour = 8;
  static const int _gridEndHour = 24;
  static const int _gridTotalHours = _gridEndHour - _gridStartHour;
  static const double _hourHeight = 46.0;
  static const double _timeGutterWidth = 38.0;
  static const double _minBlockHeight = 52.0;

  /// 克制的学术色阶：低饱和纸感浅底 + 3px 左侧主色竖条，避免高饱和霓虹糖果感
  static const List<_BlockTone> _subjectTones = [
    _BlockTone(accent: AppPalette.cobaltBrand), // 学术钴蓝
    _BlockTone(accent: AppPalette.examViolet), // 典雅鸢尾紫
    _BlockTone(accent: AppPalette.calmTeal), // 松石青碧
    _BlockTone(accent: Color(0xFFC26D0A)), // 暖琥珀棕
    _BlockTone(accent: Color(0xFFB4436C)), // 灰调玫瑰
    _BlockTone(accent: Color(0xFF15803D)), // 学院松绿
    _BlockTone(accent: Color(0xFF0369A1)), // 晴空蔚蓝
    _BlockTone(accent: Color(0xFF4338CA)), // 墨靛蓝
  ];

  final ScrollController _gridScrollCtrl = ScrollController();

  _CalendarDisplayMode _displayMode = _CalendarDisplayMode.weekly;
  bool _showWeekend = true;
  bool _showCompletedExams = true;

  late DateTime _weekStart;
  late DateTime _displayedMonth;
  late DateTime _selectedDay;

  bool get _isExamsScope => widget.scope == CalendarViewScope.examsOnly;

  Color get _scopeAccent =>
      _isExamsScope ? AppPalette.examViolet : AppPalette.cobaltBrand;

  @override
  void initState() {
    super.initState();
    final seed = _resolveInitialSeedDate();
    _selectedDay = seed;
    _weekStart = _startOfWeek(seed);
    _displayedMonth = DateTime(seed.year, seed.month, 1);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToSmartInitialPosition();
    });
  }

  @override
  void dispose() {
    _gridScrollCtrl.dispose();
    super.dispose();
  }

  static DateTime _normalizeDay(DateTime dt) =>
      DateTime(dt.year, dt.month, dt.day);

  static DateTime _startOfWeek(DateTime dt) {
    final normalized = _normalizeDay(dt);
    return DateTime(
      normalized.year,
      normalized.month,
      normalized.day - (normalized.weekday - 1),
    );
  }

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static int _dayKey(DateTime dt) => dt.year * 10000 + dt.month * 100 + dt.day;

  static String _formatClock(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.hour)}:${two(dt.minute)}';
  }

  /// 计算标准 ISO 周序号（1~53）
  static int _weekNumberOfYear(DateTime date) {
    final dayOfYear =
        date.difference(DateTime(date.year, 1, 1)).inDays + 1;
    final woy = ((dayOfYear - date.weekday + 10) / 7).floor();
    if (woy < 1) {
      return _weekNumberOfYear(DateTime(date.year - 1, 12, 31));
    }
    if (woy > 52) {
      final dec31 = DateTime(date.year, 12, 31);
      if (dec31.weekday < 4) return 1;
    }
    return woy;
  }

  /// 确定性哈希（避免 Dart String.hashCode 在不同进程间波动），让同一门课始终固定同一色阶
  static _BlockTone _toneForTask(TaskItem task) {
    final key = (task.courseName != null && task.courseName!.trim().isNotEmpty)
        ? task.courseName!.trim()
        : task.title.trim();
    var hash = 5381;
    for (final unit in key.codeUnits) {
      hash = ((hash << 5) + hash + unit) & 0x7FFFFFFF;
    }
    return _subjectTones[hash % _subjectTones.length];
  }

  DateTime _resolveInitialSeedDate() {
    if (widget.initialDate != null) {
      return _normalizeDay(widget.initialDate!);
    }
    final today = _normalizeDay(DateTime.now());
    if (!_isExamsScope) {
      return today;
    }
    final thisWeekStart = _startOfWeek(today);
    final thisWeekEnd = thisWeekStart.add(const Duration(days: 7));
    final datedExams = widget.controller.visibleExamTasks
        .where((t) => t.deadline != null)
        .toList();
    if (datedExams.isEmpty) return today;

    final hasExamThisWeek = datedExams.any((t) {
      final d = _normalizeDay(t.deadline!);
      return !d.isBefore(thisWeekStart) && d.isBefore(thisWeekEnd);
    });
    if (hasExamThisWeek) return today;

    final upcomingPending = datedExams
        .where(
          (t) =>
              !t.status.isDone && !_normalizeDay(t.deadline!).isBefore(today),
        )
        .toList()
      ..sort((a, b) => a.deadline!.compareTo(b.deadline!));
    if (upcomingPending.isNotEmpty) {
      return _normalizeDay(upcomingPending.first.deadline!);
    }

    final upcomingAny = datedExams
        .where((t) => !_normalizeDay(t.deadline!).isBefore(today))
        .toList()
      ..sort((a, b) => a.deadline!.compareTo(b.deadline!));
    if (upcomingAny.isNotEmpty) {
      return _normalizeDay(upcomingAny.first.deadline!);
    }

    return today;
  }

  void _scrollToSmartInitialPosition() {
    if (!mounted || !_gridScrollCtrl.hasClients) return;
    final tasks = _collectScopedTasks(widget.controller, _includeCompleted);
    final weekEnd = _weekStart.add(Duration(days: _showWeekend ? 7 : 5));

    int? earliestMin;
    for (final t in tasks) {
      final due = t.deadline;
      if (due == null) continue;
      final d = _normalizeDay(due);
      if (d.isBefore(_weekStart) || !d.isBefore(weekEnd)) continue;
      if (due.hour < _gridStartHour) continue;
      final range = _blockMinuteRange(t);
      if (earliestMin == null || range.$1 < earliestMin) {
        earliestMin = range.$1;
      }
    }
    if (earliestMin == null) return;
    // 如果本周最早的日程在 14:00 以后（如晚间 DDL），轻微向下滚动以便首屏直接看到色块
    if (earliestMin >= 14 * 60) {
      final targetHour = ((earliestMin - 60) / 60.0) - _gridStartHour;
      final rawOffset = (targetHour * _hourHeight).clamp(
        0.0,
        _gridScrollCtrl.position.maxScrollExtent,
      );
      _gridScrollCtrl.jumpTo(rawOffset);
    }
  }

  bool get _includeCompleted => _isExamsScope
      ? _showCompletedExams
      : widget.controller.showCompletedInAgenda;

  void _toggleIncludeCompleted(bool nextValue) {
    if (_isExamsScope) {
      setState(() => _showCompletedExams = nextValue);
    } else {
      widget.controller.setCategoryVisibility(completedInAgenda: nextValue);
    }
  }

  List<TaskItem> _collectScopedTasks(
    AppController controller,
    bool includeCompleted,
  ) {
    if (_isExamsScope) {
      return controller.visibleExamTasks.where((t) {
        if (t.deadline == null) return false;
        if (!includeCompleted && t.status.isDone) return false;
        return true;
      }).toList();
    }

    return controller.visibleAgendaTasks.where((t) {
      if (t.kind == TaskKind.exam) return false;
      if (t.deadline == null) return false;
      if (!includeCompleted && t.status.isDone) return false;
      return true;
    }).toList();
  }

  void _jumpToCurrentWeekOrToday() {
    final today = _normalizeDay(DateTime.now());
    setState(() {
      _selectedDay = today;
      _weekStart = _startOfWeek(today);
      _displayedMonth = DateTime(today.year, today.month, 1);
    });
  }

  void _jumpToDate(DateTime date) {
    final normalized = _normalizeDay(date);
    setState(() {
      _selectedDay = normalized;
      _weekStart = _startOfWeek(normalized);
      _displayedMonth = DateTime(normalized.year, normalized.month, 1);
    });
  }

  void _shiftWeek(int deltaWeeks) {
    final nextStart = _weekStart.add(Duration(days: deltaWeeks * 7));
    final today = _normalizeDay(DateTime.now());
    final isTodayInNextWeek = !today.isBefore(nextStart) &&
        today.isBefore(nextStart.add(const Duration(days: 7)));
    setState(() {
      _weekStart = nextStart;
      _selectedDay = isTodayInNextWeek ? today : nextStart;
      _displayedMonth = DateTime(nextStart.year, nextStart.month, 1);
    });
  }

  void _shiftMonth(int deltaMonths) {
    final nextMonth =
        DateTime(_displayedMonth.year, _displayedMonth.month + deltaMonths, 1);
    final today = _normalizeDay(DateTime.now());
    final isTodayMonth =
        nextMonth.year == today.year && nextMonth.month == today.month;
    final nextSelected = isTodayMonth ? today : nextMonth;
    setState(() {
      _displayedMonth = nextMonth;
      _selectedDay = nextSelected;
      _weekStart = _startOfWeek(nextSelected);
    });
  }

  void _selectDay(DateTime day) {
    final normalized = _normalizeDay(day);
    setState(() {
      _selectedDay = normalized;
      _weekStart = _startOfWeek(normalized);
      if (normalized.year != _displayedMonth.year ||
          normalized.month != _displayedMonth.month) {
        _displayedMonth = DateTime(normalized.year, normalized.month, 1);
      }
    });
  }

  /// 计算单个色块在 [08:00, 24:00] 区间内的起止分钟
  static (int, int) _blockMinuteRange(TaskItem task) {
    final due = task.deadline!;
    const minStart = _gridStartHour * 60;
    const maxEnd = _gridEndHour * 60;
    const minVisualMinutes = 70; // 约 53.6px，保证标题与副标题清晰可读

    final dueMin = (due.hour * 60 + due.minute).clamp(minStart, maxEnd);

    if (task.kind == TaskKind.exam) {
      // 考试：以开考时间为起点，默认占 120 分钟（标准两小时考场块）
      final start = dueMin.clamp(minStart, maxEnd - minVisualMinutes);
      final end = (start + 120).clamp(start + minVisualMinutes, maxEnd);
      return (start, end);
    }

    // 作业 / 手动待办：以截止时间为终点向上锚定 90 分钟（如 23:59 落在 22:30-24:00）
    final snappedEnd = dueMin >= maxEnd - 5 ? maxEnd : dueMin;
    final end = snappedEnd.clamp(minStart + minVisualMinutes, maxEnd);
    final start = (end - 90).clamp(minStart, end - minVisualMinutes);
    return (start, end);
  }

  /// 为同一天内的时间块计算不重叠的列分配（标准区间图分栏算法）
  static List<_PositionedBlock> _layoutDayBlocks(List<TaskItem> dayTasks) {
    if (dayTasks.isEmpty) return const [];

    final entries = <({TaskItem task, int startMin, int endMin})>[];
    for (final t in dayTasks) {
      final range = _blockMinuteRange(t);
      entries.add((task: t, startMin: range.$1, endMin: range.$2));
    }

    entries.sort((a, b) {
      final cmpStart = a.startMin.compareTo(b.startMin);
      if (cmpStart != 0) return cmpStart;
      final cmpEnd = b.endMin.compareTo(a.endMin);
      if (cmpEnd != 0) return cmpEnd;
      return a.task.title.compareTo(b.task.title);
    });

    final result = <_PositionedBlock>[];
    var i = 0;
    while (i < entries.length) {
      // 找出一组相互连通的重叠簇
      final cluster = <({TaskItem task, int startMin, int endMin})>[entries[i]];
      var clusterMaxEnd = entries[i].endMin;
      var j = i + 1;
      while (j < entries.length && entries[j].startMin < clusterMaxEnd) {
        cluster.add(entries[j]);
        if (entries[j].endMin > clusterMaxEnd) {
          clusterMaxEnd = entries[j].endMin;
        }
        j++;
      }

      // 簇内按贪心策略分配子列
      final colEndMins = <int>[];
      final assignedCols = <int>[];
      for (final item in cluster) {
        var placedCol = -1;
        for (var c = 0; c < colEndMins.length; c++) {
          if (colEndMins[c] <= item.startMin) {
            placedCol = c;
            colEndMins[c] = item.endMin;
            break;
          }
        }
        if (placedCol == -1) {
          placedCol = colEndMins.length;
          colEndMins.add(item.endMin);
        }
        assignedCols.add(placedCol);
      }

      final totalCols = colEndMins.length;
      for (var k = 0; k < cluster.length; k++) {
        final item = cluster[k];
        result.add(
          _PositionedBlock(
            task: item.task,
            startMin: item.startMin,
            endMin: item.endMin,
            colIndex: assignedCols[k],
            colCount: totalCols,
          ),
        );
      }

      i = j;
    }

    return result;
  }

  List<DateTime> _buildMonthGridDays(DateTime monthStart) {
    final leadingDays = monthStart.weekday - 1;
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

  void _openTaskDetailSheet(BuildContext context, TaskItem initialTask) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _CalendarTaskDetailSheet(
        controller: widget.controller,
        taskId: initialTask.id,
        fallbackTask: initialTask,
        tone: _toneForTask(initialTask),
      ),
    );
  }

  TaskItem? _findNearestTaskOutsideWeek(
    List<TaskItem> tasks,
    DateTime weekStart,
    DateTime weekEnd,
    DateTime today,
  ) {
    final outside = tasks.where((t) {
      final d = _normalizeDay(t.deadline!);
      return d.isBefore(weekStart) || !d.isBefore(weekEnd);
    }).toList();
    if (outside.isEmpty) return null;

    final upcoming = outside
        .where((t) => !_normalizeDay(t.deadline!).isBefore(today))
        .toList()
      ..sort((a, b) => a.deadline!.compareTo(b.deadline!));
    if (upcoming.isNotEmpty) return upcoming.first;

    outside.sort((a, b) => b.deadline!.compareTo(a.deadline!));
    return outside.first;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final now = DateTime.now();
        final today = _normalizeDay(now);
        final includeCompleted = _includeCompleted;
        final tasks = _collectScopedTasks(controller, includeCompleted);

        final appearance = controller.appearanceConfig;
        final globalBgPath = appearance.backgroundImagePath;
        final hasExistingGlobalBg = globalBgPath != null &&
            globalBgPath.isNotEmpty &&
            File(globalBgPath).existsSync();
        final examBgPath = appearance.examBackgroundImagePath;
        final examBgFile = (examBgPath != null && examBgPath.isNotEmpty)
            ? File(examBgPath)
            : null;
        final hasExistingExamBg = examBgFile != null && examBgFile.existsSync();
        final hasExamPreset = appearance.examPresetId != null &&
            appearance.examPresetId!.trim().isNotEmpty;
        final useCustomExamBackdrop =
            _isExamsScope && (hasExistingExamBg || hasExamPreset);
        final hasCustomWallpaper = _isExamsScope
            ? (hasExistingExamBg || (!hasExamPreset && hasExistingGlobalBg))
            : hasExistingGlobalBg;

        final baseTheme = Theme.of(context);
        final examCardAlpha = hasExistingExamBg ? appearance.cardOpacity : 1.0;
        final examBarAlpha =
            hasExistingExamBg ? appearance.cardOpacity.clamp(0.75, 0.96) : 1.0;
        final examCardColor =
            AppPalette.surfaceCard.withValues(alpha: examCardAlpha);
        final examBarColor = hasExistingExamBg
            ? AppPalette.surfaceCard.withValues(alpha: examBarAlpha)
            : appearance.effectiveExamPreset.color;
        final cardColor = useCustomExamBackdrop
            ? examCardColor
            : (baseTheme.cardTheme.color ?? AppPalette.surfaceCard);

        final scaffold = Scaffold(
          backgroundColor: useCustomExamBackdrop ? Colors.transparent : null,
          appBar: AppBar(
            titleSpacing: 0,
            title: Text(
              _isExamsScope ? '考试周日历' : '待办周历',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            actions: [
              _SegmentedPillToggle<_CalendarDisplayMode>(
                items: const [
                  (_CalendarDisplayMode.weekly, '周表'),
                  (_CalendarDisplayMode.monthly, '月历'),
                ],
                selected: _displayMode,
                activeColor: _scopeAccent,
                backgroundColor: cardColor,
                onChanged: (mode) => setState(() => _displayMode = mode),
              ),
              const SizedBox(width: 4),
              TextButton(
                key: const Key('calendar_jump_today_btn'),
                onPressed: _jumpToCurrentWeekOrToday,
                style: TextButton.styleFrom(
                  foregroundColor: _scopeAccent,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 34),
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  _displayMode == _CalendarDisplayMode.weekly ? '本周' : '今天',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: _displayMode == _CalendarDisplayMode.weekly
              ? _buildWeeklyView(
                  context,
                  tasks: tasks,
                  now: now,
                  today: today,
                  includeCompleted: includeCompleted,
                  cardColor: cardColor,
                  hasCustomWallpaper: hasCustomWallpaper,
                )
              : _buildMonthlyView(
                  context,
                  tasks: tasks,
                  now: now,
                  today: today,
                  includeCompleted: includeCompleted,
                  cardColor: cardColor,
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

  Widget _buildWeeklyView(
    BuildContext context, {
    required List<TaskItem> tasks,
    required DateTime now,
    required DateTime today,
    required bool includeCompleted,
    required Color cardColor,
    required bool hasCustomWallpaper,
  }) {
    final dayCount = _showWeekend ? 7 : 5;
    final weekDays = List<DateTime>.generate(
      dayCount,
      (i) => _weekStart.add(Duration(days: i)),
    );
    final weekRangeEnd = _weekStart.add(Duration(days: dayCount - 1));
    final fullWeekEndExclusive = _weekStart.add(const Duration(days: 7));
    final visibleEndExclusive = _weekStart.add(Duration(days: dayCount));

    final dayGridTasks = <int, List<TaskItem>>{};
    final dayEarlyTasks = <int, List<TaskItem>>{};
    var weekItemCount = 0;
    var weekendItemCount = 0;

    for (final t in tasks) {
      final due = t.deadline!;
      final d = _normalizeDay(due);
      if (d.isBefore(_weekStart) || !d.isBefore(fullWeekEndExclusive)) {
        continue;
      }
      final dayOffset = d.difference(_weekStart).inDays;
      if (dayOffset >= 5) {
        weekendItemCount++;
      }
      if (dayOffset >= dayCount) continue;
      weekItemCount++;
      final key = _dayKey(d);
      if (due.hour < _gridStartHour) {
        dayEarlyTasks.putIfAbsent(key, () => <TaskItem>[]).add(t);
      } else {
        dayGridTasks.putIfAbsent(key, () => <TaskItem>[]).add(t);
      }
    }

    final hasEarlyRow = dayEarlyTasks.isNotEmpty;
    final weekNum = _weekNumberOfYear(_weekStart);
    final isCurrentWeek =
        !today.isBefore(_weekStart) && today.isBefore(fullWeekEndExclusive);
    final rangeLabel =
        '${_weekStart.month}月${_weekStart.day}日 – ${weekRangeEnd.month}月${weekRangeEnd.day}日';
    final weekPillLabel = isCurrentWeek ? '本周' : '第$weekNum周';
    final countSummary = _isExamsScope
        ? '本周 $weekItemCount 场考试'
        : '本周 $weekItemCount 项待办';

    final nearestOutside = weekItemCount == 0
        ? _findNearestTaskOutsideWeek(
            tasks,
            _weekStart,
            visibleEndExclusive,
            today,
          )
        : null;

    final gridSurfaceColor = hasCustomWallpaper
        ? AppPalette.surfaceCard.withValues(alpha: cardColor.a.clamp(0.86, 0.96))
        : AppPalette.surfaceCard;

    return Column(
      children: [
        // 顶部周导航栏：纸白底面 + 细线底边 + 等宽日期范围与周次微标 + 5/7天分段开关
        Container(
          decoration: BoxDecoration(
            color: gridSurfaceColor,
            border: const Border(
              bottom: BorderSide(color: AppPalette.hairline, width: 0.8),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(6, 4, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    key: const Key('calendar_prev_week_btn'),
                    tooltip: '上一周',
                    onPressed: () => _shiftWeek(-1),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    icon: const Icon(
                      Icons.chevron_left_rounded,
                      size: 21,
                      color: AppPalette.inkPrimary,
                    ),
                  ),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            rangeLabel,
                            key: const Key('calendar_week_headline'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              color: AppPalette.inkPrimary,
                              fontFeatures: AppPalette.tabularFigures,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isCurrentWeek
                                ? _scopeAccent.withValues(alpha: 0.10)
                                : AppPalette.paperCanvas,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: isCurrentWeek
                                  ? _scopeAccent.withValues(alpha: 0.24)
                                  : AppPalette.hairline,
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            weekPillLabel,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 10.5,
                              height: 1.15,
                              fontWeight: FontWeight.w600,
                              color: isCurrentWeek
                                  ? _scopeAccent
                                  : AppPalette.inkSecondary,
                              fontFeatures: AppPalette.tabularFigures,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('calendar_next_week_btn'),
                    tooltip: '下一周',
                    onPressed: () => _shiftWeek(1),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    icon: const Icon(
                      Icons.chevron_right_rounded,
                      size: 21,
                      color: AppPalette.inkPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: _scopeAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        countSummary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppPalette.inkSecondary,
                          fontFeatures: AppPalette.tabularFigures,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _SegmentedPillToggle<bool>(
                      items: [
                        const (false, '5天'),
                        (
                          true,
                          !_showWeekend && weekendItemCount > 0 ? '7天·' : '7天',
                        ),
                      ],
                      selected: _showWeekend,
                      activeColor: _scopeAccent,
                      backgroundColor: AppPalette.paperCanvas,
                      compact: true,
                      onChanged: (v) => setState(() => _showWeekend = v),
                    ),
                    const SizedBox(width: 6),
                    _CompactCompletedChip(
                      selected: includeCompleted,
                      activeColor: _scopeAccent,
                      onTap: () => _toggleIncludeCompleted(!includeCompleted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // 吸顶星期列头：上方克制星期字标 + 下方等宽日号，今日采用实心圆标
        Container(
          decoration: BoxDecoration(
            color: gridSurfaceColor,
            border: const Border(
              bottom: BorderSide(color: AppPalette.hairline, width: 0.7),
            ),
          ),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              SizedBox(
                width: _timeGutterWidth,
                child: Center(
                  child: Text(
                    '${_weekStart.month}月',
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.inkMuted,
                      fontFeatures: AppPalette.tabularFigures,
                    ),
                  ),
                ),
              ),
              for (var i = 0; i < weekDays.length; i++)
                Expanded(
                  child: _WeekDayHeaderCell(
                    date: weekDays[i],
                    weekdayLetter: _weekdayShort[weekDays[i].weekday - 1],
                    isToday: _isSameDay(weekDays[i], today),
                    accentColor: _scopeAccent,
                  ),
                ),
            ],
          ),
        ),

        // 若本周存在早于 08:00 的条目，在网格顶部呈现紧凑「08前」专行
        if (hasEarlyRow) ...[
          Container(
            decoration: BoxDecoration(
              color: gridSurfaceColor,
              border: const Border(
                bottom: BorderSide(color: AppPalette.hairline, width: 0.7),
              ),
            ),
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(
                  width: _timeGutterWidth,
                  child: Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      '08前',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.inkMuted,
                        fontFeatures: AppPalette.tabularFigures,
                      ),
                    ),
                  ),
                ),
                for (final day in weekDays)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final t in dayEarlyTasks[_dayKey(day)] ??
                              const <TaskItem>[])
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: _EarlyMorningChip(
                                task: t,
                                now: now,
                                tone: _toneForTask(t),
                                hasCustomWallpaper: hasCustomWallpaper,
                                onTap: () => _openTaskDetailSheet(context, t),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],

        // 空周快捷跳转条（当周无安排但其他周有日程时，一键直达）
        if (weekItemCount == 0 && nearestOutside != null)
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: _isExamsScope
                  ? AppPalette.examVioletSoft
                  : AppPalette.cobaltSoft,
              border: const Border(
                bottom: BorderSide(color: AppPalette.hairline, width: 0.7),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 15,
                  color: _scopeAccent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _isExamsScope
                        ? '本周暂无考试，最近一场在 ${nearestOutside.deadline!.month}月${nearestOutside.deadline!.day}日'
                        : '本周暂无待办，最近一项在 ${nearestOutside.deadline!.month}月${nearestOutside.deadline!.day}日',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: _scopeAccent,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _jumpToDate(nearestOutside.deadline!),
                  style: TextButton.styleFrom(
                    foregroundColor: _scopeAccent,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    '前往查看',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),

        // 主体：可纵向滚动的 08:00 - 24:00 纸感时间块网格
        Expanded(
          child: SingleChildScrollView(
            controller: _gridScrollCtrl,
            padding: const EdgeInsets.only(bottom: 24),
            child: SizedBox(
              height: _gridTotalHours * _hourHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 左侧时间轴
                  Container(
                    width: _timeGutterWidth,
                    color: hasCustomWallpaper
                        ? cardColor.withValues(alpha: cardColor.a * 0.72)
                        : AppPalette.surfaceCard,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var h = 0; h < _gridTotalHours; h++)
                          Positioned(
                            top: h == 0 ? 2 : h * _hourHeight - 6,
                            left: 0,
                            right: 5,
                            child: Text(
                              '${(_gridStartHour + h).toString().padLeft(2, '0')}:00',
                              textAlign: TextAlign.right,
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 9.5,
                                color: AppPalette.inkMuted,
                                fontFeatures: AppPalette.tabularFigures,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                  // 右侧 5 列或 7 列日程网格
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final totalWidth = constraints.maxWidth;
                        final colWidth = totalWidth / dayCount;
                        final totalHeight = _gridTotalHours * _hourHeight;
                        const pxPerMin = _hourHeight / 60.0;

                        final todayIndex = weekDays.indexWhere(
                          (d) => _isSameDay(d, today),
                        );
                        final showNowLine = todayIndex >= 0 &&
                            now.hour >= _gridStartHour &&
                            now.hour < _gridEndHour;
                        final nowTop = ((now.hour - _gridStartHour) * 60 +
                                now.minute) *
                            pxPerMin;

                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            // 网格底面（有壁纸时保持透出感，无壁纸时为纯净冷白纸面）
                            Positioned.fill(
                              child: ColoredBox(
                                color: hasCustomWallpaper
                                    ? cardColor.withValues(
                                        alpha: cardColor.a * 0.68,
                                      )
                                    : AppPalette.surfaceCard,
                              ),
                            ),

                            // 今日列极淡 3% 主题色渲染（克制纸感高亮，避免厚重色块）
                            if (todayIndex >= 0)
                              Positioned(
                                left: todayIndex * colWidth,
                                top: 0,
                                width: colWidth,
                                height: totalHeight,
                                child: ColoredBox(
                                  color: _scopeAccent.withValues(alpha: 0.03),
                                ),
                              ),

                            // 极细 0.6px 水平整点线
                            for (var h = 0; h <= _gridTotalHours; h++)
                              Positioned(
                                top: h * _hourHeight,
                                left: 0,
                                right: 0,
                                child: Container(
                                  height: 0.6,
                                  color: AppPalette.hairline,
                                ),
                              ),

                            // 轻盈半点节奏线（极淡 0.5px，增强时间刻度感而不显杂乱）
                            for (var h = 0; h < _gridTotalHours; h++)
                              Positioned(
                                top: (h + 0.5) * _hourHeight,
                                left: 0,
                                right: 0,
                                child: Container(
                                  height: 0.5,
                                  color: AppPalette.hairline
                                      .withValues(alpha: 0.42),
                                ),
                              ),

                            // 极细垂直列分隔线
                            for (var c = 0; c < dayCount; c++)
                              Positioned(
                                left: c * colWidth,
                                top: 0,
                                bottom: 0,
                                child: Container(
                                  width: 0.6,
                                  color: AppPalette.hairline
                                      .withValues(alpha: 0.72),
                                ),
                              ),

                            // 渲染每一天的轻质纸感时间块卡片
                            for (var c = 0; c < dayCount; c++)
                              ..._buildColumnBlocks(
                                context: context,
                                dayTasks: dayGridTasks[_dayKey(weekDays[c])] ??
                                    const <TaskItem>[],
                                now: now,
                                colLeft: c * colWidth,
                                colWidth: colWidth,
                                totalHeight: totalHeight,
                                pxPerMin: pxPerMin,
                                isCompactCols: _showWeekend,
                                hasCustomWallpaper: hasCustomWallpaper,
                              ),

                            // 当前时刻细线 + 6px 圆点指示器（仅当本周含今日且处于 08:00-24:00）
                            if (showNowLine)
                              Positioned(
                                key: const Key('calendar_now_indicator'),
                                left: todayIndex * colWidth - 3,
                                top: nowTop - 3,
                                width: colWidth + 3,
                                child: Row(
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: _scopeAccent,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    Expanded(
                                      child: Container(
                                        height: 1.3,
                                        color: _scopeAccent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildColumnBlocks({
    required BuildContext context,
    required List<TaskItem> dayTasks,
    required DateTime now,
    required double colLeft,
    required double colWidth,
    required double totalHeight,
    required double pxPerMin,
    required bool isCompactCols,
    required bool hasCustomWallpaper,
  }) {
    if (dayTasks.isEmpty) return const [];
    final positioned = _layoutDayBlocks(dayTasks);
    final widgets = <Widget>[];

    for (final block in positioned) {
      final rawTop = (block.startMin - _gridStartHour * 60) * pxPerMin;
      final rawHeight = (block.endMin - block.startMin) * pxPerMin;
      final height = math.max(rawHeight, _minBlockHeight);
      final top = rawTop.clamp(0.0, math.max(0.0, totalHeight - height));

      final subWidth = (colWidth - 2.0) / block.colCount;
      final left = colLeft + 1.0 + block.colIndex * subWidth;
      final cardWidth = math.max(12.0, subWidth - 1.5);
      final cardHeight = math.max(24.0, height - 2.0);

      widgets.add(
        Positioned(
          left: left,
          top: top + 1.0,
          width: cardWidth,
          height: cardHeight,
          child: _TimeBlockTile(
            task: block.task,
            now: now,
            tone: _toneForTask(block.task),
            isCompact: isCompactCols || block.colCount > 1,
            hasConflict: block.colCount > 1,
            hasCustomWallpaper: hasCustomWallpaper,
            tileHeight: cardHeight,
            tileWidth: cardWidth,
            onTap: () => _openTaskDetailSheet(context, block.task),
          ),
        ),
      );
    }

    return widgets;
  }

  Widget _buildMonthlyView(
    BuildContext context, {
    required List<TaskItem> tasks,
    required DateTime now,
    required DateTime today,
    required bool includeCompleted,
    required Color cardColor,
  }) {
    final tasksByDay = <int, List<TaskItem>>{};
    var monthTotalCount = 0;
    var monthPendingCount = 0;

    for (final t in tasks) {
      final due = t.deadline!;
      tasksByDay.putIfAbsent(_dayKey(due), () => <TaskItem>[]).add(t);
      if (due.year == _displayedMonth.year &&
          due.month == _displayedMonth.month) {
        monthTotalCount++;
        if (!t.status.isDone) monthPendingCount++;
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
    final weekdayText = _weekdayShort[_selectedDay.weekday - 1];
    final monthSubLabel = _isExamsScope
        ? '本月 $monthTotalCount 场考试 · 待考 $monthPendingCount 场'
        : '本月 $monthTotalCount 项待办 · 未完成 $monthPendingCount 项';

    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _isExamsScope ? '考试周月历总览' : '待办月历总览',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppPalette.inkSecondary,
                  ),
                ),
              ),
              _CompactCompletedChip(
                selected: includeCompleted,
                activeColor: _scopeAccent,
                onTap: () => _toggleIncludeCompleted(!includeCompleted),
              ),
            ],
          ),
        ),

        const SizedBox(height: 10),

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
                            monthSubLabel,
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

                Row(
                  children: List<Widget>.generate(
                    _weekdayShort.length,
                    (i) => Expanded(
                      child: Center(
                        child: Text(
                          _weekdayShort[i],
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

                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: gridDays.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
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
                      textColor = _scopeAccent;
                    } else if (!isCurrentMonth) {
                      textColor = AppPalette.inkMuted.withValues(alpha: 0.55);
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
                                    ? _scopeAccent
                                    : Colors.transparent,
                                shape: BoxShape.circle,
                                border: !isSelected && isToday
                                    ? Border.all(
                                        color: _scopeAccent,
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
                                          if (i > 0) const SizedBox(width: 2.5),
                                          Container(
                                            width: 5,
                                            height: 5,
                                            decoration: BoxDecoration(
                                              color: isCurrentMonth
                                                  ? dots[i]
                                                  : dots[i]
                                                      .withValues(alpha: 0.45),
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

                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  alignment: WrapAlignment.center,
                  children: [
                    if (_isExamsScope)
                      const _DotLegend(
                        color: AppPalette.examViolet,
                        label: '待考',
                      )
                    else
                      const _DotLegend(
                        color: AppPalette.cobaltBrand,
                        label: '待办/作业',
                      ),
                    const _DotLegend(
                      color: AppPalette.urgencyRed,
                      label: '24h/逾期',
                    ),
                    const _DotLegend(
                      color: AppPalette.calmTeal,
                      label: '已完成',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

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
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppPalette.hairline),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.event_available_outlined,
                    size: 18,
                    color: AppPalette.inkMuted,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _isExamsScope ? '当天暂无考试安排' : '当天暂无待办安排',
                    style: const TextStyle(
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
                  widget.controller.setTaskHidden(task, true);
                  showAppToast(
                    context,
                    '已隐藏「${task.title}」',
                    actionLabel: '撤销',
                    onAction: () => widget.controller.setTaskHidden(task, false),
                  );
                },
                onTogglePin: () =>
                    widget.controller.setTaskPinned(task, !task.isPinned),
                onToggleDone: () => widget.controller.toggleTaskDone(task),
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
                    ? () => widget.controller.deleteLocalTask(task)
                    : null,
              ),
            ),
          ),
      ],
    );
  }
}

class _SegmentedPillToggle<T> extends StatelessWidget {
  const _SegmentedPillToggle({
    required this.items,
    required this.selected,
    required this.activeColor,
    required this.backgroundColor,
    required this.onChanged,
    this.compact = false,
  });

  final List<(T, String)> items;
  final T selected;
  final Color activeColor;
  final Color backgroundColor;
  final ValueChanged<T> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final trackColor = Color.alphaBlend(
      AppPalette.inkPrimary.withValues(alpha: 0.035),
      backgroundColor,
    );
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(compact ? 8 : 9),
        border: Border.all(color: AppPalette.hairline, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final item in items)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(item.$1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 8 : 10,
                  vertical: compact ? 3 : 4,
                ),
                decoration: BoxDecoration(
                  color: selected == item.$1
                      ? AppPalette.surfaceCard
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(compact ? 6 : 7),
                  boxShadow: selected == item.$1
                      ? const [
                          BoxShadow(
                            color: Color(0x120F172A),
                            blurRadius: 3,
                            offset: Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  item.$2,
                  style: TextStyle(
                    fontSize: compact ? 11 : 12,
                    height: 1.15,
                    fontWeight: selected == item.$1
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: selected == item.$1
                        ? activeColor
                        : AppPalette.inkSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CompactCompletedChip extends StatelessWidget {
  const _CompactCompletedChip({
    required this.selected,
    required this.activeColor,
    required this.onTap,
  });

  final bool selected;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? activeColor.withValues(alpha: 0.12)
          : AppPalette.paperCanvas,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        key: const Key('calendar_completed_toggle'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? activeColor.withValues(alpha: 0.45)
                  : AppPalette.hairline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(Icons.check_rounded, size: 12, color: activeColor),
                const SizedBox(width: 2),
              ],
              Text(
                '含已完成',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? activeColor : AppPalette.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeekDayHeaderCell extends StatelessWidget {
  const _WeekDayHeaderCell({
    required this.date,
    required this.weekdayLetter,
    required this.isToday,
    required this.accentColor,
  });

  final DateTime date;
  final String weekdayLetter;
  final bool isToday;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final isWeekend = date.weekday >= DateTime.saturday;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            weekdayLetter,
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.15,
              fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
              color: isToday
                  ? accentColor
                  : (isWeekend
                      ? AppPalette.inkMuted.withValues(alpha: 0.85)
                      : AppPalette.inkMuted),
            ),
          ),
          const SizedBox(height: 3),
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isToday ? accentColor : Colors.transparent,
              shape: BoxShape.circle,
            ),
            child: Text(
              '${date.day}',
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.0,
                fontWeight: isToday ? FontWeight.w700 : FontWeight.w600,
                color: isToday
                    ? Colors.white
                    : (isWeekend
                        ? AppPalette.inkSecondary
                        : AppPalette.inkPrimary),
                fontFeatures: AppPalette.tabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EarlyMorningChip extends StatelessWidget {
  const _EarlyMorningChip({
    required this.task,
    required this.now,
    required this.tone,
    required this.hasCustomWallpaper,
    required this.onTap,
  });

  final TaskItem task;
  final DateTime now;
  final _BlockTone tone;
  final bool hasCustomWallpaper;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDone = task.status.isDone;
    final urgency = task.urgencyAt(now);
    final isUrgent = !isDone &&
        (urgency == UrgencyBucket.overdue ||
            urgency == UrgencyBucket.within24h);
    final baseWhite =
        hasCustomWallpaper ? Colors.white.withValues(alpha: 0.92) : Colors.white;
    final railColor = isDone
        ? AppPalette.inkMuted.withValues(alpha: 0.5)
        : (isUrgent ? AppPalette.urgencyRed : tone.accent);
    final fillColor = isDone
        ? Color.alphaBlend(
            AppPalette.inkMuted.withValues(alpha: 0.08),
            baseWhite,
          )
        : Color.alphaBlend(
            (isUrgent ? AppPalette.urgencyRed : tone.accent)
                .withValues(alpha: 0.11),
            baseWhite,
          );
    final borderColor = isDone
        ? AppPalette.hairline
        : railColor.withValues(alpha: 0.24);

    return Material(
      color: fillColor,
      borderRadius: BorderRadius.circular(5.5),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey<String>('calendar_block_${task.id}'),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5.5),
            border: Border.all(color: borderColor, width: 0.8),
          ),
          child: Stack(
            children: [
              Positioned(
                left: 2,
                top: 2.5,
                bottom: 2.5,
                width: 2.5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: railColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6.5, 2.5, 3, 2.5),
                child: Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: isDone ? AppPalette.inkMuted : AppPalette.inkPrimary,
                    decoration: isDone ? TextDecoration.lineThrough : null,
                    decorationColor: AppPalette.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 高校 DDL 助手原创纸感时间块卡片：柔白浅色纸底 + 3px 左侧主色圆角条 + 0.8px 细描边 + 深色墨感文字
class _TimeBlockTile extends StatelessWidget {
  const _TimeBlockTile({
    required this.task,
    required this.now,
    required this.tone,
    required this.isCompact,
    required this.hasConflict,
    required this.hasCustomWallpaper,
    required this.tileHeight,
    required this.tileWidth,
    required this.onTap,
  });

  final TaskItem task;
  final DateTime now;
  final _BlockTone tone;
  final bool isCompact;
  final bool hasConflict;
  final bool hasCustomWallpaper;
  final double tileHeight;
  final double tileWidth;
  final VoidCallback onTap;

  String? _buildMetaLine() {
    if (task.kind == TaskKind.exam) {
      final parts = <String>[];
      if (task.location != null && task.location!.trim().isNotEmpty) {
        parts.add(task.location!.trim());
      }
      if (task.seatNumber != null && task.seatNumber!.trim().isNotEmpty) {
        parts.add(task.seatNumber!.trim());
      }
      if (parts.isNotEmpty) return parts.join('·');
    }
    if (task.courseName != null &&
        task.courseName!.trim().isNotEmpty &&
        task.courseName!.trim() != task.title.trim()) {
      return task.courseName!.trim();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isDone = task.status.isDone;
    final urgency = task.urgencyAt(now);
    final isUrgent = !isDone &&
        (urgency == UrgencyBucket.overdue ||
            urgency == UrgencyBucket.within24h);
    final highlightCoralRail = !isDone && (isUrgent || hasConflict);

    final baseWhite =
        hasCustomWallpaper ? Colors.white.withValues(alpha: 0.92) : Colors.white;
    final accentForFill = isUrgent ? AppPalette.urgencyRed : tone.accent;
    final fillColor = isDone
        ? Color.alphaBlend(
            AppPalette.inkMuted.withValues(alpha: 0.08),
            baseWhite,
          )
        : Color.alphaBlend(
            accentForFill.withValues(alpha: 0.11),
            baseWhite,
          );
    final railColor = isDone
        ? AppPalette.calmTeal.withValues(alpha: 0.55)
        : (highlightCoralRail ? AppPalette.urgencyRed : tone.accent);
    final borderColor = isDone
        ? AppPalette.hairline
        : (isUrgent
            ? AppPalette.urgencyRed.withValues(alpha: 0.28)
            : tone.accent.withValues(alpha: 0.24));

    final meta = _buildMetaLine();
    final clock = task.deadline != null
        ? _CalendarViewPageState._formatClock(task.deadline!)
        : '';

    final narrow = tileWidth < 30;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final titleSize = narrow ? 9.2 : (isCompact ? 10.2 : 11.2);
    final subSize = narrow ? 8.4 : (isCompact ? 9.0 : 9.8);

    final showMeta = meta != null && tileHeight >= 52 && !narrow;
    final clockMinHeight = textScale > 1.15 ? 76.0 : 64.0;
    final showClock = clock.isNotEmpty && tileHeight >= clockMinHeight && !narrow;
    final titleMaxLines = tileHeight >= 86
        ? 3
        : (showMeta ? 2 : (tileHeight >= 46 ? 2 : 1));

    final railWidth = narrow ? 2.5 : 3.0;
    final railLeft = narrow ? 1.5 : 2.5;
    final contentLeftPad = narrow ? 5.0 : 7.5;
    final contentRightPad = narrow ? 1.5 : (isCompact ? 3.0 : 5.0);

    return Material(
      color: fillColor,
      borderRadius: BorderRadius.circular(6.5),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey<String>('calendar_block_${task.id}'),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6.5),
            border: Border.all(
              color: borderColor,
              width: 0.8,
            ),
          ),
          child: Stack(
            children: [
              // 左侧 3px 圆角主色竖条（冲突或 24h 内紧急项切换为珊瑚红警示条）
              Positioned(
                left: railLeft,
                top: narrow ? 2.5 : 3.0,
                bottom: narrow ? 2.5 : 3.0,
                width: railWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: railColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  contentLeftPad,
                  3.5,
                  contentRightPad,
                  3.5,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: isDone && !narrow
                                ? Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Padding(
                                        padding: EdgeInsets.only(top: 1.5),
                                        child: Icon(
                                          Icons.check_rounded,
                                          size: 10,
                                          color: AppPalette.calmTeal,
                                        ),
                                      ),
                                      const SizedBox(width: 1.5),
                                      Expanded(
                                        child: Text(
                                          task.title,
                                          maxLines: titleMaxLines,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: titleSize,
                                            height: 1.18,
                                            fontWeight: FontWeight.w500,
                                            color: AppPalette.inkMuted,
                                            decoration:
                                                TextDecoration.lineThrough,
                                            decorationColor:
                                                AppPalette.inkMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    task.title,
                                    maxLines: titleMaxLines,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: titleSize,
                                      height: 1.18,
                                      fontWeight: isDone
                                          ? FontWeight.w500
                                          : FontWeight.w600,
                                      color: isDone
                                          ? AppPalette.inkMuted
                                          : AppPalette.inkPrimary,
                                      decoration: isDone
                                          ? TextDecoration.lineThrough
                                          : null,
                                      decorationColor: AppPalette.inkMuted,
                                    ),
                                  ),
                          ),
                          if (showMeta) ...[
                            const SizedBox(height: 1.5),
                            Flexible(
                              child: Text(
                                meta,
                                maxLines: tileHeight >= 86 ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: subSize,
                                  height: 1.14,
                                  fontWeight: FontWeight.w500,
                                  color: isDone
                                      ? AppPalette.inkMuted
                                          .withValues(alpha: 0.8)
                                      : AppPalette.inkSecondary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (showClock)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          clock,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: TextStyle(
                            fontSize: subSize - 0.2,
                            height: 1.05,
                            fontWeight: FontWeight.w600,
                            color: isDone
                                ? AppPalette.inkMuted
                                : (isUrgent
                                    ? AppPalette.urgencyRed
                                    : tone.accent.withValues(alpha: 0.92)),
                            fontFeatures: AppPalette.tabularFigures,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 点击周表时间块后弹出的详情底栏
class _CalendarTaskDetailSheet extends StatefulWidget {
  const _CalendarTaskDetailSheet({
    required this.controller,
    required this.taskId,
    required this.fallbackTask,
    required this.tone,
  });

  final AppController controller;
  final String taskId;
  final TaskItem fallbackTask;
  final _BlockTone tone;

  @override
  State<_CalendarTaskDetailSheet> createState() =>
      _CalendarTaskDetailSheetState();
}

class _CalendarTaskDetailSheetState extends State<_CalendarTaskDetailSheet> {
  late TaskItem _lastKnownTask;

  @override
  void initState() {
    super.initState();
    _lastKnownTask = widget.fallbackTask;
  }

  TaskItem _resolveLatestTask() {
    for (final t in widget.controller.visibleExamTasks) {
      if (t.id == widget.taskId) return t;
    }
    for (final t in widget.controller.visibleAgendaTasks) {
      if (t.id == widget.taskId) return t;
    }
    for (final t in widget.controller.hiddenTasks) {
      if (t.id == widget.taskId) return t;
    }
    return _lastKnownTask;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final tone = widget.tone;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final task = _resolveLatestTask();
        final now = DateTime.now();
        final isExam = task.kind == TaskKind.exam;
        final isDone = task.status.isDone;
        final due = task.deadline;
        final countdown = task.countdownText(now);
        final urgency = task.urgencyAt(now);
        final isUrgent = !isDone &&
            (urgency == UrgencyBucket.overdue ||
                urgency == UrgencyBucket.within24h);

        final dateTimeStr = due != null
            ? '${due.year}年${due.month}月${due.day}日 (周${_CalendarViewPageState._weekdayShort[due.weekday - 1]}) ${_CalendarViewPageState._formatClock(due)}'
            : (task.deadlineLabel ?? '未设时间');

        final locationParts = <String>[
          if (task.location != null && task.location!.trim().isNotEmpty)
            task.location!.trim(),
          if (task.seatNumber != null && task.seatNumber!.trim().isNotEmpty)
            '座位 ${task.seatNumber!.trim()}',
        ];
        final reviewProgress =
            isExam ? controller.examReviewProgressFor(task.id) : 0;

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppPalette.hairline,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 顶部类型、来源与完成态标签
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Color.alphaBlend(
                          tone.accent.withValues(alpha: 0.11),
                          Colors.white,
                        ),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: tone.accent.withValues(alpha: 0.24),
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: tone.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            task.kind.label,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: tone.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppPalette.platformBg(task.source.code),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        task.source.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppPalette.platformFg(task.source.code),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isDone
                            ? AppPalette.calmTealSoft
                            : (isUrgent
                                ? AppPalette.urgencyRedSoft
                                : AppPalette.cobaltSoft),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isDone ? (isExam ? '已考完' : '已完成') : countdown,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isDone
                              ? AppPalette.calmTeal
                              : (isUrgent
                                  ? AppPalette.urgencyRed
                                  : AppPalette.cobaltBrand),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // 完整标题
                Text(
                  task.title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.inkPrimary,
                    height: 1.3,
                  ),
                ),

                if (task.courseName != null &&
                    task.courseName!.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    task.courseName!.trim(),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: AppPalette.inkSecondary,
                    ),
                  ),
                ],

                const SizedBox(height: 14),

                // 关键元信息列表
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppPalette.paperCanvas,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppPalette.hairline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _DetailInfoRow(
                        icon: Icons.schedule_rounded,
                        label: isExam ? '开考时间' : '截止时间',
                        value: dateTimeStr,
                      ),
                      if (locationParts.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        _DetailInfoRow(
                          icon: Icons.location_on_outlined,
                          label: isExam ? '考场座位' : '地点',
                          value: locationParts.join(' · '),
                        ),
                      ],
                      if (isExam && reviewProgress > 0) ...[
                        const SizedBox(height: 8),
                        _DetailInfoRow(
                          icon: Icons.trending_up_rounded,
                          label: '复习进度',
                          value: '$reviewProgress%',
                        ),
                      ],
                      if (task.note != null &&
                          task.note!.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        _DetailInfoRow(
                          icon: Icons.notes_rounded,
                          label: '备注',
                          value: task.note!.trim(),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // 底部操作按钮区
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const Key('calendar_detail_toggle_done_btn'),
                      onPressed: () async {
                        final toggled = task.copyWith(
                          status:
                              isDone ? TaskStatus.pending : TaskStatus.completed,
                        );
                        setState(() => _lastKnownTask = toggled);
                        await controller.toggleTaskDone(task);
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            isDone ? AppPalette.inkSecondary : tone.accent,
                        foregroundColor: Colors.white,
                      ),
                      icon: Icon(
                        isDone
                            ? Icons.replay_rounded
                            : Icons.check_circle_outline_rounded,
                        size: 18,
                      ),
                      label: Text(
                        isDone
                            ? (isExam ? '恢复待考' : '恢复待办')
                            : (isExam ? '标记已考完' : '标记完成'),
                      ),
                    ),
                    if (task.hasAttachment)
                      OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            await LocalAttachmentService.openAttachment(
                              task.attachmentPath!,
                            );
                          } catch (e) {
                            if (!context.mounted) return;
                            showAppToast(context, '无法打开附件：$e');
                          }
                        },
                        icon: const Icon(Icons.attach_file_rounded, size: 17),
                        label: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 160),
                          child: Text(
                            task.attachmentName!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    if (task.externalUrl != null &&
                        task.externalUrl!.trim().isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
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
                        icon: const Icon(Icons.open_in_new_rounded, size: 17),
                        label: const Text('原平台查看'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.pop(context);
                        await controller.setTaskHidden(task, true);
                        if (!context.mounted) return;
                        showAppToast(
                          context,
                          '已隐藏「${task.title}」',
                          actionLabel: '撤销',
                          onAction: () =>
                              controller.setTaskHidden(task, false),
                        );
                      },
                      icon: const Icon(
                        Icons.visibility_off_outlined,
                        size: 17,
                      ),
                      label: const Text('隐藏'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DetailInfoRow extends StatelessWidget {
  const _DetailInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: AppPalette.inkSecondary),
        const SizedBox(width: 8),
        Text(
          '$label：',
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: AppPalette.inkSecondary,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppPalette.inkPrimary,
              height: 1.35,
            ),
          ),
        ),
      ],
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
