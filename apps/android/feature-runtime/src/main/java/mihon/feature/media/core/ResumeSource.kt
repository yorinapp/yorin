package mihon.feature.media.core

/**
 * Which source a Continue (a Continue watching card, Recents, Continue on) plays from
 * (`contracts/fixtures/playback/resume-source.json`). Metadata providers give titles, art and episode lists, never
 * streams, so one is never a stream source: when nothing real was played or picked, a metadata-only title asks.
 */
object ResumeSource {

    sealed interface Decision {
        data class PlayFrom(val source: String) : Decision

        /** Open the source picker for the episode (never an error). */
        data object Ask : Decision

        /** Play the title's own source. */
        data object PlayBest : Decision
    }

    private val metadataProviders = setOf(
        "anilist", "myanimelist", "mal", "tmdb", "themoviedb", "trakt", "simkl", "kitsu", "cinemeta",
    )

    /** The provider is the part of [name] before the first " · ". */
    fun isMetadataOnly(name: String?): Boolean {
        val provider = name.orEmpty().substringBefore(" · ").trim()
        return provider.lowercase().filter { it in 'a'..'z' || it in '0'..'9' } in metadataProviders
    }

    /** [origin]: the title's own source name; [played]: where it last played from; [picked]: the add-on picked for it. */
    fun decide(origin: String?, played: String?, picked: String?): Decision {
        val source = listOf(played, picked).firstOrNull { !it.isNullOrBlank() && !isMetadataOnly(it) }
        return when {
            source != null -> Decision.PlayFrom(source)
            isMetadataOnly(origin) -> Decision.Ask
            else -> Decision.PlayBest
        }
    }
}
