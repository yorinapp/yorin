package app.yorin.flutter

import android.app.SearchManager
import android.content.Intent
import android.net.Uri

/**
 * Turns the search and settings intents of apps/android's `DeepLinkActivity` into a `<scheme>://search?q=` or
 * `<scheme>://settings` link, which app_links hands to Dart (`parseExternalLink`: `SearchLink`, `AppSettingsLink`).
 * Anything else, and a search without text, passes through unchanged.
 */
object DeepLinks {
    const val SEARCH_ACTION_GMS = "com.google.android.gms.actions.SEARCH_ACTION"
    const val SEARCH_ACTION_LEGACY = "eu.kanade.tachiyomi.SEARCH"

    /** The text to search for, or null when the intent is not a search or carries none (native's order: QUERY, then the shared text). */
    fun query(action: String?, query: String?, text: String?): String? {
        val searching = action == Intent.ACTION_SEARCH || action == Intent.ACTION_SEND ||
            action == SEARCH_ACTION_GMS || action == SEARCH_ACTION_LEGACY
        if (!searching) return null
        return (query ?: text)?.takeIf { it.isNotEmpty() }
    }

    fun link(scheme: String, action: String?, query: String?, text: String?): Uri? {
        if (action == Intent.ACTION_APPLICATION_PREFERENCES) return Uri.parse("$scheme://settings")
        val q = query(action, query, text) ?: return null
        return Uri.Builder().scheme(scheme).authority("search").appendQueryParameter("q", q).build()
    }

    fun translate(intent: Intent, scheme: String): Intent {
        val uri = link(
            scheme,
            intent.action,
            intent.getStringExtra(SearchManager.QUERY),
            intent.getStringExtra(Intent.EXTRA_TEXT),
        ) ?: return intent
        return Intent(intent).setAction(Intent.ACTION_VIEW).setData(uri)
    }
}
