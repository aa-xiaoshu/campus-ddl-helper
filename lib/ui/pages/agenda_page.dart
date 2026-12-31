import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/brand.dart';
import '../../core/models/task_item.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../../services/local_attachment_service.dart';
import '../pages/calendar_view_page.dart';
import '../pages/exam_week_page.dart';
import '../pages/feature_guide_page.dart';
import '../pages/webview_launcher_page.dart';
import '../widgets/app_toast.dart';
import '../widgets/hidden_items_sheet.dart';
import '../widgets/task_card.dart';

enum _PlatformFilter {
  all('全部来源'),
  chaoxing('学习通'),
  yuketang('雨课堂'),
  zhihuishu('知到'),
  local('手动');

  const _PlatformFilter(this.label);
  final String label;

  bool matches(TaskSource source) {
    switch (this) {
      case _PlatformFilter.all:
        return true;
      case _PlatformFilter.chaoxing:
        return source == TaskSource.chaoxing;
      case _PlatformFilter.yuketang:
        return source == TaskSource.yuketang;
      case _PlatformFilter.zhihuishu:
        return source == TaskSource.zhihuishu;
      case _PlatformFilter.local:
        return source == TaskSource.manual ||
            source == TaskSource.textParse ||
            source == TaskSource.ocrImport;
    }
  }

  Color get accentFg {
    switch (this) {
      case _PlatformFilter.chaoxing:
        return AppPalette.cobaltBrand;
      case _PlatformFilter.yuketang:
        return AppPalette.calmTeal;
      case _PlatformFilter.zhihuishu:
        return AppPalette.examViolet;
      case _PlatformFilter.local:
        return AppPalette.urgencyAmber;
      case _PlatformFilter.all:
        return AppPalette.cobaltBrand;
    }
  }

  Color get accentBg {
    switch (this) {
      case _PlatformFilter.chaoxing:
        return AppPalette.cobaltSoft;
      case _PlatformFilter.yuketang:
        return AppPalette.calmTealSoft;
      case _PlatformFilter.zhihuishu:
        return AppPalette.examVioletSoft;
      case _PlatformFilter.local:
        return AppPalette.urgencyAmberSoft;
      case _PlatformFilter.all:
        return AppPalette.cobaltSoft;
    }
  }
}

class AgendaPage extends StatefulWidget {
  const AgendaPage({
    super.key,
    required this.controller,
    this.onOpenExamWeek,
  });

  final AppController controller;
  final VoidCallback? onOpenExamWeek;

  @override
  State<AgendaPage> createState() => _AgendaPageState();
}

