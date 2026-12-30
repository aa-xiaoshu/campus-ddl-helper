import 'package:flutter/services.dart';

import '../core/models/task_item.dart';

class ReminderConfig {
  const ReminderConfig({
    this.enabled = false,
    this.lead3Days = true,
    this.lead24Hours = true,
    this.lead2Hours = true,
    this.lead30Minutes = true,
    this.customLeadMinutes,
  });

  final bool enabled;
  final bool lead3Days;
  final bool lead24Hours;
  final bool lead2Hours;
  final bool lead30Minutes;

  /// 用户自定义提前分钟数（如 360 表示提前 6 小时；null 或 <= 0 表示未启用）
  final int? customLeadMinutes;

  List<Duration> activeLeads() {
    if (!enabled) return const [];
    final leads = <Duration>[
      if (lead3Days) const Duration(days: 3),
      if (lead24Hours) const Duration(hours: 24),
      if (lead2Hours) const Duration(hours: 2),
      if (lead30Minutes) const Duration(minutes: 30),
      if (customLeadMinutes != null && customLeadMinutes! > 0)
        Duration(minutes: customLeadMinutes!),
    ];
    // 去重并按提前量从大到小排序
    final unique = <int, Duration>{};
    for (final d in leads) {
      unique[d.inMinutes] = d;
    }
    final list = unique.values.toList()
      ..sort((a, b) => b.inMinutes.compareTo(a.inMinutes));
    return list;
  }

  ReminderConfig copyWith({
    bool? enabled,
    bool? lead3Days,
    bool? lead24Hours,
    bool? lead2Hours,
    bool? lead30Minutes,
    int? customLeadMinutes,
    bool clearCustomLead = false,
  }) {
    return ReminderConfig(
      enabled: enabled ?? this.enabled,
      lead3Days: lead3Days ?? this.lead3Days,
      lead24Hours: lead24Hours ?? this.lead24Hours,
      lead2Hours: lead2Hours ?? this.lead2Hours,
      lead30Minutes: lead30Minutes ?? this.lead30Minutes,
      customLeadMinutes: clearCustomLead
          ? null
          : (customLeadMinutes ?? this.customLeadMinutes),
    );
  }

  static ReminderConfig fromPrefs(Map<String, String> prefs) {
    final customRaw = int.tryParse(prefs['reminder_custom_min'] ?? '');
    return ReminderConfig(
      enabled: prefs['reminder_enabled'] == '1',
      lead3Days: prefs['reminder_lead_3d'] != '0',
      lead24Hours: prefs['reminder_lead_24h'] != '0',
      lead2Hours: prefs['reminder_lead_2h'] != '0',
      lead30Minutes: prefs['reminder_lead_30m'] != '0',
      customLeadMinutes: (customRaw != null && customRaw > 0) ? customRaw : null,
    );
  }

  Map<String, String> toPrefs() => {
        'reminder_enabled': enabled ? '1' : '0',
        'reminder_lead_3d': lead3Days ? '1' : '0',
        'reminder_lead_24h': lead24Hours ? '1' : '0',
        'reminder_lead_2h': lead2Hours ? '1' : '0',
        'reminder_lead_30m': lead30Minutes ? '1' : '0',
        'reminder_custom_min':
            customLeadMinutes != null && customLeadMinutes! > 0
                ? '$customLeadMinutes'
                : '',
      };
}

class ReminderTriggerItem {
  const ReminderTriggerItem({
    required this.id,
    required this.triggerAt,
    required this.title,
    required this.body,
  });

  final int id;
  final DateTime triggerAt;
  final String title;
  final String body;

  Map<String, Object?> toChannelMap() => {
        'id': id,
        'triggerAtMs': triggerAt.millisecondsSinceEpoch,
        'title': title,
        'body': body,
      };
}

class ReminderSelfCheckStatus {
  const ReminderSelfCheckStatus({
    required this.notificationsEnabled,
    required this.exactAlarmAllowed,
    required this.ignoringBatteryOptimizations,
    required this.scheduledCount,
    required this.manufacturer,
    required this.sdkInt,
  });

  final bool notificationsEnabled;
  final bool exactAlarmAllowed;
  final bool ignoringBatteryOptimizations;
  final int scheduledCount;
  final String manufacturer;
  final int sdkInt;

  bool get isHuaweiOrHonor {
    final m = manufacturer.toLowerCase();
    return m.contains('huawei') || m.contains('honor');
  }

  bool get allGreen =>
      notificationsEnabled && exactAlarmAllowed && ignoringBatteryOptimizations;

  static const fallback = ReminderSelfCheckStatus(
    notificationsEnabled: true,
    exactAlarmAllowed: true,
    ignoringBatteryOptimizations: false,
    scheduledCount: 0,
    manufacturer: '',
    sdkInt: 0,
  );
}

/// 本地定时截止提醒服务（原生 Android AlarmManager + 开机自恢复，零第三方插件依赖）。
class LocalReminderService {
  LocalReminderService._();

