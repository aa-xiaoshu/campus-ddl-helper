package io.github.aaxiaoshu.campus_ddl

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class DdlHomeWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        val count = widgetData.getInt("task_count", 0)
        val nowMs = System.currentTimeMillis()
        val dateFmt = SimpleDateFormat("M月d日 HH:mm", Locale.CHINA)

        val launchIntent = Intent(context, MainActivity::class.java)
        val pendingIntent = PendingIntent.getActivity(
            context,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.ddl_home_widget)
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)
            views.setTextViewText(R.id.widget_header_count, "待办 $count 项")

            val titleIds = intArrayOf(R.id.item_0_title, R.id.item_1_title, R.id.item_2_title)
            val metaIds = intArrayOf(R.id.item_0_meta, R.id.item_1_meta, R.id.item_2_meta)
            val rowIds = intArrayOf(R.id.row_0, R.id.row_1, R.id.row_2)

            var hasAny = false
            for (i in 0..2) {
                val title = widgetData.getString("item_${i}_title", "") ?: ""
                val fallbackMeta = widgetData.getString("item_${i}_meta", "") ?: ""
                val source = widgetData.getString("item_${i}_source", "") ?: ""
                val deadlineMs = readDeadlineMs(widgetData, "item_${i}_deadline_ms")

                if (title.isNotEmpty()) {
                    hasAny = true
                    views.setViewVisibility(rowIds[i], View.VISIBLE)
                    views.setTextViewText(titleIds[i], title)
                    val dynamicMeta = if (deadlineMs > 0L) {
                        val absTime = dateFmt.format(Date(deadlineMs))
                        val rel = formatRemaining(deadlineMs - nowMs)
                        if (source.isNotEmpty()) "$source · $absTime · $rel" else "$absTime · $rel"
                    } else {
                        fallbackMeta
                    }
                    views.setTextViewText(metaIds[i], dynamicMeta)
                } else {
                    views.setViewVisibility(rowIds[i], View.GONE)
                }
            }

            views.setViewVisibility(
                R.id.widget_empty,
                if (hasAny) View.GONE else View.VISIBLE
            )
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    private fun readDeadlineMs(prefs: SharedPreferences, key: String): Long {
        return try {
            prefs.getLong(key, -1L)
        } catch (_: ClassCastException) {
            try {
                prefs.getInt(key, -1).toLong()
            } catch (_: Exception) {
                -1L
            }
        }
    }

    private fun formatRemaining(diffMs: Long): String {
        val totalMinutes = diffMs / 60000L
        if (totalMinutes < 0) {
            val agoMin = -totalMinutes
            return when {
                agoMin >= 1440 -> "已逾期${agoMin / 1440}天"
                agoMin >= 60 -> "已逾期${agoMin / 60}小时"
                else -> "已逾期"
            }
        }
        return when {
            totalMinutes >= 1440 -> {
                val days = totalMinutes / 1440
                val hours = (totalMinutes % 1440) / 60
                if (hours > 0) "剩${days}天${hours}h" else "剩${days}天"
            }
            totalMinutes >= 60 -> {
                val hours = totalMinutes / 60
                val mins = totalMinutes % 60
                if (mins > 0) "剩${hours}h${mins}m" else "剩${hours}小时"
            }
            else -> "剩${totalMinutes.coerceAtLeast(1)}分钟"
        }
    }
}