class _AgendaPageState extends State<AgendaPage> {
  bool _isSearching = false;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  _PlatformFilter _platformFilter = _PlatformFilter.all;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    HapticFeedback.selectionClick();
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchCtrl.clear();
        _searchQuery = '';
      }
    });
  }

  void _resetAllFilters(
    AppController controller, {
    bool clearSearch = false,
  }) {
    HapticFeedback.selectionClick();
    if (clearSearch) {
      _searchCtrl.clear();
    }
    setState(() {
      if (clearSearch) {
        _searchQuery = '';
      }
      _platformFilter = _PlatformFilter.all;
    });
    controller.setCategoryVisibility(
      assignments: true,
      exams: true,
      manualTodos: true,
      completedInAgenda: false,
    );
  }

  bool _matchesQuery(TaskItem t, String q) {
    if (q.isEmpty) return true;
    final lower = q.toLowerCase();
    return t.title.toLowerCase().contains(lower) ||
        (t.courseName?.toLowerCase().contains(lower) ?? false) ||
        (t.location?.toLowerCase().contains(lower) ?? false) ||
        (t.seatNumber?.toLowerCase().contains(lower) ?? false) ||
        (t.note?.toLowerCase().contains(lower) ?? false);
  }

  Future<void> _openLocalTaskEditor(BuildContext context, TaskItem task) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LocalTaskEditSheet(
        controller: widget.controller,
        task: task,
      ),
    );
  }

  Future<void> _showFilterSheet(
    BuildContext context,
    AppController controller,
  ) async {
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return AnimatedBuilder(
              animation: controller,
              builder: (ctx, _) {
                final trimmedQuery = _searchQuery.trim();
                final matchedCount = controller.visibleAgendaTasks
                    .where((t) =>
                        _platformFilter.matches(t.source) &&
                        _matchesQuery(t, trimmedQuery))
                    .length;

                final hasResettable = _platformFilter != _PlatformFilter.all ||
                    !controller.showAssignments ||
                    !controller.showExams ||
                    !controller.showManualTodos ||
                    controller.showCompletedInAgenda;

                return _AgendaFilterSheet(
                  selectedPlatform: _platformFilter,
                  showAssignments: controller.showAssignments,
                  showExams: controller.showExams,
                  showManualTodos: controller.showManualTodos,
                  showCompletedInAgenda: controller.showCompletedInAgenda,
                  matchedCount: matchedCount,
                  hasResettable: hasResettable,
                  onSelectPlatform: (pf) {
                    HapticFeedback.selectionClick();
                    setState(() => _platformFilter = pf);
                    setSheetState(() {});
                  },
                  onToggleCategory: ({
                    bool? assignments,
                    bool? exams,
                    bool? manualTodos,
                    bool? completedInAgenda,
                  }) {
                    HapticFeedback.selectionClick();
                    controller.setCategoryVisibility(
                      assignments: assignments,
                      exams: exams,
                      manualTodos: manualTodos,
                      completedInAgenda: completedInAgenda,
                    );
                  },
                  onResetAll: () {
                    _resetAllFilters(controller);
                    setSheetState(() {});
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildCompactCategoryChip({
    required String label,
    required bool selected,
    required Color cardBg,
    required ValueChanged<bool> onSelected,
  }) {
    return FilterChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? AppPalette.cobaltBrand : AppPalette.inkSecondary,
        ),
      ),
      selected: selected,
      showCheckmark: false,
      selectedColor: AppPalette.cobaltSoft,
      backgroundColor: cardBg,
      side: BorderSide(
        color: selected
            ? AppPalette.cobaltBrand.withValues(alpha: 0.32)
            : AppPalette.hairline,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
      visualDensity: const VisualDensity(horizontal: -2, vertical: -3),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onSelected: (v) {
        HapticFeedback.selectionClick();
        onSelected(v);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final cardBg = Theme.of(context).cardTheme.color ?? AppPalette.surfaceCard;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final now = DateTime.now();
        final allVisible = controller.visibleAgendaTasks;
        final trimmedQuery = _searchQuery.trim();
        final tasks = allVisible
            .where((t) =>
                _platformFilter.matches(t.source) &&
                _matchesQuery(t, trimmedQuery))
            .toList();

        final hiddenTotal =
            controller.hiddenTasks.length + controller.hiddenGrades.length;

        final pendingCount = tasks.where((t) => !t.status.isDone).length;
        final urgent24hCount = tasks.where((t) {
          if (t.status.isDone) return false;
          final b = t.urgencyAt(now);
          return b == UrgencyBucket.within24h || b == UrgencyBucket.overdue;
        }).length;
        final examCount = tasks
            .where((t) => !t.status.isDone && t.kind == TaskKind.exam)
            .length;

        final grouped = <UrgencyBucket, List<TaskItem>>{};
        for (final b in UrgencyBucket.values) {
          grouped[b] = <TaskItem>[];
        }
        for (final t in tasks) {
          grouped[t.urgencyAt(now)]!.add(t);
        }

        final visibleBuckets = UrgencyBucket.values
            .where((b) => grouped[b]!.isNotEmpty)
            .toList();

        final hasCategoryDisabled = !controller.showAssignments ||
            !controller.showExams ||
            !controller.showManualTodos;
        final activeSecondaryCount =
            (_platformFilter != _PlatformFilter.all ? 1 : 0) +
                (controller.showCompletedInAgenda ? 1 : 0) +
                (!controller.showAssignments ? 1 : 0) +
                (!controller.showExams ? 1 : 0) +
                (!controller.showManualTodos ? 1 : 0);

        final hasActiveFilter = _platformFilter != _PlatformFilter.all ||
            trimmedQuery.isNotEmpty ||
            hasCategoryDisabled;

        final showOffscreenPlatformPill =
            _platformFilter != _PlatformFilter.all &&
                _platformFilter != _PlatformFilter.chaoxing;

        return Scaffold(
          appBar: AppBar(
            title: const Text(AppBrand.displayName),
            actions: [
              IconButton(
                key: const Key('agenda_appbar_calendar'),
                tooltip: '待办周表 / 月历',
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => CalendarViewPage(
                        controller: controller,
                        scope: CalendarViewScope.agendaOnly,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.calendar_month_outlined, size: 21),
              ),
              IconButton(
                tooltip: _isSearching ? '关闭搜索' : '搜索待办',
                onPressed: _toggleSearch,
                icon: Icon(
                  _isSearching ? Icons.search_off_rounded : Icons.search_rounded,
                  size: 21,
                ),
              ),
              if (hiddenTotal > 0)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => HiddenItemsSheet(controller: controller),
                    );
                  },
                  icon: const Icon(Icons.visibility_off_outlined, size: 16),
                  label: Text(
                    '已隐藏 $hiddenTotal',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              IconButton(
                tooltip: '同步已连接平台',
                onPressed: controller.isSyncing
                    ? null
                    : () => controller.syncAllConnected(),
                icon: controller.isSyncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
              ),
            ],
          ),
          body: Column(
            children: [
              if (_isSearching)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      hintText: '搜索标题、课程、考场或备注…',
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 19,
                        color: AppPalette.inkSecondary,
                      ),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              tooltip: '清空搜索词',
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                              icon: const Icon(Icons.close, size: 18),
                            )
                          : null,
                    ),
                  ),
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: controller.syncAllConnected,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(0, 2, 0, 96),
                    children: [
                      // 顶部克制摘要条（3 项内联指标，点击「考试周 ›」直达考试周视图）
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: _AgendaSummaryStrip(
                          pendingCount: pendingCount,
                          urgent24hCount: urgent24hCount,
                          examCount: examCount,
                          onTapExams: () {
                            HapticFeedback.selectionClick();
                            final onOpen = widget.onOpenExamWeek;
                            if (onOpen != null) {
                              onOpen();
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      ExamWeekPage(controller: controller),
                                ),
                              );
                            }
                          },
                        ),
                      ),

                      if (controller.showQuickGuideBanner)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: Material(
                            color: AppPalette.cobaltSoft.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(10),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) => const FeatureGuidePage(),
                                  ),
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(10, 4, 2, 4),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.lightbulb_outline_rounded,
                                      size: 16,
                                      color: AppPalette.cobaltBrand,
                                    ),
                                    const SizedBox(width: 6),
                                    const Expanded(
                                      child: Text(
                                        '30 秒指南：微信/QQ 划词、导图与 PDF/Word 怎么直达',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: AppPalette.cobaltBrand,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: '不再显示提示',
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 28,
                                        minHeight: 28,
                                      ),
                                      icon: const Icon(
                                        Icons.close,
                                        size: 15,
                                        color: AppPalette.cobaltBrand,
                                      ),
                                      onPressed:
                                          controller.dismissQuickGuideBanner,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),

                      // 单行聚合筛选栏：左侧快捷标签 + 右侧「筛选」抽屉入口（两排压缩为一排）
                      Row(
                        key: const Key('agenda_filter_bar'),
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.only(left: 16, right: 6),
                              child: Row(
                                children: [
                                  _buildCompactCategoryChip(
                                    label: '作业',
                                    selected: controller.showAssignments,
                                    cardBg: cardBg,
                                    onSelected: (v) => controller
                                        .setCategoryVisibility(assignments: v),
                                  ),
                                  const SizedBox(width: 5),
                                  _buildCompactCategoryChip(
                                    label: '考试',
                                    selected: controller.showExams,
                                    cardBg: cardBg,
                                    onSelected: (v) => controller
                                        .setCategoryVisibility(exams: v),
                                  ),
                                  if (showOffscreenPlatformPill) ...[
                                    const SizedBox(width: 5),
                                    _ActiveFilterPill(
                                      key: const Key(
                                          'agenda_active_platform_pill'),
                                      label: _platformFilter.label,
                                      fg: _platformFilter.accentFg,
                                      bg: _platformFilter.accentBg,
                                      onClear: () {
                                        HapticFeedback.selectionClick();
                                        setState(() => _platformFilter =
                                            _PlatformFilter.all);
                                      },
                                    ),
                                  ],
                                  if (controller.showCompletedInAgenda) ...[
                                    const SizedBox(width: 5),
                                    _ActiveFilterPill(
                                      key: const Key(
                                          'agenda_active_completed_pill'),
                                      label: '含已提交',
                                      fg: AppPalette.cobaltBrand,
                                      bg: AppPalette.cobaltSoft,
                                      onClear: () {
                                        HapticFeedback.selectionClick();
                                        controller.setCategoryVisibility(
                                          completedInAgenda: false,
                                        );
                                      },
                                    ),
                                  ],
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                    ),
                                    child: Container(
                                      width: 1,
                                      height: 16,
                                      color: AppPalette.hairline,
                                    ),
                                  ),
                                  ..._PlatformFilter.values.map((pf) {
                                    final selected = _platformFilter == pf;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 5),
                                      child: ChoiceChip(
                                        label: Text(
                                          pf.label,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: selected
                                                ? FontWeight.w600
                                                : FontWeight.w500,
                                            color: selected
                                                ? pf.accentFg
                                                : AppPalette.inkSecondary,
                                          ),
                                        ),
                                        selected: selected,
                                        showCheckmark: false,
                                        selectedColor: pf.accentBg,
                                        backgroundColor: cardBg,
                                        side: BorderSide(
                                          color: selected
                                              ? pf.accentFg
                                                  .withValues(alpha: 0.35)
                                              : AppPalette.hairline,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 0,
                                        ),
                                        labelPadding:
                                            const EdgeInsets.symmetric(
                                          horizontal: 2,
                                        ),
                                        visualDensity: const VisualDensity(
                                          horizontal: -2,
                                          vertical: -3,
                                        ),
                                        materialTapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        onSelected: (_) {
                                          HapticFeedback.selectionClick();
                                          setState(() => _platformFilter = pf);
                                        },
                                      ),
                                    );
                                  }),
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 1,
                                      right: 6,
                                    ),
                                    child: Container(
                                      width: 1,
                                      height: 16,
                                      color: AppPalette.hairline,
                                    ),
                                  ),
                                  _buildCompactCategoryChip(
                                    label: '手动待办',
                                    selected: controller.showManualTodos,
                                    cardBg: cardBg,
                                    onSelected: (v) => controller
                                        .setCategoryVisibility(manualTodos: v),
                                  ),
                                  const SizedBox(width: 5),
                                  _buildCompactCategoryChip(
                                    label: '含已提交',
                                    selected: controller.showCompletedInAgenda,
                                    cardBg: cardBg,
                                    onSelected: (v) =>
                                        controller.setCategoryVisibility(
                                      completedInAgenda: v,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 4, right: 14),
                            child: _FilterSheetButton(
                              key: const Key('agenda_filter_sheet_btn'),
                              activeCount: activeSecondaryCount,
                              cardBg: cardBg,
                              onTap: () =>
                                  _showFilterSheet(context, controller),
                            ),
                          ),
                        ],
                      ),

                      if (controller.statusBanner != null) ...[
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: _InlineNotice(
                            text: controller.statusBanner!,
                            isError: false,
                          ),
                        ),
                      ],
                      if (controller.lastError != null) ...[
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: _InlineNotice(
                            text: controller.lastError!,
                            isError: true,
                          ),
                        ),
                      ],
                      if (controller.recentDeadlineChanges.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: _DeadlineChangesBanner(
                            changes: controller.recentDeadlineChanges,
                            onDismiss: controller.dismissDeadlineChanges,
                          ),
                        ),
                      ],

                      if (tasks.isEmpty) ...[
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: _EmptyAgendaState(
                            hasSession: controller.hasAnyConnectedPlatform,
                            hasActiveFilter: hasActiveFilter,
                            onResetFilter: hasActiveFilter
                                ? () => _resetAllFilters(
                                      controller,
                                      clearSearch: true,
                                    )
                                : null,
                          ),
                        ),
                      ] else
                        ...visibleBuckets.asMap().entries.expand((entry) {
                          final index = entry.key;
                          final bucket = entry.value;
                          final bucketItems = grouped[bucket]!;
                          return [
                            _UrgencySectionHeader(
                              bucket: bucket,
                              count: bucketItems.length,
                              isFirst: index == 0,
                            ),
                            ...bucketItems.map(
                              (task) => Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 0, 16, 10),
                                child: TaskCard(
                                  task: task,
                                  now: now,
                                  onHide: () {
                                    controller.setTaskHidden(task, true);
                                    showAppToast(
                                      context,
                                      '已隐藏「${task.title}」',
                                      actionLabel: '撤销',
                                      onAction: () => controller
                                          .setTaskHidden(task, false),
                                    );
                                  },
                                  onTogglePin: () => controller.setTaskPinned(
                                      task, !task.isPinned),
                                  onToggleDone: () =>
                                      controller.toggleTaskDone(task),
                                  onOpenExternal: task.externalUrl == null
                                      ? null
                                      : () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  WebViewLauncherPage(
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
                                            await LocalAttachmentService
                                                .openAttachment(
                                              task.attachmentPath!,
                                            );
                                          } catch (e) {
                                            if (!context.mounted) return;
                                            showAppToast(
                                              context,
                                              '无法打开附件：$e',
                                            );
                                          }
                                        },
                                  onDeleteLocal: task.id.startsWith('local:')
                                      ? () => controller.deleteLocalTask(task)
                                      : null,
                                  onEditLocal: task.id.startsWith('local:')
                                      ? () =>
                                          _openLocalTaskEditor(context, task)
                                      : null,
                                ),
                              ),
                            ),
                          ];
                        }),
                    ],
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

