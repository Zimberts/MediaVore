package fr.zimberts.mediavore.widgets

import fr.zimberts.mediavore.R

/** "Upcoming": the dated releases, each row opening its detail page. */
class UpcomingWidgetProvider :
    MediaListWidgetProvider(
        kind = "upcoming",
        layoutRes = R.layout.widget_upcoming,
        fallbackHeader = R.string.widget_upcoming_label,
        fallbackEmpty = R.string.widget_no_data,
        headerTab = "upcoming",
    )
