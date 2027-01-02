package fr.zimberts.mediavore.widgets

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import androidx.annotation.LayoutRes
import androidx.annotation.StringRes
import androidx.core.widget.RemoteViewsCompat
import es.antonborri.home_widget.HomeWidgetProvider
import fr.zimberts.mediavore.R

/**
 * Base of the list widgets ("Up next", "Upcoming"): a header opening the
 * matching tab, then a scrolling `ListView` of rows opening their detail
 * pages, or the pre-localized empty text. The content comes from the JSON
 * payload the service stored under [kind], with a graceful fallback before
 * the first sync.
 *
 * The rows go through [RemoteViewsCompat.setRemoteAdapter] (all of them, the
 * payload already caps at 10), so the widget scrolls instead of fitting a
 * fixed number of rows. The empty `TextView` is the list's empty view; the
 * header keeps a plain click.
 */
abstract class MediaListWidgetProvider(
    private val kind: String,
    @LayoutRes private val layoutRes: Int,
    @StringRes private val fallbackHeader: Int,
    @StringRes private val fallbackEmpty: Int,
    private val headerTab: String,
) : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val section = WidgetData.load(widgetData, kind)
        for (widgetId in appWidgetIds) {
            // The RemoteViews are built per id: setRemoteAdapter needs it.
            appWidgetManager.updateAppWidget(widgetId, views(context, widgetId, section))
        }
    }

    private fun views(
        context: Context,
        appWidgetId: Int,
        section: WidgetSection?,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, layoutRes)
        views.setTextViewText(
            R.id.widget_header,
            section?.header ?: context.getString(fallbackHeader),
        )
        views.setOnClickPendingIntent(
            R.id.widget_header,
            WidgetViews.click(context, WidgetData.tabUri(headerTab)),
        )
        views.setEmptyView(R.id.widget_list, R.id.widget_empty)

        val rows = section?.rows.orEmpty()
        // Always set the text and an adapter, even an empty one: a list that
        // emptied must drop its previous rows, and the launcher then shows
        // the empty view.
        views.setTextViewText(
            R.id.widget_empty,
            section?.empty ?: context.getString(fallbackEmpty),
        )

        // Tapping a row opens MainActivity on the row's detail URI: the list
        // carries a mutable template, each row fills in its data URI.
        views.setPendingIntentTemplate(
            R.id.widget_list,
            WidgetViews.listTemplate(context),
        )
        val items = RemoteViewsCompat.RemoteCollectionItems.Builder()
            .setHasStableIds(true)
            .setViewTypeCount(1)
        // The stable id must be unique per row: two rows of the same TMDB
        // title (a movie and a series sharing an id, or two releases of a
        // series) would collide otherwise. The row index is stable for a
        // given payload and unique across it.
        rows.forEachIndexed { index, row ->
            items.addItem(index.toLong(), WidgetViews.row(context, row))
        }
        RemoteViewsCompat.setRemoteAdapter(
            context,
            views,
            appWidgetId,
            R.id.widget_list,
            items.build(),
        )
        return views
    }
}
