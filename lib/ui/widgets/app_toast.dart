import 'dart:async';

import 'package:flutter/material.dart';

/// 统一的轻量底部提示：
/// 1. 先清掉上一条，连续操作绝不排队堆积；
/// 2. 强制定时关闭（与内容组件生命周期绑定，自动清理计时器），解决华为/鸿蒙开启辅助服务时
///    带按钮的 SnackBar 永不自动消失、遮挡底部导航的问题；
/// 3. 支持左右滑动立刻收起，并支持高对比度右侧操作按钮（如「撤销」）。
void showAppToast(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration? duration,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;

  final hasAction =
      actionLabel != null && actionLabel.isNotEmpty && onAction != null;
  final effectiveDuration = duration ??
      (hasAction
          ? const Duration(milliseconds: 3500)
          : const Duration(milliseconds: 2200));

  messenger.clearSnackBars();

  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? controller;
  void closeNow() {
    try {
      controller?.close();
    } catch (_) {}
  }

  controller = messenger.showSnackBar(
    SnackBar(
      content: _ToastContent(
        message: message,
        actionLabel: hasAction ? actionLabel : null,
        onAction: hasAction ? onAction : null,
        autoDismissAfter: effectiveDuration + const Duration(milliseconds: 350),
        onDismiss: closeNow,
      ),
      duration: effectiveDuration,
      behavior: SnackBarBehavior.floating,
      dismissDirection: DismissDirection.horizontal,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: hasAction
          ? const EdgeInsets.fromLTRB(16, 10, 8, 10)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
    ),
  );
}

class _ToastContent extends StatefulWidget {
  const _ToastContent({
    required this.message,
    required this.autoDismissAfter,
    required this.onDismiss,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final Duration autoDismissAfter;
  final VoidCallback onDismiss;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  State<_ToastContent> createState() => _ToastContentState();
}

class _ToastContentState extends State<_ToastContent> {
  Timer? _fallbackTimer;
  bool _acted = false;

  @override
  void initState() {
    super.initState();
    // 兜底硬定时关闭：即使系统辅助功能覆盖了 SnackBar 默认超时，也能准时收起；
    // 组件销毁时自动 cancel，避免测试或页面卸载后遗留挂起 Timer。
    _fallbackTimer = Timer(widget.autoDismissAfter, widget.onDismiss);
  }

  @override
  void dispose() {
    _fallbackTimer?.cancel();
    super.dispose();
  }

  void _handleActionTap() {
    if (_acted) return;
    _acted = true;
    _fallbackTimer?.cancel();
    widget.onDismiss();
    widget.onAction?.call();
  }

  @override
  Widget build(BuildContext context) {
    final actionLabel = widget.actionLabel;
    final hasAction = actionLabel != null && widget.onAction != null;

    if (!hasAction) {
      return Text(
        widget.message,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }

    return Row(
      children: [
        Expanded(
          child: Text(
            widget.message,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Material(
          type: MaterialType.transparency,
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF93C5FD),
              backgroundColor: Colors.white.withValues(alpha: 0.14),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: _handleActionTap,
            child: Text(
              actionLabel,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
