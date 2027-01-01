package eu.kanade.tachiyomi.ui.player

import mihon.feature.media.switcher.WatchSourceKind

/** The source a stream plays from, for "Playing from AnimeUnity · CloudStream". */
object PlayingFrom {
    /**
     * The choice named [provider] (a stream's add-on or source name); any other provider is a Stremio add-on when the
     * title lists them. Null when the title doesn't switch source or the stream names none.
     */
    fun resolve(
        provider: String?,
        choices: List<SourceChoice>,
        addonLogos: Map<String, String?> = emptyMap(),
    ): SourceChoice? {
        val name = provider?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        choices.firstOrNull { it.name.equals(name, ignoreCase = true) && it.kind != WatchSourceKind.STREMIO }
            ?.let { return it }
        return choices.firstOrNull {
            it.kind == WatchSourceKind.STREMIO
        }?.let { SourceChoice(it.key, name, it.kind, addonLogos[name]) }
    }
}
