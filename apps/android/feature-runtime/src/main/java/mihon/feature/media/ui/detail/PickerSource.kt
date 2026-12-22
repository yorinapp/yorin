package mihon.feature.media.ui.detail

import eu.kanade.tachiyomi.ui.player.PlayingFrom
import eu.kanade.tachiyomi.ui.player.SourceChoice
import mihon.feature.media.switcher.WatchChoice
import mihon.feature.media.switcher.WatchSourceKind

/** Which source a stream picker group belongs to: its real icon and kind, for the group header. */
object PickerSource {
    /**
     * The group named [name]: a switchable source of the title ([choices]), else a Stremio add-on (it has a logo
     * entry in [addonLogos]); null when it is neither, so the header shows the generic icon and no kind.
     */
    fun of(name: String, choices: List<WatchChoice>, addonLogos: Map<String, String?>): SourceChoice? {
        PlayingFrom.resolve(name, choices.map { SourceChoice(it.key, it.name, it.kind, it.icon) }, addonLogos)
            ?.let { return it }
        return if (name in addonLogos) {
            SourceChoice(WatchChoice.ADDONS, name, WatchSourceKind.STREMIO, addonLogos[name])
        } else {
            null
        }
    }
}
