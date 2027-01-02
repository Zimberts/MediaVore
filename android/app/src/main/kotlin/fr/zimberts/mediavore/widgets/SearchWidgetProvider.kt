package fr.zimberts.mediavore.widgets

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import fr.zimberts.mediavore.R

/** "Search": a shortcut into the app's search; tapping it selects Discover. */
class SearchWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        // Payload key mirrors `HomeWidgetKind.search.key` on the Dart side.
        val section = WidgetData.load(widgetData, "search")
        for (widgetId in appWidgetIds) {
            val views =
                RemoteViews(context.packageName, R.layout.widget_search).apply {
                    setTextViewText(
                        R.id.widget_search_title,
                        section?.header ?: context.getString(R.string.widget_search_label),
                    )
                    setTextViewText(
                        R.id.widget_hint,
                        section?.description ?: context.getString(R.string.widget_search_hint),
                    )
                    setOnClickPendingIntent(
                        R.id.widget_root,
                        WidgetViews.click(context, WidgetData.tabUri("search")),
                    )
                }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
