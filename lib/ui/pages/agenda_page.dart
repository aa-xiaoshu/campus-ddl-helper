import 'package:flutter/material.dart';

import '../../core/brand.dart';
import '../../core/models/task_item.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../pages/webview_launcher_page.dart';
import '../widgets/hidden_items_sheet.dart';
import '../widgets/task_card.dart';

class AgendaPage extends StatelessWidget {
  const AgendaPage({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final now = DateTime.now();
        final tasks = controller.visibleAgendaTasks;
        final hiddenTotal =
            controller.hiddenTasks.length + controller.hiddenGrades.length;

        final grouped = <UrgencyBucket, List<TaskItem>>{};
        for (final b in UrgencyBucket.values) {
          grouped[b] = <TaskItem>[];
        }
        for (final t in tasks) {
          grouped[t.urgencyAt(now)]!.add(t);
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text(AppBrand.displayName),
            actions: [
              if (hiddenTotal > 0)
                TextButton.icon(
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => HiddenItemsSheet(controller: controller),
                    );
                  },
                  icon: const Icon(Icons.visibility_off_outlined, size: 17),
                  label: Text('已隐藏 $hiddenTotal'),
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
          body: RefreshIndicator(
            onRefresh: controller.syncAllConnected,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
              children: [
                // 分类级独立显示开关条
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChip(
                        label: const Text('作业'),
                        selected: controller.showAssignments,
                        onSelected: (v) =>
                            controller.setCategoryVisibility(assignments: v),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Text('考试'),
                        selected: controller.showExams,
                        onSelected: (v) =>
                            controller.setCategoryVisibility(exams: v),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Text('手动待办'),
                        selected: controller.showManualTodos,
                        onSelected: (v) =>
                            controller.setCategoryVisibility(manualTodos: v),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Text('含已提交'),
                        selected: controller.showCompletedInAgenda,
                        onSelected: (v) => controller.setCategoryVisibility(
                          completedInAgenda: v,
                        ),
                      ),
                    ],
                  ),
                ),

                if (controller.statusBanner != null) ...[
                  const SizedBox(height: 10),
                  _InlineNotice(
                    text: controller.statusBanner!,
                    isError: false,
                  ),
                ],
                if (controller.lastError != null) ...[
                  const SizedBox(height: 10),
                  _InlineNotice(
                    text: controller.lastError!,
                    isError: true,
                  ),
                ],

                const SizedBox(height: 14),
                if (tasks.isEmpty)
                  _EmptyAgendaState(
                    hasSession: controller.hasAnyConnectedPlatform,
                  )
                else
                  ...UrgencyBucket.values.expand((bucket) {
                    final bucketItems = grouped[bucket]!;
                    if (bucketItems.isEmpty) return const <Widget>[];
                    return [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
                        child: Row(
                          children: [
                            Text(
                              bucket.label,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.inkSecondary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${bucketItems.length}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppPalette.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ...bucketItems.map(
                        (task) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: TaskCard(
                            task: task,
                            now: now,
                            onHide: () {
                              controller.setTaskHidden(task, true);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('已隐藏「${task.title}」'),
                                  action: SnackBarAction(
                                    label: '撤销',
                                    onPressed: () =>
                                        controller.setTaskHidden(task, false),
                                  ),
                                ),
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
                            onDeleteLocal: task.id.startsWith('local:')
                                ? () => controller.deleteLocalTask(task)
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                    ];
                  }),
              ],
            ),
          ),
        );
      },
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
  const _EmptyAgendaState({required this.hasSession});
  final bool hasSession;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
        child: Column(
          children: [
            const Icon(
              Icons.task_alt_rounded,
              size: 40,
              color: AppPalette.cobaltBrand,
            ),
            const SizedBox(height: 12),
            Text(
              hasSession ? '当前筛选下没有未完成待办' : '还没有待办条目',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppPalette.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasSession
                  ? '下拉可重新只读同步学习通，或点右下角「+」手动添加考试与群通知。'
                  : '可以去「工具」页连接学习通，或直接点右下角「+」手动新建 / 粘贴文字 / 离线识图导入。',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppPalette.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
