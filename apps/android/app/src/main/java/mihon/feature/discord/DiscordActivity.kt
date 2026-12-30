package mihon.feature.discord

/** One moment of playback or reading, as the Continue on hooks see it (`docs/discord-presence.md`). */
data class PresenceEvent(
    val kind: Kind,
    val title: String,
    val playing: Boolean = true,
    /** Episodes: season and episode number. Manga and novels: [episode] is the chapter. */
    val season: Double? = null,
    val episode: Double? = null,
    val unitTitle: String? = null,
    val year: Int? = null,
    val positionMs: Long = 0,
    val durationMs: Long = 0,
    /** Manga: 1-based page and page count. Novels: [percent] 0-100. */
    val page: Int? = null,
    val pageCount: Int? = null,
    val percent: Int? = null,
    /** When the reader opened (ms since the epoch). */
    val openedAtMs: Long? = null,
    /** The cover URL the title has; used only when AniList or TMDB serves it. */
    val cover: String? = null,
    /** The AniList cover the sink looked up for a title whose own [cover] is not public; used only then. */
    val resolvedCover: String? = null,
    val anilistId: Long? = null,
    /** AniList `isAdult`, or an NSFW source. */
    val adult: Boolean = false,
    val incognito: Boolean = false,
    /** Anything from Friends (either build). */
    val friends: Boolean = false,
) {
    enum class Kind { EPISODE, MOVIE, MANGA, NOVEL }
}

data class PresenceSettings(
    val enabled: Boolean = false,
    val showTitles: Boolean = true,
    val showCovers: Boolean = true,
    val anilistButton: Boolean = true,
    val hideAdult: Boolean = true,
    val shareVideo: Boolean = true,
    val shareManga: Boolean = true,
    val shareBooks: Boolean = true,
)

/** `startMs` and `endMs` are ms since the epoch; Discord takes seconds. */
data class DiscordActivity(
    val watching: Boolean,
    val details: String,
    val state: String?,
    val startMs: Long?,
    val endMs: Long?,
    /** An `https` cover URL (AniList / TMDB) or the asset key `logo`. */
    val largeImage: String,
    /** Tooltip of the large image: "<title> · Yorin" (just "Yorin" while titles are hidden). */
    val largeText: String,
    val smallImage: String,
    val smallText: String,
    val buttons: List<Button>,
) {
    data class Button(val label: String, val url: String)
}

/**
 * Discord Rich Presence rules: what the profile shows for an event, or null for nothing (the sink then clears it). The
 * fixture group `discordPresence` in `contracts/fixtures/logic-cases.json` is what every platform passes. Never in an
 * activity: the source, add-on, server or file name; only AniList and TMDB cover URLs leave the device.
 */
object DiscordPresenceRules {
    const val APPLICATION_ID = 1577687117272711278L
    const val ASSET_ICON = "yorin"
    const val ASSET_LOGO = "logo"
    const val ASSET_PAUSED = "paused"
    const val BRAND = "Yorin"
    const val ICON_TEXT = "Yorin · yorin.app"
    const val WEBSITE = "https://yorin.app"

    /** Discord rejects text over 128 characters. */
    private const val MAX_TEXT = 128
    private val COVER_HOSTS = setOf("s4.anilist.co", "img.anili.st", "image.tmdb.org")

