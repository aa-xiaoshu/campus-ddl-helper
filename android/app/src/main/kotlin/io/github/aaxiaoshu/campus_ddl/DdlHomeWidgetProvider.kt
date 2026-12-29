package io.github.aaxiaoshu.campus_ddl

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

class DdlHomeWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        val count = widgetData.getInt("task_count", 0)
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
                val meta = widgetData.getString("item_${i}_meta", "") ?: ""
                if (title.isNotEmpty()) {
                    hasAny = true
                    views.setViewVisibility(rowIds[i], View.VISIBLE)
                    views.setTextViewText(titleIds[i], title)
                    views.setTextViewText(metaIds[i], meta)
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
}
