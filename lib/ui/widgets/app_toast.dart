import 'dart:async';

import 'package:flutter/material.dart';

/// 统一的轻量底部提示：
/// 1. 先清掉上一条，连续操作绝不排队堆积；
/// 2. 强制定时关闭，解决华为/鸿蒙开启辅助服务时带按钮的 SnackBar 永不自动消失、遮挡底部导航的问题；
/// 3. 支持左右滑动立刻收起。
void showAppToast(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(milliseconds: 2200),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;

  messenger.clearSnackBars();
  final controller = messenger.showSnackBar(
    SnackBar(
      content: Text(
        message,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      duration: duration,
      behavior: SnackBarBehavior.floating,
      dismissDirection: DismissDirection.horizontal,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      action: (actionLabel != null && onAction != null)
          ? SnackBarAction(
              label: actionLabel,
              onPressed: onAction,
            )
          : null,
    ),
  );

  // 兜底硬定时关闭：即使系统辅助功能覆盖了 SnackBar 默认超时，也能准时收起
  Timer(duration + const Duration(milliseconds: 350), () {
    try {
      controller.close();
    } catch (_) {}
  });
}
