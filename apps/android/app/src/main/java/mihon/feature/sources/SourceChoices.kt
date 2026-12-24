package mihon.feature.sources

import shiori.domain.media.model.MediaSources

/**
 * Pin and Hide from Browse for every source kind. All kinds share the manga stores (`pinned_catalogues`,
 * `hidden_catalogues`), keyed by the decimal source id, which is also what the Setup `source` row carries.
 */
object SourceChoices {

    /** A Stremio or CloudStream add-on has no source id of its own: this one is made from its key, on this device. */
    fun addonId(key: String): Long = MediaSources.sourceId("addon|$key")

    fun pinned(pinned: Set<String>, ids: Collection<Long>, on: Boolean): Set<String> =
        if (on) pinned + ids.map(Long::toString) else pinned - ids.map(Long::toString).toSet()

    /** Hidden from Browse when [hide], shown again otherwise. */
    fun hidden(hidden: Set<String>, ids: Collection<Long>, hide: Boolean): Set<String> =
        if (hide) hidden + ids.map(Long::toString) else hidden - ids.map(Long::toString).toSet()

    /** One id pinned or unpinned: the long-press menu's Pin / Unpin. */
    fun togglePinned(pinned: Set<String>, id: Long): Set<String> = pinned(pinned, listOf(id), id.toString() !in pinned)

    fun toggleHidden(hidden: Set<String>, id: Long): Set<String> = hidden(hidden, listOf(id), id.toString() !in hidden)

    /** The shared hidden set after taking in the novels' old own set (`pref_novels_hidden_sources`). */
    fun withLegacyNovelHidden(hidden: Set<String>, legacy: Set<String>): Set<String> = hidden + legacy

    /** The Setup `source` row's `kind`: `manga`, `media` or `novel`, null when the id is none of this device's. */
    fun kindOf(id: String, manga: Set<String>, media: Set<String>, novel: Set<String>): String? = when (id) {
        in manga -> "manga"
        in media -> "media"
        in novel -> "novel"
        else -> null
    }
}