class _FilterSheetButton extends StatelessWidget {
  const _FilterSheetButton({
    super.key,
    required this.activeCount,
    required this.cardBg,
    required this.onTap,
  });

  final int activeCount;
  final Color cardBg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = activeCount > 0;
    final fg = active ? AppPalette.cobaltBrand : AppPalette.inkSecondary;
    final bg = active ? AppPalette.cobaltSoft : cardBg;
    final borderColor = active
        ? AppPalette.cobaltBrand.withValues(alpha: 0.35)
        : AppPalette.hairline;

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.tune_rounded, size: 15, color: fg),
              const SizedBox(width: 3),
              Text(
                '筛选',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
              if (active) ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 0.5,
                  ),
                  decoration: BoxDecoration(
                    color: AppPalette.cobaltBrand,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$activeCount',
                    style: const TextStyle(
                      fontSize: 10.5,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ActiveFilterPill extends StatelessWidget {
  const _ActiveFilterPill({
    super.key,
    required this.label,
    required this.fg,
    required this.bg,
    required this.onClear,
  });

  final String label;
  final Color fg;
  final Color bg;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: fg.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onClear,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4.5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
              const SizedBox(width: 3),
              Icon(Icons.close_rounded, size: 13, color: fg),
            ],
          ),
        ),
      ),
    );
  }
}

