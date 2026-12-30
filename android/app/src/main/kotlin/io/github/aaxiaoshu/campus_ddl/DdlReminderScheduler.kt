package io.github.aaxiaoshu.campus_ddl

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationManagerCompat
import org.json.JSONArray
import org.json.JSONObject

object DdlReminderScheduler {
    private const val PREFS_NAME = "campus_ddl_reminders_prefs"
    private const val KEY_SCHEDULED_JSON = "scheduled_reminders_v1"
    private const val TEST_REMINDER_ID = 999901

    fun syncReminders(context: Context, items: List<Map<String, Any?>>): Int {
        DdlAlarmReceiver.ensureChannel(context)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

        // 先取消上一次注册的全部旧闹钟，避免已完成或改期任务误报
        cancelSavedReminders(context, prefs.getString(KEY_SCHEDULED_JSON, null))

        val nowMs = System.currentTimeMillis()
        val savedArray = JSONArray()
        var scheduledCount = 0

        for (item in items) {
            val id = (item["id"] as? Number)?.toInt() ?: continue
            val triggerAtMs = (item["triggerAtMs"] as? Number)?.toLong() ?: continue
            val title = item["title"]?.toString() ?: continue
            val body = item["body"]?.toString() ?: ""

            if (triggerAtMs <= nowMs + 5000L) continue

            scheduleSingleAlarm(context, id, triggerAtMs, title, body)
            savedArray.put(
                JSONObject().apply {
                    put("id", id)
                    put("triggerAtMs", triggerAtMs)
                    put("title", title)
                    put("body", body)
                }
            )
            scheduledCount++
        }

        prefs.edit().putString(KEY_SCHEDULED_JSON, savedArray.toString()).apply()
        return scheduledCount
    }

    fun rescheduleSavedReminders(context: Context) {
        DdlAlarmReceiver.ensureChannel(context)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_SCHEDULED_JSON, null) ?: return
        val nowMs = System.currentTimeMillis()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val id = obj.optInt("id", -1)
                val triggerAtMs = obj.optLong("triggerAtMs", -1L)
                val title = obj.optString("title", "")
                val body = obj.optString("body", "")
                if (id > 0 && triggerAtMs > nowMs + 5000L && title.isNotEmpty()) {
                    scheduleSingleAlarm(context, id, triggerAtMs, title, body)
                }
            }
        } catch (_: Exception) {
        }
    }

    fun scheduleTestReminder(context: Context, delaySeconds: Int = 5) {
        DdlAlarmReceiver.ensureChannel(context)
        val triggerAtMs = System.currentTimeMillis() + delaySeconds.coerceIn(2, 60) * 1000L
        scheduleSingleAlarm(
            context = context,
            id = TEST_REMINDER_ID,
            triggerAtMs = triggerAtMs,
            title = "测试提醒 · 高校 DDL 助手",
            body = "收到这条通知说明本机定时提醒通路正常，考前与作业截止前都能准时叫你。"
        )
    }

    fun getSelfCheckStatus(context: Context): Map<String, Any> {
        val notificationsEnabled = NotificationManagerCompat.from(context).areNotificationsEnabled()
        val alarmMgr = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val exactAlarmAllowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            alarmMgr.canScheduleExactAlarms()
        } else {
            true
        }
        val powerMgr = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        val ignoringBattery = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            powerMgr.isIgnoringBatteryOptimizations(context.packageName)
        } else {
            true
        }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_SCHEDULED_JSON, null)
        var scheduledCount = 0
        if (!raw.isNullOrBlank()) {
            try {
                val arr = JSONArray(raw)
                val nowMs = System.currentTimeMillis()
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    if (obj.optLong("triggerAtMs", -1L) > nowMs) {
                        scheduledCount++
                    }
                }
            } catch (_: Exception) {
            }
        }

        return mapOf(
            "notificationsEnabled" to notificationsEnabled,
            "exactAlarmAllowed" to exactAlarmAllowed,
            "ignoringBatteryOptimizations" to ignoringBattery,
            "scheduledCount" to scheduledCount,
            "manufacturer" to (Build.MANUFACTURER ?: ""),
            "sdkInt" to Build.VERSION.SDK_INT
        )
    }

    private fun cancelSavedReminders(context: Context, rawJson: String?) {
        if (rawJson.isNullOrBlank()) return
        val alarmMgr = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        try {
            val arr = JSONArray(rawJson)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val id = obj.optInt("id", -1)
                if (id <= 0) continue
                val intent = Intent(context, DdlAlarmReceiver::class.java)
                val pi = PendingIntent.getBroadcast(
                    context,
                    id,
                    intent,
                    PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
                )
                if (pi != null) {
                    alarmMgr.cancel(pi)
                    pi.cancel()
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun scheduleSingleAlarm(
        context: Context,
        id: Int,
        triggerAtMs: Long,
        title: String,
        body: String
    ) {
        val alarmMgr = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, DdlAlarmReceiver::class.java).apply {
            putExtra("id", id)
            putExtra("title", title)
            putExtra("body", body)
        }
        val pi = PendingIntent.getBroadcast(
            context,
            id,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val canExact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            alarmMgr.canScheduleExactAlarms()
        } else {
            true
        }

        try {
            if (canExact && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmMgr.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmMgr.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            } else {
                alarmMgr.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            }
        } catch (_: SecurityException) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmMgr.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            } else {
                alarmMgr.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            }
        }
    }
}
