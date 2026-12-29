import 'package:flutter/material.dart';

import '../../core/models/grade_item.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../widgets/hidden_items_sheet.dart';
import 'webview_launcher_page.dart';

/// 独立「成绩与批阅」页面：集中查看已提交作业的分数、等级/评级与教师批语。
/// 采用本地 SQLite 永久缓存 + 按需低频拉取策略，避免高频刷接口触发风控。
class GradesPage extends StatefulWidget {
  const GradesPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<GradesPage> createState() => _GradesPageState();
}

class _GradesPageState extends State<GradesPage> {
  String? _selectedCourseId;
  bool _isSearching = false;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchCtrl.clear();
        _searchQuery = '';
      }
    });
  }

  bool _matchesQuery(GradeItem g, String q) {
    if (q.isEmpty) return true;
    final lower = q.toLowerCase();
    return g.title.toLowerCase().contains(lower) ||
        g.courseName.toLowerCase().contains(lower) ||
        (g.teacherComment?.toLowerCase().contains(lower) ?? false) ||
        (g.ratingLabel?.toLowerCase().contains(lower) ?? false) ||
        g.statusLabel.toLowerCase().contains(lower);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final allVisible = controller.visibleGrades;
        final courseNames = <String, String>{};
        for (final g in allVisible) {
          courseNames[g.courseId] = g.courseName;
        }

        final trimmedQuery = _searchQuery.trim();
        final filtered = allVisible.where((g) {
          if (_selectedCourseId != null && g.courseId != _selectedCourseId) {
            return false;
          }
          return _matchesQuery(g, trimmedQuery);
        }).toList();

        final numeric = filtered.where((g) => g.score != null).toList();
        final avgScore = numeric.isEmpty
            ? null
            : numeric.map((g) => g.score!).reduce((a, b) => a + b) /
                numeric.length;
        final uncachedCount = filtered
            .where((g) => g.score == null && g.ratingLabel == null)
            .length;

        return Scaffold(
          appBar: AppBar(
            title: const Text('成绩与批阅'),
            actions: [
              IconButton(
                tooltip: _isSearching ? '关闭搜索' : '搜索作业或批语',
                onPressed: _toggleSearch,
                icon: Icon(
                  _isSearching ? Icons.search_off_rounded : Icons.search_rounded,
                  size: 21,
                ),
              ),
              if (controller.hiddenGrades.isNotEmpty)
                TextButton(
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
                  child: Text(
                    '已隐藏 ${controller.hiddenGrades.length}',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              IconButton(
                tooltip: '按需拉取未缓存的批阅分数',
                onPressed: controller.isLoadingGrades
                    ? null
                    : () async {
                        final count = await controller.fetchMissingGrades();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              count > 0
                                  ? '已拉取并本地缓存 $count 条作业分数与批语'
                                  : '当前展示的作业分数均已缓存（可点单条右侧菜单重新核对）',
                            ),
                          ),
                        );
                      },
                icon: controller.isLoadingGrades
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_for_offline_outlined),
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
                      hintText: '搜索作业名、课程或教师批语…',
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
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(0, 4, 0, 32),
                  children: [
                    // 顶部统计摘要条
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              _SummaryMetric(
                                label: '已交记录',
                                value: '${filtered.length}',
                              ),
                              const SizedBox(width: 20),
                              _SummaryMetric(
                                label: '已出分均值',
                                value: avgScore == null
                                    ? '--'
                                    : avgScore.toStringAsFixed(1),
                                accent: AppPalette.cobaltBrand,
                              ),
                              const Spacer(),
                              if (uncachedCount > 0)
                                Flexible(
                                  child: FilledButton.tonal(
                                    style: FilledButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    onPressed: controller.isLoadingGrades
                                        ? null
                                        : () => controller.fetchMissingGrades(),
                                    child: Text(
                                      '拉取分数 ($uncachedCount)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // 课程筛选条（全宽横向滚动 + 16px 内边距，首枚永不裁切）
                    if (courseNames.isNotEmpty) ...[
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            ChoiceChip(
                              label: const Text('全部课程'),
                              selected: _selectedCourseId == null,
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              onSelected: (_) =>
                                  setState(() => _selectedCourseId = null),
                            ),
                            const SizedBox(width: 8),
                            ...courseNames.entries.map(
                              (e) => Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(e.value),
                                  selected: _selectedCourseId == e.key,
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  onSelected: (_) =>
                                      setState(() => _selectedCourseId = e.key),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    if (filtered.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 34,
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  trimmedQuery.isNotEmpty
                                      ? Icons.search_off_rounded
                                      : Icons.grading_outlined,
                                  size: 38,
                                  color: AppPalette.cobaltBrand,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  trimmedQuery.isNotEmpty
                                      ? '未找到匹配的成绩记录'
                                      : '暂无已提交的作业记录',
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  trimmedQuery.isNotEmpty
                                      ? '可以更换关键词或清空搜索条件查看全部成绩。'
                                      : '同步学习通后，所有「待批阅」和「已完成」作业都会汇总到这里，点击右上角按钮即可按需拉取分数与教师批语并永久缓存。',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppPalette.inkSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      ...filtered.map(
                        (item) => Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                          child: _GradeCard(
                            item: item,
                            onRefresh: () =>
                                controller.refreshSingleGrade(item),
                            onHide: () => controller.setGradeHidden(item, true),
                            onOpenOfficial: item.detailUrl == null
                                ? null
                                : () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute<void>(
                                        builder: (_) => WebViewLauncherPage(
                                          title: item.title,
                                          url: item.detailUrl!,
                                        ),
                                      ),
                                    );
                                  },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.value,
    this.accent,
  });

  final String label;
  final String value;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: AppPalette.inkSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: accent ?? AppPalette.inkPrimary,
          ),
        ),
      ],
    );
  }
}

class _ScoreTier {
  const _ScoreTier({
    required this.label,
    required this.fg,
    required this.bg,
  });

  final String label;
  final Color fg;
  final Color bg;
}

class _GradeCard extends StatefulWidget {
  const _GradeCard({
    required this.item,
    required this.onRefresh,
    required this.onHide,
    this.onOpenOfficial,
  });

  final GradeItem item;
  final VoidCallback onRefresh;
  final VoidCallback onHide;
  final VoidCallback? onOpenOfficial;

  @override
  State<_GradeCard> createState() => _GradeCardState();
}

class _GradeCardState extends State<_GradeCard> {
  bool _commentExpanded = false;

  _ScoreTier _resolveTier(GradeItem item) {
    if (item.score == null &&
        (item.ratingLabel == null || item.ratingLabel!.trim().isEmpty)) {
      if (item.statusLabel.contains('待批')) {
        return const _ScoreTier(
          label: '待批阅',
          fg: AppPalette.urgencyAmber,
          bg: AppPalette.urgencyAmberSoft,
        );
      }
      return const _ScoreTier(
        label: '已批阅',
        fg: AppPalette.cobaltBrand,
        bg: AppPalette.cobaltSoft,
      );
    }
    if (item.score != null) {
      final denom = (item.fullScore != null && item.fullScore! > 0)
          ? item.fullScore!
          : (item.score! <= 100 ? 100.0 : null);
      if (denom != null && denom > 0) {
        final ratio = item.score! / denom;
        if (ratio >= 0.85) {
          return const _ScoreTier(
            label: '优秀',
            fg: AppPalette.calmTeal,
            bg: AppPalette.calmTealSoft,
          );
        }
        if (ratio >= 0.60) {
          return const _ScoreTier(
            label: '良好',
            fg: AppPalette.cobaltBrand,
            bg: AppPalette.cobaltSoft,
          );
        }
        return const _ScoreTier(
          label: '待提升',
          fg: AppPalette.urgencyRed,
          bg: AppPalette.urgencyRedSoft,
        );
      }
      return const _ScoreTier(
        label: '已出分',
        fg: AppPalette.cobaltBrand,
        bg: AppPalette.cobaltSoft,
      );
    }
    final rating = item.ratingLabel!.trim();
    if (rating.contains('优') || rating.toUpperCase().startsWith('A')) {
      return const _ScoreTier(
        label: '优秀',
        fg: AppPalette.calmTeal,
        bg: AppPalette.calmTealSoft,
      );
    }
    if (rating.contains('良') || rating.toUpperCase().startsWith('B')) {
      return const _ScoreTier(
        label: '良好',
        fg: AppPalette.cobaltBrand,
        bg: AppPalette.cobaltSoft,
      );
    }
    if (rating.contains('待批')) {
      return const _ScoreTier(
        label: '待批阅',
        fg: AppPalette.urgencyAmber,
        bg: AppPalette.urgencyAmberSoft,
      );
    }
    return const _ScoreTier(
      label: '良好',
      fg: AppPalette.cobaltBrand,
      bg: AppPalette.cobaltSoft,
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final tier = _resolveTier(item);
    final hasComment =
        item.teacherComment != null && item.teacherComment!.trim().isNotEmpty;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: (item.score == null && item.ratingLabel == null)
            ? widget.onRefresh
            : widget.onOpenOfficial,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color: AppPalette.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: tier.bg,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: tier.fg.withValues(alpha: 0.2),
                                width: 0.7,
                              ),
                            ),
                            child: Text(
                              tier.label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: tier.fg,
                              ),
                            ),
                          ),
                          Text(
                            item.courseName,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppPalette.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                      if (item.timeRangeText != null &&
                          item.timeRangeText!.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          '作答时间：${item.timeRangeText}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppPalette.inkMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: tier.bg,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    item.displayGrade,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: tier.fg,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  icon: const Icon(
                    Icons.more_vert,
                    size: 18,
                    color: AppPalette.inkSecondary,
                  ),
                  onSelected: (v) {
                    if (v == 'refresh') widget.onRefresh();
                    if (v == 'hide') widget.onHide();
                    if (v == 'open') widget.onOpenOfficial?.call();
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'refresh',
                      child: Text('重新核对分数与批语'),
                    ),
                    if (widget.onOpenOfficial != null)
                      const PopupMenuItem(
                        value: 'open',
                        child: Text('在官方页面查看原题'),
                      ),
                    const PopupMenuItem(
                      value: 'hide',
                      child: Text('不展示此条'),
                    ),
                  ],
                ),
              ],
            ),
            if (hasComment) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: _CollapsibleTeacherComment(
                  comment: item.teacherComment!.trim(),
                  expanded: _commentExpanded,
                  onToggle: () =>
                      setState(() => _commentExpanded = !_commentExpanded),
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

class _CollapsibleTeacherComment extends StatelessWidget {
  const _CollapsibleTeacherComment({
    required this.comment,
    required this.expanded,
    required this.onToggle,
  });

  final String comment;
  final bool expanded;
  final VoidCallback onToggle;

  static const TextStyle _commentStyle = TextStyle(
    fontSize: 13,
    height: 1.45,
    color: AppPalette.inkPrimary,
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppPalette.paperCanvas,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppPalette.hairline),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final painter = TextPainter(
            text: TextSpan(text: comment, style: _commentStyle),
            maxLines: 3,
            textDirection: Directionality.of(context),
          )..layout(maxWidth: constraints.maxWidth);
          final isLong = painter.didExceedMaxLines;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    '教师批语',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.inkSecondary,
                    ),
                  ),
                  const Spacer(),
                  if (isLong)
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: onToggle,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              expanded ? '收起' : '展开全部',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppPalette.cobaltBrand,
                              ),
                            ),
                            Icon(
                              expanded
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: AppPalette.cobaltBrand,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                comment,
                style: _commentStyle,
                maxLines: (!isLong || expanded) ? null : 3,
                overflow: (!isLong || expanded)
                    ? TextOverflow.visible
                    : TextOverflow.ellipsis,
              ),
            ],
          );
        },
      ),
    );
  }
}
