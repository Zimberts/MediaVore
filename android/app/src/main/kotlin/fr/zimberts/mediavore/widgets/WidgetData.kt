package fr.zimberts.mediavore.widgets

import android.content.SharedPreferences
import android.net.Uri
import org.json.JSONObject

/**
 * One row of a widget: everything the widgets render, pre-localized by the
 * app. `posterFile` is the absolute path of the poster file on disk (the
 * `posterFile` field of the JSON payload).
 */
data class WidgetRow(
    val tmdbId: Long,
    val type: String,
    val title: String,
    val subtitle: String,
    val date: String?,
    val progress: Float?,
    val posterFile: String?,
)

/** Pre-localized content of one widget (the `HomeWidgetSection` JSON payload). */
data class WidgetSection(
    val header: String,
    val empty: String,
    val description: String,
    val rows: List<WidgetRow>,
)

/**
 * Parses the JSON payloads `HomeWidgetSyncService` stores for the widgets
 * (`HomeWidgetKind.key` in the `home_widget` plugin preferences) and builds
 * the launch URIs the widget taps open the app with.
 *
 * The URIs must match `WidgetLaunchRoute.parse` on the Dart side:
 * `mediavore://widget/media?type=movie|tv&id=<id>&title=<urlencoded>` for a
 * row, `mediavore://widget/home|upcoming|search` for a whole widget.
 */
object WidgetData {

    /** Reads and parses the payload stored under [key]; `null` when absent or malformed. */
    fun load(prefs: SharedPreferences, key: String): WidgetSection? {
        val raw = prefs.getString(key, null) ?: return null
        return try {
            parse(JSONObject(raw))
        } catch (_: Exception) {
            null
        }
    }

    /** URI opening the detail page of [row], with its title so the page's
     *  first frame is not empty until the network fetch completes. */
    fun mediaUri(row: WidgetRow): Uri =
        Uri.Builder()
            .scheme("mediavore")
            .authority("widget")
            .appendPath("media")
            .appendQueryParameter("type", row.type)
            .appendQueryParameter("id", row.tmdbId.toString())
            .appendQueryParameter("title", row.title)
            .build()

    /** URI selecting one of the widget tabs: `home`, `upcoming` or `search`. */
    fun tabUri(route: String): Uri = Uri.parse("mediavore://widget/$route")

    private fun parse(json: JSONObject): WidgetSection {
        val items = json.optJSONArray("items")
        val rows = if (items == null) {
            emptyList()
        } else {
            buildList {
                for (i in 0 until items.length()) {
                    val row = items.optJSONObject(i) ?: continue
                    add(
                        WidgetRow(
                            tmdbId = row.optLong("tmdbId", -1L),
                            type = row.optString("type"),
                            title = row.optString("title"),
                            subtitle = row.optString("subtitle"),
                            date = row.optString("date").takeIf { row.has("date") && it.isNotEmpty() },
                            progress = if (row.has("progress") && !row.isNull("progress")) {
                                row.optDouble("progress").toFloat()
                            } else {
                                null
                            },
                            posterFile = row.optString("posterFile").takeIf { it.isNotEmpty() },
                        ),
                    )
                }
            }
        }
        return WidgetSection(
            header = json.optString("header"),
            empty = json.optString("empty"),
            description = json.optString("description"),
            rows = rows,
        )
    }
}