class _AgendaFilterSheet extends StatelessWidget {
  const _AgendaFilterSheet({
    required this.selectedPlatform,
    required this.showAssignments,
    required this.showExams,
    required this.showManualTodos,
    required this.showCompletedInAgenda,
    required this.matchedCount,
    required this.hasResettable,
    required this.onSelectPlatform,
    required this.onToggleCategory,
    required this.onResetAll,
  });

  final _PlatformFilter selectedPlatform;
  final bool showAssignments;
  final bool showExams;
  final bool showManualTodos;
  final bool showCompletedInAgenda;
  final int matchedCount;
  final bool hasResettable;
  final ValueChanged<_PlatformFilter> onSelectPlatform;
  final void Function({
    bool? assignments,
    bool? exams,
    bool? manualTodos,
    bool? completedInAgenda,
  }) onToggleCategory;
  final VoidCallback onResetAll;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        key: const Key('agenda_filter_sheet'),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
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
                    '筛选待办',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.inkPrimary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '关闭筛选',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, size: 20),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              '来源筛选',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppPalette.inkSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _PlatformFilter.values.map((pf) {
                final selected = selectedPlatform == pf;
                return ChoiceChip(
                  label: Text(
                    pf.label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? pf.accentFg : AppPalette.inkSecondary,
                    ),
                  ),
                  selected: selected,
                  showCheckmark: false,
                  selectedColor: pf.accentBg,
                  backgroundColor: AppPalette.paperCanvas,
                  side: BorderSide(
                    color: selected
                        ? pf.accentFg.withValues(alpha: 0.38)
                        : AppPalette.hairline,
                  ),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: (_) => onSelectPlatform(pf),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            const Text(
              '显示内容',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppPalette.inkSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: const Text('作业'),
                  selected: showAssignments,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: (v) => onToggleCategory(assignments: v),
                ),
                FilterChip(
                  label: const Text('考试'),
                  selected: showExams,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: (v) => onToggleCategory(exams: v),
                ),
                FilterChip(
                  label: const Text('手动待办'),
                  selected: showManualTodos,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: (v) => onToggleCategory(manualTodos: v),
                ),
                FilterChip(
                  label: const Text('含已提交'),
                  selected: showCompletedInAgenda,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: (v) => onToggleCategory(completedInAgenda: v),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                OutlinedButton(
                  key: const Key('agenda_filter_reset_btn'),
                  onPressed: hasResettable ? onResetAll : null,
                  child: const Text('一键重置筛选'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text('查看 $matchedCount 条待办'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _UrgencySectionHeader extends StatelessWidget {
  const _UrgencySectionHeader({
    required this.bucket,
    required this.count,
    required this.isFirst,
  });

  final UrgencyBucket bucket;
  final int count;
  final bool isFirst;

  Color get _dotColor {
    switch (bucket) {
      case UrgencyBucket.overdue:
        return AppPalette.urgencyRed;
      case UrgencyBucket.within24h:
        return AppPalette.urgencyAmber;
      case UrgencyBucket.within72h:
        return AppPalette.cobaltBrand;
      case UrgencyBucket.thisWeek:
      case UrgencyBucket.noDeadline:
      case UrgencyBucket.ended:
        return AppPalette.inkMuted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOverdue = bucket == UrgencyBucket.overdue;
    final labelColor =
        isOverdue ? AppPalette.urgencyRed : AppPalette.inkSecondary;
    final pillBg = isOverdue
        ? AppPalette.urgencyRedSoft
        : AppPalette.hairline.withValues(alpha: 0.75);
    final pillFg = isOverdue ? AppPalette.urgencyRed : AppPalette.inkSecondary;

    return Padding(
      padding: EdgeInsets.fromLTRB(18, isFirst ? 10 : 16, 18, 8),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: _dotColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            bucket.label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.1,
              color: labelColor,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
            decoration: BoxDecoration(
              color: pillBg,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: pillFg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AgendaSummaryStrip extends StatelessWidget {
  const _AgendaSummaryStrip({
    required this.pendingCount,
    required this.urgent24hCount,
    required this.examCount,
    this.onTapExams,
  });

  final int pendingCount;
  final int urgent24hCount;
  final int examCount;
  final VoidCallback? onTapExams;

  @override
  Widget build(BuildContext context) {
    final surfaceColor =
        Theme.of(context).cardTheme.color ?? AppPalette.surfaceCard;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppPalette.hairline.withValues(alpha: 0.85),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: _StripMetric(
                label: '待完成',
                value: pendingCount,
                accent: pendingCount > 0
                    ? AppPalette.cobaltBrand
                    : AppPalette.inkPrimary,
              ),
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              indent: 4,
              endIndent: 4,
              color: AppPalette.hairline.withValues(alpha: 0.8),
            ),
            Expanded(
              child: _StripMetric(
                label: '24h 紧急',
                value: urgent24hCount,
                accent: urgent24hCount > 0
                    ? AppPalette.urgencyRed
                    : AppPalette.inkMuted,
              ),
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              indent: 4,
              endIndent: 4,
              color: AppPalette.hairline.withValues(alpha: 0.8),
            ),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: onTapExams,
                child: _StripMetric(
                  label: '考试周 ›',
                  value: examCount,
                  accent: examCount > 0
                      ? AppPalette.examViolet
                      : AppPalette.inkMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StripMetric extends StatelessWidget {
  const _StripMetric({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final int value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$value',
          maxLines: 1,
          style: TextStyle(
            fontSize: 17,
            height: 1.15,
            fontWeight: FontWeight.w700,
            color: accent,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 1.5),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11.5,
            color: AppPalette.inkSecondary,
          ),
        ),
      ],
    );
  }
}

class _LocalTaskEditSheet extends StatefulWidget {
  const _LocalTaskEditSheet({
    required this.controller,
    required this.task,
  });

  final AppController controller;
  final TaskItem task;

  @override
  State<_LocalTaskEditSheet> createState() => _LocalTaskEditSheetState();
}

class _LocalTaskEditSheetState extends State<_LocalTaskEditSheet> {
  late TaskKind _kind;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _courseCtrl;
  late final TextEditingController _locationCtrl;
  late final TextEditingController _seatCtrl;
  late final TextEditingController _noteCtrl;
  DateTime? _deadline;
  String? _attachmentPath;
  String? _attachmentName;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final t = widget.task;
    _kind = t.kind;
    _titleCtrl = TextEditingController(text: t.title);
    _courseCtrl = TextEditingController(text: t.courseName ?? '');
    _locationCtrl = TextEditingController(text: t.location ?? '');
    _seatCtrl = TextEditingController(text: t.seatNumber ?? '');
    _noteCtrl = TextEditingController(text: t.note ?? '');
    _deadline = t.deadline;
    _attachmentPath = t.attachmentPath;
    _attachmentName = t.attachmentName;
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
          : const TimeOfDay(hour: 23, minute: 59),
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

  Future<void> _pickAttachment() async {
    try {
      final picked = await LocalAttachmentService.pickAttachment();
      if (picked == null || !mounted) return;
      setState(() {
        _attachmentPath = picked.path;
        _attachmentName = picked.name;
      });
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, '导入文件失败：$e');
    }
  }

  Future<void> _openAttachment() async {
    if (_attachmentPath == null || _attachmentPath!.isEmpty) return;
    try {
      await LocalAttachmentService.openAttachment(_attachmentPath!);
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, '无法打开附件：$e');
    }
  }

  Future<void> _saveChanges() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      showAppToast(context, '标题不能为空');
      return;
    }
    setState(() => _saving = true);
    try {
      final original = widget.task;
      final courseTrim = _courseCtrl.text.trim();
      final locTrim = _locationCtrl.text.trim();
      final seatTrim = _seatCtrl.text.trim();
      final noteTrim = _noteCtrl.text.trim();

      final updated = original.copyWith(
        title: title,
        kind: _kind,
        courseName: courseTrim.isEmpty ? '' : courseTrim,
        deadline: _deadline,
        clearDeadline: _deadline == null,
        location: locTrim.isEmpty ? '' : locTrim,
        seatNumber: seatTrim.isEmpty ? '' : seatTrim,
        note: noteTrim.isEmpty ? '' : noteTrim,
        attachmentPath: _attachmentPath,
        attachmentName: _attachmentName,
        clearAttachment: _attachmentPath == null || _attachmentPath!.isEmpty,
      );
      await widget.controller.updateLocalTask(updated);
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final t = widget.task;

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
                      '编辑本地待办',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.inkPrimary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await widget.controller.toggleTaskDone(t);
                      if (context.mounted) Navigator.pop(context);
                    },
                    child: Text(t.status.isDone ? '恢复待完成' : '标记完成'),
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
              SegmentedButton<TaskKind>(
                segments: const [
                  ButtonSegment(value: TaskKind.assignment, label: Text('作业')),
                  ButtonSegment(value: TaskKind.exam, label: Text('考试')),
                  ButtonSegment(value: TaskKind.manual, label: Text('一般待办')),
                ],
                selected: {_kind},
                onSelectionChanged: (v) => setState(() => _kind = v.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(labelText: '标题 *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _courseCtrl,
                decoration: const InputDecoration(labelText: '所属课程 / 标签'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDateTime,
                      icon: const Icon(Icons.schedule, size: 17),
                      label: Text(
                        _deadline == null
                            ? '设置截止/开始时间'
                            : '${_deadline!.year}-${_deadline!.month.toString().padLeft(2, '0')}-${_deadline!.day.toString().padLeft(2, '0')} '
                                '${_deadline!.hour.toString().padLeft(2, '0')}:${_deadline!.minute.toString().padLeft(2, '0')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  if (_deadline != null)
                    IconButton(
                      tooltip: '清除时间',
                      onPressed: () => setState(() => _deadline = null),
                      icon: const Icon(Icons.close, size: 18),
                    ),
                ],
              ),
              if (_kind == TaskKind.exam ||
                  _locationCtrl.text.isNotEmpty ||
                  _seatCtrl.text.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _locationCtrl,
                        decoration: const InputDecoration(labelText: '考场 / 教室'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _seatCtrl,
                        decoration: const InputDecoration(labelText: '座位号'),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _noteCtrl,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '备注'),
              ),
              const SizedBox(height: 12),
              if (_attachmentName != null && _attachmentName!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppPalette.cobaltSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.attach_file_rounded,
                        size: 18,
                        color: AppPalette.cobaltBrand,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _attachmentName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppPalette.cobaltBrand,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _openAttachment,
                        child: const Text('打开'),
                      ),
                      IconButton(
                        tooltip: '移除附件',
                        onPressed: () => setState(() {
                          _attachmentPath = null;
                          _attachmentName = null;
                        }),
                        icon: const Icon(Icons.close, size: 18),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                )
              else
                OutlinedButton.icon(
                  onPressed: _pickAttachment,
                  icon: const Icon(Icons.attach_file_rounded, size: 18),
                  label: const Text('导入作业附件（PDF / Word / 图片等）'),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppPalette.urgencyRed,
                      side: BorderSide(
                        color: AppPalette.urgencyRed.withValues(alpha: 0.35),
                      ),
                    ),
                    onPressed: _saving
                        ? null
                        : () async {
                            await widget.controller.deleteLocalTask(t);
                            if (context.mounted) Navigator.pop(context);
                          },
                    icon: const Icon(Icons.delete_outline, size: 17),
                    label: const Text('删除'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _saveChanges,
                      child: Text(_saving ? '保存中…' : '保存修改'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice({required this.text, required this.isError});
  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: isError ? AppPalette.urgencyRedSoft : AppPalette.cobaltSoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          color: isError ? AppPalette.urgencyRed : AppPalette.cobaltBrand,
        ),
      ),
    );
  }
}

class _EmptyAgendaState extends StatelessWidget {
  const _EmptyAgendaState({
    required this.hasSession,
    required this.hasActiveFilter,
    this.onResetFilter,
  });

  final bool hasSession;
  final bool hasActiveFilter;
  final VoidCallback? onResetFilter;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
        child: Column(
          children: [
            Icon(
              hasActiveFilter
                  ? Icons.filter_alt_off_outlined
                  : Icons.task_alt_rounded,
              size: 38,
              color: AppPalette.cobaltBrand,
            ),
            const SizedBox(height: 10),
            Text(
              hasActiveFilter
                  ? '没有匹配当前筛选条件的待办'
                  : (hasSession ? '当前筛选下没有未完成待办' : '还没有待办条目'),
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: AppPalette.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasActiveFilter
                  ? '可以切换来源标签或清空搜索关键词查看全部待办。'
                  : (hasSession
                      ? '下拉可刷新同步，或点右下角「+」添加考试与待办。'
                      : '可以去「工具」页连接学习通/雨课堂，或直接点右下角「+」手动新建 / 粘贴文字 / 离线识图导入。'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppPalette.inkSecondary,
              ),
            ),
            if (onResetFilter != null) ...[
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: onResetFilter,
                child: const Text('清空筛选'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DeadlineChangesBanner extends StatelessWidget {
  const _DeadlineChangesBanner({
    required this.changes,
    required this.onDismiss,
  });

  final List<DeadlineChangeNotice> changes;
  final VoidCallback onDismiss;

  String _fmt(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final hasEarlier = changes.any((c) => c.isEarlier);
    final bg = hasEarlier ? AppPalette.urgencyRedSoft : AppPalette.urgencyAmberSoft;
    final fg = hasEarlier ? AppPalette.urgencyRed : AppPalette.urgencyAmber;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: fg.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.notifications_active_outlined, size: 17, color: fg),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '检测到 ${changes.length} 项截止时间变化',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
              IconButton(
                tooltip: '知道了',
                onPressed: onDismiss,
                icon: Icon(Icons.close, size: 16, color: fg),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ...changes.take(4).map((c) {
            final dir = c.isEarlier ? '提前' : '延后';
            final prefix = (c.courseName != null && c.courseName!.isNotEmpty)
                ? '${c.courseName} · '
                : '';
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '$prefix${c.title}：原 ${_fmt(c.oldDeadline)} → 现 ${_fmt(c.newDeadline)}（$dir ${c.formatDelta()}）',
                style: const TextStyle(
                  fontSize: 12.2,
                  color: AppPalette.inkPrimary,
                  height: 1.35,
                ),
              ),
            );
          }),
          const Text(
            '若之前导出过 .ics 到系统日历，建议重新导出覆盖核对。',
            style: TextStyle(
              fontSize: 11.5,
              color: AppPalette.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
