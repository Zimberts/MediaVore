package fr.zimberts.mediavore.widgets

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import fr.zimberts.mediavore.MainActivity
import fr.zimberts.mediavore.R
import java.io.File
import kotlin.math.min

/**
 * Builds the `RemoteViews` the widget providers push: the pending intents of
 * the launch routes and the rows of the "Up next"/"Upcoming" lists.
 *
 * Posters are decoded in-process and passed as bitmaps (`setImageViewBitmap`):
 * the launcher inflates the widget in its own process and cannot read the
 * app-private cache directory from a `file://` URI.
 */
object WidgetViews {

    /** `PendingIntent` opening the app on [uri] (a `mediavore://widget/...` route). */
    fun click(context: Context, uri: Uri): PendingIntent =
        HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, uri)

    /**
     * Mutable template of the row clicks of a list widget: a tapped row fills
     * in its detail URI and the app opens MainActivity on it. Mutable is
     * required for the fill-in mechanism to merge the URI (`PendingIntent`
     * identity stays stable without extras, so rows share one click).
     */
    fun listTemplate(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION
        }
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
        )
    }

    /** A clickable row of `widget_row.xml` for [row]; tapping opens its detail page. */
    fun row(context: Context, row: WidgetRow): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_row)
        views.setTextViewText(R.id.widget_row_title, row.title)
        views.setTextViewText(R.id.widget_row_subtitle, row.subtitle)

        val date = row.date
        if (date != null) {
            views.setTextViewText(R.id.widget_row_date, date)
            views.setViewVisibility(R.id.widget_row_date, View.VISIBLE)
        }

        val progress = row.progress
        if (progress != null) {
            views.setProgressBar(
                R.id.widget_row_progress,
                100,
                (progress.coerceIn(0f, 1f) * 100).toInt(),
                false,
            )
            views.setViewVisibility(R.id.widget_row_progress, View.VISIBLE)
        }

        val poster = row.posterFile?.let { posterOf(context, it) }
        if (poster != null) {
            views.setImageViewBitmap(R.id.widget_row_poster, poster)
            views.setContentDescription(R.id.widget_row_poster, row.title)
            views.setViewVisibility(R.id.widget_row_poster, View.VISIBLE)
        }

        // Inside a list collection a row cannot own a full PendingIntent: it
        // only fills in the detail URI, merged into the list's template by
        // the launcher (see `listTemplate` and `MediaListWidgetProvider`).
        views.setOnClickFillInIntent(
            R.id.widget_row,
            Intent().apply { data = WidgetData.mediaUri(row) },
        )
        return views
    }

    /** [path] decoded and scaled to the row's poster box, or `null` when unreadable. */
    private fun posterOf(context: Context, path: String): Bitmap? {
        val file = File(path)
        if (!file.exists()) return null
        return try {
            // Widgets push up to 10 posters in one updateAppWidget parcel,
            // which is limited (~1 MB Binder transaction): decode in RGB_565
            // and cap the target size at a 2x density, so each poster is at
            // most ~88x132 px (~23 KB). createScaledBitmap keeps the source
            // config, so the scaled bitmap stays RGB_565 too.
            val targetWidth = dp(context, POSTER_WIDTH_DP)
            val targetHeight = dp(context, POSTER_HEIGHT_DP)
            val bounds = BitmapFactory.Options().apply {
                inJustDecodeBounds = true
                inPreferredConfig = Bitmap.Config.RGB_565
            }
            BitmapFactory.decodeFile(path, bounds)
            val sampleSize = maxOf(1, bounds.outWidth / targetWidth)
            val decoded =
                BitmapFactory.decodeFile(
                    path,
                    BitmapFactory.Options().apply {
                        inSampleSize = sampleSize
                        inPreferredConfig = Bitmap.Config.RGB_565
                    },
                ) ?: return null
            if (decoded.width == targetWidth && decoded.height == targetHeight) {
                decoded
            } else {
                val scaled = Bitmap.createScaledBitmap(decoded, targetWidth, targetHeight, true)
                if (scaled !== decoded) decoded.recycle()
                scaled
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun dp(context: Context, value: Float): Int =
        (value * min(context.resources.displayMetrics.density, MAX_POSTER_DENSITY) + 0.5f).toInt()

    private const val POSTER_WIDTH_DP = 44f
    private const val POSTER_HEIGHT_DP = 66f

    /** Density the poster box is laid out at, capped to keep bitmaps small. */
    private const val MAX_POSTER_DENSITY = 2f
}
