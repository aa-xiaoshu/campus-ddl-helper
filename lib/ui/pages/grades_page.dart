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

        final filtered = _selectedCourseId == null
            ? allVisible
            : allVisible.where((g) => g.courseId == _selectedCourseId).toList();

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
              if (controller.hiddenGrades.isNotEmpty)
                TextButton(
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => HiddenItemsSheet(controller: controller),
                    );
                  },
                  child: Text('已隐藏 ${controller.hiddenGrades.length}'),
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
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
            children: [
              // 顶部统计摘要条
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      _SummaryMetric(
                        label: '已交记录',
                        value: '${filtered.length}',
                      ),
                      const SizedBox(width: 22),
                      _SummaryMetric(
                        label: '已出分均值',
                        value: avgScore == null
                            ? '--'
                            : avgScore.toStringAsFixed(1),
                        accent: AppPalette.cobaltBrand,
                      ),
                      const Spacer(),
                      if (uncachedCount > 0)
                        FilledButton.tonal(
                          onPressed: controller.isLoadingGrades
                              ? null
                              : () => controller.fetchMissingGrades(),
                          child: Text('拉取分数 ($uncachedCount)'),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // 课程筛选条
              if (courseNames.isNotEmpty)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: const Text('全部课程'),
                        selected: _selectedCourseId == null,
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
                            onSelected: (_) =>
                                setState(() => _selectedCourseId = e.key),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 12),
              if (filtered.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20, vertical: 34),
                    child: Column(
                      children: [
                        Icon(Icons.grading_outlined,
                            size: 38, color: AppPalette.cobaltBrand),
                        SizedBox(height: 10),
                        Text(
                          '暂无已提交的作业记录',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          '同步学习通后，所有「待批阅」和「已完成」作业都会汇总到这里，点击右上角按钮即可按需拉取分数与教师批语并永久缓存。',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppPalette.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...filtered.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _GradeCard(
                      item: item,
                      onRefresh: () => controller.refreshSingleGrade(item),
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
          style: const TextStyle(fontSize: 12, color: AppPalette.inkSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: accent ?? AppPalette.inkPrimary,
          ),
        ),
      ],
    );
  }
}

class _GradeCard extends StatelessWidget {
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

  Color _gradeBadgeColor() {
    if (item.score == null && item.ratingLabel == null) {
      return AppPalette.inkSecondary;
    }
    if (item.score != null && item.fullScore != null && item.fullScore! > 0) {
      final ratio = item.score! / item.fullScore!;
      if (ratio >= 0.85) return AppPalette.calmTeal;
      if (ratio >= 0.60) return AppPalette.cobaltBrand;
      return AppPalette.urgencyRed;
    }
    return AppPalette.cobaltBrand;
  }

  @override
  Widget build(BuildContext context) {
    final badgeColor = _gradeBadgeColor();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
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
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppPalette.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.courseName,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppPalette.inkSecondary,
                        ),
                      ),
                      if (item.timeRangeText != null &&
                          item.timeRangeText!.isNotEmpty) ...[
                        const SizedBox(height: 2),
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
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    item.displayGrade,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: badgeColor,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert,
                      size: 18, color: AppPalette.inkSecondary),
                  onSelected: (v) {
                    if (v == 'refresh') onRefresh();
                    if (v == 'hide') onHide();
                    if (v == 'open') onOpenOfficial?.call();
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'refresh',
                      child: Text('重新核对分数与批语'),
                    ),
                    if (onOpenOfficial != null)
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
            if (item.teacherComment != null &&
                item.teacherComment!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppPalette.paperCanvas,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppPalette.hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '教师批语',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.teacherComment!,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: AppPalette.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
