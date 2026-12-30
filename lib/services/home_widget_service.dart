import 'package:home_widget/home_widget.dart';

import '../core/models/task_item.dart';

/// 同步最近 3 条未隐藏、未完成的紧急待办到 Android 桌面小组件。
/// 同时写入 `deadline_ms` 绝对时间戳与来源文案，让原生小组件在每次刷新/跨零点/省电唤醒时动态重算倒计时，
/// 避免仅保存静态“剩 X 小时”文本导致的倒计时停滞。
class HomeWidgetService {
  HomeWidgetService._();

  static const String androidProviderName = 'DdlHomeWidgetProvider';

  static Future<void> syncTopTasks(List<TaskItem> visiblePendingTasks) async {
    try {
      final now = DateTime.now();
      final top = visiblePendingTasks.take(3).toList();
      await HomeWidget.saveWidgetData<int>(
        'task_count',
        visiblePendingTasks.length,
      );
      for (var i = 0; i < 3; i++) {
        if (i < top.length) {
          final t = top[i];
          final prefix = t.kind == TaskKind.exam ? '[考试] ' : '';
          final sourceLabel = t.courseName ?? t.source.label;
          await HomeWidget.saveWidgetData<String>(
            'item_${i}_title',
            '$prefix${t.title}',
          );
          await HomeWidget.saveWidgetData<String>(
            'item_${i}_source',
            sourceLabel,
          );
          await HomeWidget.saveWidgetData<int>(
            'item_${i}_deadline_ms',
            t.deadline?.millisecondsSinceEpoch ?? -1,
          );
          // 保留兜底静态文案（无截止时间条目使用）
          await HomeWidget.saveWidgetData<String>(
            'item_${i}_meta',
            '$sourceLabel · ${t.countdownText(now)}',
          );
        } else {
          await HomeWidget.saveWidgetData<String>('item_${i}_title', '');
          await HomeWidget.saveWidgetData<String>('item_${i}_source', '');
          await HomeWidget.saveWidgetData<int>('item_${i}_deadline_ms', -1);
          await HomeWidget.saveWidgetData<String>('item_${i}_meta', '');
        }
      }
      await HomeWidget.updateWidget(androidName: androidProviderName);
    } catch (_) {
      // 桌面小组件在单元测试或非 Android 宿主中静默忽略
    }
  }
}