    fun discordActivity(event: PresenceEvent, settings: PresenceSettings, nowMs: Long): DiscordActivity? {
        if (!settings.enabled || event.incognito || event.friends) return null
        if (settings.hideAdult && event.adult) return null
        val kind = event.kind
        val allowed = when (kind) {
            PresenceEvent.Kind.EPISODE, PresenceEvent.Kind.MOVIE -> settings.shareVideo
            PresenceEvent.Kind.MANGA -> settings.shareManga
            PresenceEvent.Kind.NOVEL -> settings.shareBooks
        }
        if (!allowed) return null
        val reading = kind == PresenceEvent.Kind.MANGA || kind == PresenceEvent.Kind.NOVEL
        val paused = !event.playing
        val title = event.title.trim()
        val titled = settings.showTitles && title.isNotEmpty()

        var details: String
        var state: String?
        if (!titled) {
            details = when (kind) {
                PresenceEvent.Kind.EPISODE -> "Watching anime"
                PresenceEvent.Kind.MOVIE -> "Watching a movie"
                PresenceEvent.Kind.MANGA -> "Reading manga"
                PresenceEvent.Kind.NOVEL -> "Reading a book"
            }
            state = null
        } else {
            state = when (kind) {
                PresenceEvent.Kind.EPISODE -> episodeLine(event)
                PresenceEvent.Kind.MOVIE -> event.year?.toString()
                PresenceEvent.Kind.MANGA, PresenceEvent.Kind.NOVEL -> chapterLine(event)
            }
            details = if (reading) "Reading $title" else title
        }
        if (paused && !reading) state = state?.let { "Paused · $it" } ?: "Paused"

        var startMs: Long? = null
        var endMs: Long? = null
        if (reading) {
            startMs = event.openedAtMs
        } else if (!paused) {
            val duration = maxOf(0L, event.durationMs)
            val position = if (duration > 0) event.positionMs.coerceIn(0, duration) else maxOf(0L, event.positionMs)
            startMs = nowMs - position
            if (duration > 0) endMs = startMs + duration
        }

        val cover = listOfNotNull(event.cover, event.resolvedCover)
            .firstOrNull { titled && settings.showCovers && publicCover(it) }
        val buttons = mutableListOf(DiscordActivity.Button("Get Yorin", WEBSITE))
        event.anilistId?.takeIf { it > 0 && titled && settings.anilistButton }?.let { id ->
            val type = if (kind == PresenceEvent.Kind.MANGA) "manga" else "anime"
            buttons += DiscordActivity.Button("View on AniList", "https://anilist.co/$type/$id")
        }
        // The tooltip keeps its " · Yorin" tail: cut the title, not the brand.
        val largeText = if (titled) "${trim(title, MAX_TEXT - " · ".length - BRAND.length)} · $BRAND" else BRAND
        val smallPaused = paused && !reading

        return DiscordActivity(
            watching = !reading,
            details = trim(details),
            state = state?.let(::trim),
            startMs = startMs,
            endMs = endMs,
            largeImage = cover ?: ASSET_LOGO,
            largeText = largeText,
            smallImage = if (smallPaused) ASSET_PAUSED else ASSET_ICON,
            smallText = if (smallPaused) "Paused" else ICON_TEXT,
            buttons = buttons,
        )
    }

    /** Hosts whose covers are public and carry no source: AniList and TMDB. */
    fun publicCover(url: String): Boolean {
        val rest = url.removePrefix("https://").takeIf { it != url } ?: return false
        val host = rest.split('/', '?', '#').first()
        return '@' !in host && ':' !in host && host in COVER_HOSTS
    }

    private fun trim(text: String, max: Int = MAX_TEXT): String {
        val t = text.trim()
        if (t.codePointCount(0, t.length) <= max) return t
        val cut = t.substring(0, t.offsetByCodePoints(0, max - 1)).trimEnd()
        return "$cut…"
    }

    private fun number(n: Double) = if (n % 1.0 == 0.0) n.toLong().toString() else n.toString()

    private fun episodeLine(e: PresenceEvent): String? {
        val head = listOfNotNull(
            e.season?.takeIf { it >= 0 }?.let { "S${number(it)}" },
            e.episode?.takeIf { it >= 0 }?.let { "E${number(it)}" },
        ).joinToString(" · ")
        val title = e.unitTitle?.trim()?.takeIf { it.isNotEmpty() }
        return when {
            head.isEmpty() -> title
            title == null -> head
            else -> "$head: $title"
        }
    }

    private fun chapterLine(e: PresenceEvent): String? {
        val unitTitle = e.unitTitle?.trim()?.takeIf { it.isNotEmpty() }
        val chapter = e.episode?.takeIf { it >= 0 }?.let { "Chapter ${number(it)}" } ?: unitTitle
        val tail = if (e.kind == PresenceEvent.Kind.MANGA) {
            val page = e.page?.takeIf { it > 0 }
            val count = e.pageCount?.takeIf { it > 0 }
            when {
                page != null && count != null -> "page $page/$count"
                page != null -> "page $page"
                else -> null
            }
        } else {
            e.percent?.let { "${it.coerceIn(0, 100)}%" }
        }
        return listOfNotNull(chapter, tail).joinToString(" · ").ifEmpty { null }
    }
}
