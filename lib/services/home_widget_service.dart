import 'package:home_widget/home_widget.dart';

import '../core/models/task_item.dart';

/// 同步最近 3 条未隐藏、未完成的紧急待办到 Android 桌面小组件。
class HomeWidgetService {
  HomeWidgetService._();

  static const String androidProviderName = 'DdlHomeWidgetProvider';

  static Future<void> syncTopTasks(List<TaskItem> visiblePendingTasks) async {
    try {
      final now = DateTime.now();
      final top = visiblePendingTasks.take(3).toList();
      await HomeWidget.saveWidgetData<int>('task_count', visiblePendingTasks.length);
      for (var i = 0; i < 3; i++) {
        if (i < top.length) {
          final t = top[i];
          final prefix = t.kind == TaskKind.exam ? '[考试] ' : '';
          await HomeWidget.saveWidgetData<String>('item_${i}_title', '$prefix${t.title}');
          await HomeWidget.saveWidgetData<String>(
            'item_${i}_meta',
            '${t.courseName ?? t.source.label} · ${t.countdownText(now)}',
          );
        } else {
          await HomeWidget.saveWidgetData<String>('item_${i}_title', '');
          await HomeWidget.saveWidgetData<String>('item_${i}_meta', '');
        }
      }
      await HomeWidget.updateWidget(androidName: androidProviderName);
    } catch (_) {
      // 桌面小组件在单元测试或非 Android 宿主中静默忽略
    }
  }
}
