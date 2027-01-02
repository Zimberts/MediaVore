package fr.zimberts.mediavore.widgets

import fr.zimberts.mediavore.R

/** "Up next": the series in progress, each row opening its detail page. */
class UpNextWidgetProvider :
    MediaListWidgetProvider(
        kind = "up_next",
        layoutRes = R.layout.widget_up_next,
        fallbackHeader = R.string.widget_up_next_label,
        fallbackEmpty = R.string.widget_no_data,
        headerTab = "home",
    )
