package eu.kanade.tachiyomi.ui.main

import android.content.Context
import android.content.Intent

interface LaunchReadyHost {
    var ready: Boolean
}

object AppIntents {
    const val INTENT_SEARCH = "eu.kanade.tachiyomi.SEARCH"
    const val INTENT_SEARCH_QUERY = "query"
    const val INTENT_SEARCH_FILTER = "filter"
    const val INTENT_OPEN_MEDIA = "app.yorin.OPEN_MEDIA"
    const val INTENT_MEDIA_SOURCE = "sourceId"
    const val INTENT_MEDIA_URL = "url"
    const val INTENT_MEDIA_TITLE = "title"
    const val INTENT_MEDIA_COVER = "cover"
    const val INTENT_WATCH_NEXT = "app.yorin.WATCH_NEXT"
    const val INTENT_WN_KIND = "wn_kind"
    const val INTENT_WN_ITEM_KEY = "wn_item_key"
    const val INTENT_WN_UNIT_KEY = "wn_unit_key"
    const val INTENT_WN_POSITION = "wn_position"
    const val INTENT_WN_LENGTH = "wn_length"
    const val INTENT_WN_TITLE = "wn_title"
    const val INTENT_WN_COVER = "wn_cover"
    const val INTENT_WN_UNIT_LABEL = "wn_unit_label"
    const val INTENT_WN_SOURCE_NAME = "wn_source_name"
}

fun interface AppRouterIntentFactory {
    fun routerIntent(context: Context): Intent
}
