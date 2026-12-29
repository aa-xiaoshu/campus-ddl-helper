import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/app_controller.dart';

class HiddenItemsSheet extends StatelessWidget {
  const HiddenItemsSheet({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final hiddenTasks = controller.hiddenTasks;
        final hiddenGrades = controller.hiddenGrades;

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
                    margin: const EdgeInsets.only(bottom: 8),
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
                        '已隐藏项目',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppPalette.inkPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, size: 20),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const Text(
                  '被隐藏的作业、考试或成绩不会因重新同步而再次弹出，可随时在这里恢复显示。',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppPalette.inkSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                if (hiddenTasks.isEmpty && hiddenGrades.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        '当前没有被隐藏的条目',
                        style: TextStyle(color: AppPalette.inkMuted),
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        if (hiddenTasks.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '待办与考试（${hiddenTasks.length}）',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.inkSecondary,
                              ),
                            ),
                          ),
                          ...hiddenTasks.map(
                            (t) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                t.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: AppPalette.inkPrimary,
                                ),
                              ),
                              subtitle: Text(
                                '${t.kind.label} · ${t.courseName ?? t.source.label}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppPalette.inkSecondary,
                                ),
                              ),
                              trailing: TextButton(
                                onPressed: () =>
                                    controller.setTaskHidden(t, false),
                                child: const Text('恢复展示'),
                              ),
                            ),
                          ),
                        ],
                        if (hiddenGrades.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '成绩与批阅（${hiddenGrades.length}）',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.inkSecondary,
                              ),
                            ),
                          ),
                          ...hiddenGrades.map(
                            (g) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                g.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: AppPalette.inkPrimary,
                                ),
                              ),
                              subtitle: Text(
                                '${g.courseName} · ${g.displayGrade}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppPalette.inkSecondary,
                                ),
                              ),
                              trailing: TextButton(
                                onPressed: () =>
                                    controller.setGradeHidden(g, false),
                                child: const Text('恢复展示'),
                              ),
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
    );
  }
}