  static const MethodChannel _channel =
      MethodChannel('io.github.aaxiaoshu.campus_ddl/reminders');

  /// 纯 Dart 计算所有未来应触发的提醒清单（按时间升序，最多保留 48 条避免触发系统闹钟上限）
  static List<ReminderTriggerItem> buildUpcomingTriggers({
    required List<TaskItem> visiblePendingTasks,
    required ReminderConfig config,
    required DateTime now,
    int maxTriggers = 48,
  }) {
    final leads = config.activeLeads();
    if (leads.isEmpty) return const [];

    final triggers = <ReminderTriggerItem>[];
    for (final task in visiblePendingTasks) {
      if (task.isHidden || task.status.isDone || task.deadline == null) {
        continue;
      }
      final due = task.deadline!;
      if (!due.isAfter(now)) continue;

      final anchor = task.kind == TaskKind.exam ? '开考' : '截止';
      final prefix = task.kind == TaskKind.exam ? '【考试】' : '【DDL】';
      final coursePart =
          (task.courseName != null && task.courseName!.isNotEmpty)
              ? '${task.courseName} · '
              : '';
      final locPart = (task.location != null && task.location!.isNotEmpty)
          ? ' · ${task.location}${task.seatNumber != null && task.seatNumber!.isNotEmpty ? '（座${task.seatNumber}）' : ''}'
          : '';
      String two(int n) => n.toString().padLeft(2, '0');
      final dueClock = '${due.month}月${due.day}日 ${two(due.hour)}:${two(due.minute)}';

      for (final lead in leads) {
        final fireAt = due.subtract(lead);
        if (!fireAt.isAfter(now.add(const Duration(seconds: 5)))) continue;

        final leadLabel = formatLeadLabel(lead);
        final stableId =
            ('${task.id}:${lead.inMinutes}'.hashCode & 0x7FFFFFFF) % 800000 +
                1000;
        triggers.add(
          ReminderTriggerItem(
            id: stableId,
            triggerAt: fireAt,
            title: '$prefix距$anchor还有 $leadLabel：${task.title}',
            body: '$coursePart$dueClock $anchor$locPart',
          ),
        );
      }
    }

    triggers.sort((a, b) => a.triggerAt.compareTo(b.triggerAt));
    if (triggers.length > maxTriggers) {
      return triggers.sublist(0, maxTriggers);
    }
    return triggers;
  }

  static String formatLeadLabel(Duration lead) {
    final mins = lead.inMinutes;
    if (mins % 1440 == 0) return '${mins ~/ 1440} 天';
    if (mins % 60 == 0) return '${mins ~/ 60} 小时';
    if (mins > 60) return '${mins ~/ 60} 小时 ${mins % 60} 分钟';
    return '$mins 分钟';
  }

  static Future<int> syncReminders({
    required List<TaskItem> visiblePendingTasks,
    required ReminderConfig config,
  }) async {
    try {
      final triggers = buildUpcomingTriggers(
        visiblePendingTasks: visiblePendingTasks,
        config: config,
        now: DateTime.now(),
      );
      final count = await _channel.invokeMethod<int>('syncReminders', {
        'items': triggers.map((e) => e.toChannelMap()).toList(),
      });
      return count ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<bool> scheduleTestReminder({int delaySeconds = 5}) async {
    try {
      final ok = await _channel.invokeMethod<bool>('scheduleTestReminder', {
        'delaySeconds': delaySeconds,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<ReminderSelfCheckStatus> getSelfCheckStatus() async {
    try {
      final map =
          await _channel.invokeMapMethod<Object?, Object?>('getStatus');
      if (map == null) return ReminderSelfCheckStatus.fallback;
      return ReminderSelfCheckStatus(
        notificationsEnabled: map['notificationsEnabled'] == true,
        exactAlarmAllowed: map['exactAlarmAllowed'] == true,
        ignoringBatteryOptimizations:
            map['ignoringBatteryOptimizations'] == true,
        scheduledCount: (map['scheduledCount'] as num?)?.toInt() ?? 0,
        manufacturer: map['manufacturer']?.toString() ?? '',
        sdkInt: (map['sdkInt'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return ReminderSelfCheckStatus.fallback;
    }
  }

  static Future<bool> requestNotificationPermission() async {
    try {
      return (await _channel
              .invokeMethod<bool>('requestNotificationPermission')) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openNotificationSettings() async {
    try {
      await _channel.invokeMethod<void>('openNotificationSettings');
    } catch (_) {}
  }

  static Future<void> openExactAlarmSettings() async {
    try {
      await _channel.invokeMethod<void>('openExactAlarmSettings');
    } catch (_) {}
  }

  static Future<void> openBatterySettings() async {
    try {
      await _channel.invokeMethod<void>('openBatterySettings');
    } catch (_) {}
  }

  static Future<void> openAppDetailsSettings() async {
    try {
      await _channel.invokeMethod<void>('openAppDetailsSettings');
    } catch (_) {}
  }
}
