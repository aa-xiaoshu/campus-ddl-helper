import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../../services/local_reminder_service.dart';
import '../widgets/app_toast.dart';

/// 本地定时提醒设置与华为/安卓提醒自检页：
/// - 支持提前 3 天 / 24 小时 / 2 小时 / 30 分钟及自定义提前量；
/// - 实时检查通知权限、精准闹钟权限、省电/后台保护状态，支持 5 秒真机测试提醒。
class ReminderSettingsPage extends StatefulWidget {
  const ReminderSettingsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<ReminderSettingsPage> createState() => _ReminderSettingsPageState();
}

class _ReminderSettingsPageState extends State<ReminderSettingsPage>
    with WidgetsBindingObserver {
  ReminderSelfCheckStatus _status = ReminderSelfCheckStatus.fallback;
  bool _loadingStatus = true;
  late final TextEditingController _customMinCtrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final custom = widget.controller.reminderConfig.customLeadMinutes;
    _customMinCtrl =
        TextEditingController(text: custom != null ? '$custom' : '');
    _refreshStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _customMinCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统设置页返回 App 后自动复检三项权限状态
    if (state == AppLifecycleState.resumed) {
      _refreshStatus();
    }
  }

  Future<void> _refreshStatus() async {
    setState(() => _loadingStatus = true);
    final s = await LocalReminderService.getSelfCheckStatus();
    if (!mounted) return;
    setState(() {
      _status = s;
      _loadingStatus = false;
    });
  }

  Future<void> _updateConfig(ReminderConfig next) async {
    await widget.controller.updateReminderConfig(next);
    await _refreshStatus();
  }

  Future<void> _saveCustomLead() async {
    final raw = _customMinCtrl.text.trim();
    if (raw.isEmpty) {
      await _updateConfig(
        widget.controller.reminderConfig.copyWith(clearCustomLead: true),
      );
      if (mounted) showAppToast(context, '已清除自定义提醒时间');
      return;
    }
    final mins = int.tryParse(raw);
    if (mins == null || mins < 5 || mins > 10080) {
      showAppToast(context, '请输入 5 ~ 10080 之间的整数分钟（例如 360 表示提前 6 小时）');
      return;
    }
    await _updateConfig(
      widget.controller.reminderConfig.copyWith(customLeadMinutes: mins),
    );
    if (mounted) {
      showAppToast(
        context,
        '已添加提前 ${LocalReminderService.formatLeadLabel(Duration(minutes: mins))} 提醒',
      );
    }
  }

  Future<void> _sendTestReminder() async {
    if (!_status.notificationsEnabled) {
      final granted =
          await LocalReminderService.requestNotificationPermission();
      await _refreshStatus();
      if (!granted) {
        if (!mounted) return;
        showAppToast(context, '请先允许通知权限，再发送测试提醒');
        await LocalReminderService.openNotificationSettings();
        return;
      }
    }
    final ok = await LocalReminderService.scheduleTestReminder(delaySeconds: 5);
    if (!mounted) return;
    showAppToast(
      context,
      ok
          ? '已预约 5 秒后的测试提醒，现在可切回桌面或锁屏观察是否弹窗响铃'
          : '测试提醒调度失败，请检查系统通知与闹钟权限',
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final cfg = widget.controller.reminderConfig;
        return Scaffold(
          appBar: AppBar(
            title: const Text('定时提醒与自检'),
            actions: [
              IconButton(
                tooltip: '重新检测',
                onPressed: _refreshStatus,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
            children: [
              // 1. 本地定时提醒开关与提前量
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text(
                        '开启本地定时提醒',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        cfg.enabled
                            ? '当前已预约 ${_status.scheduledCount} 条未来提醒（重启手机自动恢复）'
                            : '关闭后不再主动推送本地通知',
                      ),
                      value: cfg.enabled,
                      onChanged: (v) => _updateConfig(cfg.copyWith(enabled: v)),
                    ),
                    if (cfg.enabled) ...[
                      const Divider(),
                      CheckboxListTile(
                        dense: true,
                        title: const Text('截止 / 开考前 3 天'),
                        value: cfg.lead3Days,
                        onChanged: (v) =>
                            _updateConfig(cfg.copyWith(lead3Days: v ?? false)),
                      ),
                      CheckboxListTile(
                        dense: true,
                        title: const Text('截止 / 开考前 24 小时'),
                        value: cfg.lead24Hours,
                        onChanged: (v) => _updateConfig(
                            cfg.copyWith(lead24Hours: v ?? false)),
                      ),
                      CheckboxListTile(
                        dense: true,
                        title: const Text('截止 / 开考前 2 小时'),
                        value: cfg.lead2Hours,
                        onChanged: (v) =>
                            _updateConfig(cfg.copyWith(lead2Hours: v ?? false)),
                      ),
                      CheckboxListTile(
                        dense: true,
                        title: const Text('截止 / 开考前 30 分钟'),
                        value: cfg.lead30Minutes,
                        onChanged: (v) => _updateConfig(
                            cfg.copyWith(lead30Minutes: v ?? false)),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _customMinCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: '自定义提前分钟（可选）',
                                  hintText: '如 360 = 提前 6 小时',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.tonal(
                              onPressed: _saveCustomLead,
                              child: const Text('保存'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: AppPalette.paperCanvas,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppPalette.hairline),
                ),
                child: const Text(
                  '提示：如果此前已把 .ics 导入系统日历，本机提醒和系统日历都会各响一次，可按需关闭其中一边避免重复提醒。',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppPalette.inkSecondary,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // 2. 提醒自检（防华为 / 安卓杀后台漏提醒）
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '提醒通道自检（防系统省电杀后台）',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppPalette.inkSecondary,
                        ),
                      ),
                    ),
                    if (_loadingStatus)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
              ),
              Card(
                child: Column(
                  children: [
                    _SelfCheckTile(
                      title: '系统通知权限',
                      ok: _status.notificationsEnabled,
                      okText: '已允许弹出通知与横幅',
                      failText: '未开启，手机将收不到任何截止提醒',
                      actionLabel: '去开启',
                      onAction: () async {
                        final granted = await LocalReminderService
                            .requestNotificationPermission();
                        await _refreshStatus();
                        if (!granted) {
                          await LocalReminderService.openNotificationSettings();
                        }
                      },
                    ),
                    const Divider(),
                    _SelfCheckTile(
                      title: '精准闹钟权限',
                      ok: _status.exactAlarmAllowed,
                      okText: '已授权，可按分钟准时触发',
                      failText: '未授权，系统省电时可能延迟数十分钟提醒',
                      actionLabel: '去授权',
                      onAction: LocalReminderService.openExactAlarmSettings,
                    ),
                    const Divider(),
                    _SelfCheckTile(
                      title: '后台防清理 / 忽略电池优化',
                      ok: _status.ignoringBatteryOptimizations,
                      okText: '已放行电池优化',
                      failText: '华为/安卓省电模式可能冻结后台定时任务，建议设为不允许优化',
                      actionLabel: '去设置',
                      onAction: LocalReminderService.openBatterySettings,
                    ),
                    if (_status.isHuaweiOrHonor ||
                        _status.manufacturer.isEmpty) ...[
                      const Divider(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '华为 / 鸿蒙手机额外建议',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              '打开「应用详情 → 耗电管理 / 应用启动管理」，关闭「自动管理」，勾选「允许自启动」和「允许后台活动」，锁屏后也能稳稳响铃。',
                              style: TextStyle(
                                fontSize: 12.2,
                                color: AppPalette.inkSecondary,
                                height: 1.45,
                              ),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed:
                                  LocalReminderService.openAppDetailsSettings,
                              icon: const Icon(Icons.settings_applications,
                                  size: 17),
                              label: const Text('打开本应用系统详情页'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _sendTestReminder,
                          icon: const Icon(
                            Icons.notifications_active_outlined,
                            size: 18,
                          ),
                          label: const Text('发送一条 5 秒测试提醒（实测弹窗响铃）'),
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

class _SelfCheckTile extends StatelessWidget {
  const _SelfCheckTile({
    required this.title,
    required this.ok,
    required this.okText,
    required this.failText,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final bool ok;
  final String okText;
  final String failText;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(
        ok ? Icons.check_circle : Icons.warning_amber_rounded,
        color: ok ? AppPalette.calmTeal : AppPalette.urgencyAmber,
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        ok ? okText : failText,
        style: TextStyle(
          fontSize: 12.2,
          color: ok ? AppPalette.inkSecondary : AppPalette.urgencyAmber,
        ),
      ),
      trailing: ok
          ? const Text(
              '正常',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppPalette.calmTeal,
              ),
            )
          : FilledButton.tonal(
              onPressed: onAction,
              child: Text(actionLabel),
            ),
    );
  }
}
