package eu.kanade.tachiyomi.data.track.novelupdates

import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import org.jsoup.Jsoup

/**
 * What novelupdates.com's pages and ajax answers say, read defensively (the site has no api and changes its markup):
 * a part that is missing gives null or an empty list, never an exception, and the caller turns that into a message.
 *
 * The page selectors and the notes convention ("total chapters read: N") follow the open-source Tsundoku app
 * (Apache-2.0, https://github.com/tsundoku-otaku/tsundoku), which tracks Novel Updates the same way.
 */
object NovelUpdatesPages {
    const val BASE = "https://www.novelupdates.com"

    /** The cookie WordPress sets once the user is logged in. */
    private const val LOGIN_COOKIE = "wordpress_logged_in"

    fun isLoggedInCookie(cookies: String?): Boolean = cookies?.contains(LOGIN_COOKIE) == true

    /** The reading lists every account has: 0 Reading, 1 Completed, 2 Plan to Read, 3 On Hold, 4 Dropped. */
    fun statusOfList(listId: Int): AnimeStatus = when (listId) {
        0 -> AnimeStatus.WATCHING
        1 -> AnimeStatus.COMPLETED
        2 -> AnimeStatus.PLAN_TO_WATCH
        3 -> AnimeStatus.ON_HOLD
        4 -> AnimeStatus.DROPPED
        // A list the user made: reading is the nearest
        else -> AnimeStatus.WATCHING
    }

    fun listOfStatus(status: AnimeStatus): Int = when (status) {
        AnimeStatus.WATCHING, AnimeStatus.REWATCHING -> 0
        AnimeStatus.COMPLETED -> 1
        AnimeStatus.PLAN_TO_WATCH -> 2
        AnimeStatus.ON_HOLD -> 3
        AnimeStatus.DROPPED -> 4
    }

    data class Hit(val id: Long, val title: String, val url: String, val cover: String?)

    /** The series-finder results; a result without a numeric id is left out (nothing can be sent for it). */
    fun parseSearch(html: String): List<Hit> {
        val boxes = Jsoup.parse(html, BASE).select("div.search_main_box_nu")
        return boxes.mapNotNull { box ->
            val link = box.selectFirst("div.search_title a") ?: return@mapNotNull null
            val id = box.selectFirst("span[id^=sid]")?.id()
                ?.let { Regex("sid(\\d+)").find(it)?.groupValues?.get(1)?.toLongOrNull() }
                ?: return@mapNotNull null
            val title = link.text().trim().ifBlank { return@mapNotNull null }
            val url = link.absUrl("href").ifBlank { link.attr("href") }
            val cover = box.selectFirst("div.search_img_nu img")?.absUrl("src")?.ifBlank { null }
            Hit(id, title, url, cover)
        }
    }

    /** Whether the page is a search result page at all, as opposed to a challenge or a changed layout. */
    fun looksLikeSearch(html: String): Boolean =
        html.contains("search_main_box_nu") || html.contains("series-finder") || html.contains("search_results")

    /** The numeric post id of a series page: the shortlink, the activity-stats link or the hidden input. */
    fun parseSeriesId(html: String): Long? {
        val doc = Jsoup.parse(html, BASE)
        Regex("[?&]p=(\\d+)").find(doc.select("link[rel=shortlink]").attr("href"))
            ?.groupValues?.get(1)?.toLongOrNull()?.let { return it }
        Regex("seriesid=(\\d+)").find(doc.select("a[href*=activity-stats]").attr("href"))
            ?.groupValues?.get(1)?.toLongOrNull()?.let { return it }
        return doc.select("input#mypostid").attr("value").toLongOrNull()
    }

    /** What a series page says about the user's list. */
    sealed interface Listing {
        /** The page has no list control: logged out, or a layout this app doesn't know. */
        data object Unknown : Listing
        data object NotListed : Listing
        data class On(val listId: Int) : Listing
    }

    fun parseListing(html: String): Listing {
        val box = Jsoup.parse(html, BASE).selectFirst("div.sticon") ?: return Listing.Unknown
        if (box.selectFirst("img[src*=addme.png]") != null) return Listing.NotListed
        val href = box.selectFirst("span.sttitle a")?.attr("href").orEmpty()
        val id = Regex("list=(\\d+)").find(href)?.groupValues?.get(1)?.toIntOrNull()
        return id?.let { Listing.On(it) } ?: Listing.Unknown
    }

    /** The user's notes and tags of a series' reading-list entry, as the site keeps them. */
    data class Notes(val notes: String, val tags: String)

    private val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
    }

    /**
     * Reads the `wi_notestagsfic` answer: a JSON object that WordPress follows with a stray `0`. Null when the
     * answer isn't that (the caller must not write then, or it would replace the user's notes).
     */
    fun parseNotes(body: String): Notes? {
        val start = body.indexOf('{')
        val end = body.lastIndexOf('}')
        if (start < 0 || end <= start) return null
        val obj: JsonObject = runCatching { json.parseToJsonElement(body.substring(start, end + 1)).jsonObject }
            .getOrNull() ?: return null
        fun text(key: String) = (obj[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
        // Neither field means this isn't the notes answer
        if (obj["notes"] == null && obj["tags"] == null) return null
        return Notes(text("notes").orEmpty(), text("tags").orEmpty())
    }

    private val progressPattern = Regex("total\\s+chapters\\s+read:\\s*(\\d+)", RegexOption.IGNORE_CASE)

    /** The chapters read the notes record, 0 when they don't. */
    fun progressOf(notes: String): Int = progressPattern.find(notes)?.groupValues?.get(1)?.toIntOrNull() ?: 0

    /** [notes] with the chapter count set to [chapters]; every other word, line and tag stays as it is. */
    fun withProgress(notes: String, chapters: Int): String {
        val line = "total chapters read: $chapters"
        if (progressPattern.containsMatchIn(notes)) return progressPattern.replace(notes, line)
        if (notes.isBlank()) return line
        val separator = if (notes.contains("<br", ignoreCase = true)) "<br/>" else "\n"
        return notes + separator + line
    }

    /** A Cloudflare challenge or block, which no login of ours can answer. */
    fun isChallenge(code: Int, body: String): Boolean =
        code == 403 || code == 503 ||
            body.contains("<title>Just a moment...</title>")
}
