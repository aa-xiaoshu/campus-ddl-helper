import 'package:flutter/material.dart';

import '../../core/models/course_file.dart';
import '../../core/models/course_item.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import 'webview_launcher_page.dart';
import 'zhihuishu_portal_page.dart';

class CoursesPage extends StatelessWidget {
  const CoursesPage({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final courses = controller.allCourses;
        final active = courses
            .where((c) => c.trackingMode != CourseTrackingMode.hidden)
            .toList();
        final fullCount = courses
            .where((c) => c.trackingMode == CourseTrackingMode.full)
            .length;
        final ddlOnlyCount = courses
            .where((c) => c.trackingMode == CourseTrackingMode.ddlOnly)
            .length;
        final hidden = courses
            .where((c) => c.trackingMode == CourseTrackingMode.hidden)
            .toList();

        return Scaffold(
          appBar: AppBar(
            title: const Text('课程与进度'),
            actions: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '任务点',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppPalette.inkSecondary,
                    ),
                  ),
                  Switch(
                    value: controller.showTaskPointBars,
                    onChanged: (v) =>
                        controller.setCategoryVisibility(taskPointBars: v),
                  ),
                ],
              ),
              const SizedBox(width: 6),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: controller.syncAllConnected,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
              children: [
                if (courses.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 34,
                      ),
                      child: Column(
                        children: const [
                          Icon(
                            Icons.menu_book_outlined,
                            size: 38,
                            color: AppPalette.cobaltBrand,
                          ),
                          SizedBox(height: 12),
                          Text(
                            '尚未同步课程',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            '在「工具」页连接学习通、雨课堂或打开知到提取本页后，这里会自动展示全部课程、任务点完成度与资料。',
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
                else ...[
                  // 顶部课程统计摘要条
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppPalette.surfaceCard,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppPalette.hairline),
                    ),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.school_outlined,
                              size: 16,
                              color: AppPalette.cobaltBrand,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '共 ${courses.length} 门 · 完整追踪 $fullCount 门',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppPalette.inkPrimary,
                              ),
                            ),
                          ],
                        ),
                        if (ddlOnlyCount > 0)
                          _MiniCountTag(
                            label: '仅看 DDL $ddlOnlyCount',
                            bg: AppPalette.urgencyAmberSoft,
                            fg: AppPalette.urgencyAmber,
                          ),
                        if (hidden.isNotEmpty)
                          _MiniCountTag(
                            label: '已隐藏 ${hidden.length}',
                            bg: AppPalette.paperCanvas,
                            fg: AppPalette.inkSecondary,
                          ),
                      ],
                    ),
                  ),

                  ...active.map(
                    (c) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _CourseCard(
                        course: c,
                        showProgress: controller.showTaskPointBars &&
                            c.trackingMode == CourseTrackingMode.full,
                        onChangeMode: (mode) =>
                            controller.setCourseTrackingMode(c, mode),
                        onOpenFiles: () => _showCourseFilesSheet(context, c),
                        onOpenOfficial: () {
                          if (c.platform == 'zhihuishu') {
                            Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    ZhihuishuPortalPage(controller: controller),
                              ),
                            );
                            return;
                          }
                          final url = c.platform == 'yuketang'
                              ? 'https://${c.cpi.isNotEmpty ? c.cpi : 'changjiang.yuketang.cn'}/v2/web/studentLog/${c.clazzId}'
                              : 'https://mooc1.chaoxing.com/visit/stucoursemiddle?courseid=${c.courseId}&clazzid=${c.clazzId}&cpi=${c.cpi}&ismooc2=1&v=2';
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => WebViewLauncherPage(
                                title: c.name,
                                url: url,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  if (hidden.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      '已隐藏课程（${hidden.length}）',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...hidden.map(
                      (c) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          dense: true,
                          title: Row(
                            children: [
                              _PlatformPill(platform: c.platform),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  c.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          subtitle: c.teacher.isNotEmpty
                              ? Text(
                                  c.teacher,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : null,
                          trailing: TextButton(
                            onPressed: () => controller.setCourseTrackingMode(
                              c,
                              CourseTrackingMode.full,
                            ),
                            child: const Text('恢复显示'),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showCourseFilesSheet(
    BuildContext context,
    CourseItem course,
  ) async {
    final files = await controller.loadCourseFiles(course.id);
    if (!context.mounted) return;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CourseFilesSheet(course: course, files: files),
    );
  }
}

class _MiniCountTag extends StatelessWidget {
  const _MiniCountTag({
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

class _PlatformPill extends StatelessWidget {
  const _PlatformPill({required this.platform});

  final String platform;

  @override
  Widget build(BuildContext context) {
    final fg = AppPalette.platformFg(platform);
    final bg = AppPalette.platformBg(platform);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: fg.withValues(alpha: 0.18), width: 0.7),
      ),
      child: Text(
        AppPalette.platformName(platform),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

class _CourseCard extends StatelessWidget {
  const _CourseCard({
    required this.course,
    required this.showProgress,
    required this.onChangeMode,
    required this.onOpenFiles,
    required this.onOpenOfficial,
  });

  final CourseItem course;
  final bool showProgress;
  final ValueChanged<CourseTrackingMode> onChangeMode;
  final VoidCallback onOpenFiles;
  final VoidCallback onOpenOfficial;

  Color _modeDotColor(CourseTrackingMode mode) {
    switch (mode) {
      case CourseTrackingMode.full:
        return AppPalette.calmTeal;
      case CourseTrackingMode.ddlOnly:
        return AppPalette.urgencyAmber;
      case CourseTrackingMode.hidden:
        return AppPalette.inkMuted;
    }
  }

  Color _modeBgColor(CourseTrackingMode mode) {
    switch (mode) {
      case CourseTrackingMode.full:
        return AppPalette.calmTealSoft;
      case CourseTrackingMode.ddlOnly:
        return AppPalette.urgencyAmberSoft;
      case CourseTrackingMode.hidden:
        return AppPalette.paperCanvas;
    }
  }

  String _shortModeLabel(CourseTrackingMode mode) {
    switch (mode) {
      case CourseTrackingMode.full:
        return '完整追踪';
      case CourseTrackingMode.ddlOnly:
        return '仅看 DDL';
      case CourseTrackingMode.hidden:
        return '已隐藏';
    }
  }

  @override
  Widget build(BuildContext context) {
    final ratio = course.progressRatio;
    final modeColor = _modeDotColor(course.trackingMode);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 10),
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
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _PlatformPill(platform: course.platform),
                          Text(
                            course.name,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppPalette.inkPrimary,
                            ),
                          ),
                        ],
                      ),
                      if (course.teacher.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          course.teacher,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppPalette.inkSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<CourseTrackingMode>(
                  tooltip: '切换课程展示策略',
                  onSelected: onChangeMode,
                  itemBuilder: (_) => CourseTrackingMode.values
                      .map(
                        (m) => PopupMenuItem(
                          value: m,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    course.trackingMode == m
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_off,
                                    size: 16,
                                    color: _modeDotColor(m),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    m.label,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              Padding(
                                padding: const EdgeInsets.only(left: 22),
                                child: Text(
                                  m.description,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: AppPalette.inkMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: _modeBgColor(course.trackingMode),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: modeColor.withValues(alpha: 0.28),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6.5,
                          height: 6.5,
                          decoration: BoxDecoration(
                            color: modeColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _shortModeLabel(course.trackingMode),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: modeColor,
                          ),
                        ),
                        Icon(
                          Icons.arrow_drop_down,
                          size: 15,
                          color: modeColor,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (showProgress) ...[
              const SizedBox(height: 11),
              if (ratio != null) ...[
                Row(
                  children: [
                    const Text(
                      '章节任务点进度',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppPalette.inkSecondary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${course.completedTasks} / ${course.totalTasks}（${(ratio * 100).round()}%）',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: ratio >= 1.0
                            ? AppPalette.calmTeal
                            : AppPalette.cobaltBrand,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 6,
                    backgroundColor: AppPalette.hairline,
                    color: ratio >= 1.0
                        ? AppPalette.calmTeal
                        : AppPalette.cobaltBrand,
                  ),
                ),
              ] else
                const Text(
                  '本课程暂无章节任务点统计',
                  style: TextStyle(fontSize: 12, color: AppPalette.inkMuted),
                ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 0,
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: onOpenFiles,
                  icon: const Icon(Icons.folder_outlined, size: 16),
                  label: const Text('课程资料', style: TextStyle(fontSize: 13)),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: onOpenOfficial,
                  icon: const Icon(Icons.open_in_new, size: 15),
                  label: const Text('打开官方课程页', style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CourseFilesSheet extends StatelessWidget {
  const _CourseFilesSheet({required this.course, required this.files});

  final CourseItem course;
  final List<CourseFileItem> files;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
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
            Text(
              '${course.name} · 课程资料',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            if (files.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    '当前课程资料根目录暂无文件（若为「仅看作业与考试」模式，请切回「完整追踪」后刷新）。',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppPalette.inkMuted, fontSize: 13),
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: files.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (context, index) {
                    final f = files[index];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        f.isFolder
                            ? Icons.folder_rounded
                            : Icons.description_outlined,
                        color: f.isFolder
                            ? AppPalette.urgencyAmber
                            : AppPalette.cobaltBrand,
                      ),
                      title: Text(f.name),
                      subtitle: Text(
                        f.fileType,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      trailing: const Icon(Icons.chevron_right, size: 18),
                      onTap: f.openUrl == null
                          ? null
                          : () {
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => WebViewLauncherPage(
                                    title: f.name,
                                    url: f.openUrl!,
                                  ),
                                ),
                              );
                            },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
