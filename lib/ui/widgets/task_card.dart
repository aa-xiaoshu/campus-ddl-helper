import 'package:flutter/material.dart';

import '../../core/models/task_item.dart';
import '../../core/theme.dart';

class TaskCard extends StatelessWidget {
  const TaskCard({
    super.key,
    required this.task,
    required this.now,
    required this.onHide,
    required this.onTogglePin,
    required this.onToggleDone,
    this.onOpenExternal,
    this.onDeleteLocal,
  });

  final TaskItem task;
  final DateTime now;
  final VoidCallback onHide;
  final VoidCallback onTogglePin;
  final VoidCallback onToggleDone;
  final VoidCallback? onOpenExternal;
  final VoidCallback? onDeleteLocal;

  Color _accentColor() {
    if (task.status.isDone) return AppPalette.calmTeal;
    if (task.kind == TaskKind.exam) {
      final bucket = task.urgencyAt(now);
      if (bucket == UrgencyBucket.within24h || bucket == UrgencyBucket.overdue) {
        return AppPalette.urgencyRed;
      }
      return AppPalette.examViolet;
    }
    switch (task.urgencyAt(now)) {
      case UrgencyBucket.overdue:
      case UrgencyBucket.within24h:
        return AppPalette.urgencyRed;
      case UrgencyBucket.within72h:
        return AppPalette.urgencyAmber;
      case UrgencyBucket.thisWeek:
      case UrgencyBucket.noDeadline:
        return AppPalette.cobaltBrand;
    }
  }

  Color _badgeBg() {
    if (task.status.isDone) return AppPalette.calmTealSoft;
    if (task.kind == TaskKind.exam) {
      final bucket = task.urgencyAt(now);
      if (bucket == UrgencyBucket.within24h || bucket == UrgencyBucket.overdue) {
        return AppPalette.urgencyRedSoft;
      }
      return AppPalette.examVioletSoft;
    }
    switch (task.urgencyAt(now)) {
      case UrgencyBucket.overdue:
      case UrgencyBucket.within24h:
        return AppPalette.urgencyRedSoft;
      case UrgencyBucket.within72h:
        return AppPalette.urgencyAmberSoft;
      case UrgencyBucket.thisWeek:
      case UrgencyBucket.noDeadline:
        return AppPalette.cobaltSoft;
    }
  }

  String _formatDueDate(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accentColor();
    final isLocal = task.id.startsWith('local:');

    return Dismissible(
      key: ValueKey('dismiss_${task.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onHide(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: AppPalette.inkSecondary,
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.visibility_off_outlined, color: Colors.white, size: 18),
            SizedBox(width: 6),
            Text(
              '不展示此条',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
      child: Material(
        color: AppPalette.surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: task.isPinned
                ? AppPalette.cobaltBrand.withValues(alpha: 0.45)
                : AppPalette.hairline,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onOpenExternal ?? onToggleDone,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 左侧语义竖条
                Container(
                  width: 4,
                  height: 44,
                  margin: const EdgeInsets.only(top: 2, right: 12),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 第一行：类型标签 + 置顶 + 标题
                      Row(
                        children: [
                          _TagPill(
                            label: task.kind.label,
                            bg: _badgeBg(),
                            fg: accent,
                          ),
                          if (task.isPinned) ...[
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.push_pin,
                              size: 14,
                              color: AppPalette.cobaltBrand,
                            ),
                          ],
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              task.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: task.status.isDone
                                    ? AppPalette.inkMuted
                                    : AppPalette.inkPrimary,
                                decoration: task.status.isDone
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      // 第二行：课程名 + 来源 + 倒计时
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (task.courseName != null &&
                              task.courseName!.isNotEmpty)
                            Text(
                              task.courseName!,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppPalette.inkSecondary,
                              ),
                            ),
                          Text(
                            task.countdownText(now),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: accent,
                            ),
                          ),
                          if (task.deadline != null)
                            Text(
                              _formatDueDate(task.deadline!),
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppPalette.inkMuted,
                              ),
                            ),
                        ],
                      ),
                      // 考试地点与座位号行
                      if ((task.location != null && task.location!.isNotEmpty) ||
                          (task.seatNumber != null &&
                              task.seatNumber!.isNotEmpty)) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (task.location != null &&
                                task.location!.isNotEmpty)
                              _MetaChip(
                                icon: Icons.place_outlined,
                                text: task.location!,
                              ),
                            if (task.seatNumber != null &&
                                task.seatNumber!.isNotEmpty)
                              _MetaChip(
                                icon: Icons.event_seat_outlined,
                                text: '座位 ${task.seatNumber!}',
                              ),
                          ],
                        ),
                      ],
                      if (task.note != null && task.note!.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          task.note!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppPalette.inkMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                // 右侧操作菜单（精确单条控制）
                PopupMenuButton<String>(
                  icon: const Icon(
                    Icons.more_vert,
                    size: 18,
                    color: AppPalette.inkSecondary,
                  ),
                  onSelected: (action) {
                    switch (action) {
                      case 'hide':
                        onHide();
                        break;
                      case 'pin':
                        onTogglePin();
                        break;
                      case 'done':
                        onToggleDone();
                        break;
                      case 'open':
                        onOpenExternal?.call();
                        break;
                      case 'delete':
                        onDeleteLocal?.call();
                        break;
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'hide',
                      child: Row(
                        children: const [
                          Icon(Icons.visibility_off_outlined, size: 18),
                          SizedBox(width: 8),
                          Text('不展示此条'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'pin',
                      child: Row(
                        children: [
                          const Icon(Icons.push_pin_outlined, size: 18),
                          const SizedBox(width: 8),
                          Text(task.isPinned ? '取消置顶' : '置顶显示'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'done',
                      child: Row(
                        children: [
                          Icon(
                            task.status.isDone
                                ? Icons.undo
                                : Icons.check_circle_outline,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Text(task.status.isDone ? '恢复为待完成' : '标记已完成'),
                        ],
                      ),
                    ),
                    if (onOpenExternal != null)
                      const PopupMenuItem(
                        value: 'open',
                        child: Row(
                          children: [
                            Icon(Icons.open_in_new, size: 18),
                            SizedBox(width: 8),
                            Text('去官方页面查看/提交'),
                          ],
                        ),
                      ),
                    if (isLocal && onDeleteLocal != null)
                      const PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete_outline,
                                size: 18, color: AppPalette.urgencyRed),
                            SizedBox(width: 8),
                            Text('删除此条',
                                style: TextStyle(color: AppPalette.urgencyRed)),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.label, required this.bg, required this.fg});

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

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppPalette.paperCanvas,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppPalette.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: AppPalette.inkSecondary),
          const SizedBox(width: 4),
          Text(
            text,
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
