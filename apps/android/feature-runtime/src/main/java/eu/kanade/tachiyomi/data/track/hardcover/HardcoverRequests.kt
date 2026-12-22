package eu.kanade.tachiyomi.data.track.hardcover

import eu.kanade.tachiyomi.data.track.anime.AnimeListEntry
import eu.kanade.tachiyomi.data.track.anime.AnimeSearchResult
import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import eu.kanade.tachiyomi.data.track.anime.AnimeTrackerAuthException
import eu.kanade.tachiyomi.network.HttpException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import java.io.IOException
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import kotlin.math.roundToInt
import kotlin.math.roundToLong

/**
 * Hardcover's GraphQL API (`https://api.hardcover.app/v1/graphql`) for books, as desktop's `yorin-track` crate does
 * (id 7702): the documents, the status and unit conversions, and the parsers, pure for tests. The shapes follow
 * docs.hardcover.app (User Books, Searching, "Updating a Book's Progress") and its published schema.
 *
 * Units: `remoteId` is the book id and `libraryId` the user's `user_books` id. The stored status is the shared
 * manga one (1 reading, 5 planning, 2 completed, 3 paused, 4 dropped); [hcStatus] and [storedStatus] map it onto
 * Hardcover's `status_id`. The score is 0–10 here and 0–5 (halves) there. Progress is chapters read; Hardcover
 * keeps pages (`user_book_reads.progress_pages`), so with the chapter total and the edition's page count the two
 * convert through a fraction. A book with no page count or no chapter total keeps status and rating only.
 *
 * Rate limits (free plan: 60 a minute, burst 10, 5000 a day) count top-level fields, so every request has one.
 */
object HardcoverRequests {
    const val API = "https://api.hardcover.app/v1/graphql"

    /** Where the user makes a token; the scopes the app needs are named in the settings text. */
    const val TOKEN_URL = "https://hardcover.app/account/api"
    const val NAME = "Hardcover"
    const val USER_AGENT = "Yorin (https://yorin.app)"
    const val PER_PAGE = 100
    const val LIST_CAP = 1000

    /** Hardcover `status_id`s. */
    const val WANT_TO_READ = 1
    const val CURRENTLY_READING = 2
    const val READ = 3
    const val PAUSED = 4
    const val DID_NOT_FINISH = 5
    const val IGNORED = 6

    /** The stored (manga-style) status onto Hardcover's. */
    fun hcStatus(stored: Long): Int = when (stored) {
        AnimeStatus.PLAN_TO_WATCH.value -> WANT_TO_READ
        AnimeStatus.COMPLETED.value -> READ
        AnimeStatus.ON_HOLD.value -> PAUSED
        AnimeStatus.DROPPED.value -> DID_NOT_FINISH
        else -> CURRENTLY_READING
    }

    /** Hardcover's status onto the stored one (Ignored counts as dropped). */
    fun storedStatus(hc: Int): AnimeStatus = when (hc) {
        WANT_TO_READ -> AnimeStatus.PLAN_TO_WATCH
        READ -> AnimeStatus.COMPLETED
        PAUSED -> AnimeStatus.ON_HOLD
        DID_NOT_FINISH, IGNORED -> AnimeStatus.DROPPED
        else -> AnimeStatus.WATCHING
    }

    /** The token as pasted: Hardcover shows it with a `Bearer ` prefix; quotes and spaces get trimmed too. */
    fun cleanToken(raw: String): String {
        val t = raw.trim().trim('"', '\'').trim()
        return t.removePrefix("Bearer ").removePrefix("bearer ").trim()
    }

    fun bookUrl(slug: String?, id: Long): String =
        if (slug.isNullOrEmpty()) "https://hardcover.app/id/book/$id" else "https://hardcover.app/books/$slug"

    /** Chapters for a page: the fraction of the book, over [total] chapters. */
    fun chaptersFor(pagesRead: Long, pages: Long, total: Int): Int {
        if (pages <= 0 || total <= 0) return 0
        return (pagesRead.coerceIn(0, pages).toDouble() / pages * total).roundToInt()
    }

    /** Pages for a chapter count: the same fraction the other way, never past the last page. */
    fun pagesFor(chapters: Double, total: Int, pages: Long): Long {
        if (pages <= 0 || total <= 0) return 0
        return (chapters.coerceIn(0.0, total.toDouble()) / total * pages).roundToLong()
    }

    /** The rating a 0–10 score makes: 0–5 in half steps, null to clear it. */
    fun ratingOf(score: Double): Double? =
        ((score.coerceIn(0.0, 10.0) * 10).roundToLong() / 20.0).takeIf { it > 0 }

    // Documents

    private const val USER_BOOK =
        "id status_id rating updated_at book { id slug title pages image { url } } edition { pages } " +
            "user_book_reads(where: {finished_at: {_is_null: true}}, order_by: {id: desc}, limit: 1) " +
            "{ id started_at progress_pages }"

    const val ME = "query { me { id username } }"

    const val SEARCH =
        "query (\$q: String!) { search(query: \$q, query_type: \"Book\", per_page: 20, page: 1) { results } }"

    const val FIND = "query (\$book: Int!, \$user: Int!) { user_books(where: {book_id: {_eq: \$book}, " +
        "user_id: {_eq: \$user}}, limit: 1) { $USER_BOOK } }"

    const val FETCH = "query (\$id: Int!) { user_books_by_pk(id: \$id) { $USER_BOOK } }"

    const val INSERT = "mutation (\$object: UserBookCreateInput!) { insert_user_book(object: \$object) " +
        "{ error id user_book { $USER_BOOK } } }"

    const val UPDATE = "mutation (\$id: Int!, \$object: UserBookUpdateInput!) { update_user_book(id: \$id, " +
        "object: \$object) { error user_book { $USER_BOOK } } }"

    const val UPDATE_READ = "mutation (\$id: Int!, \$object: DatesReadInput!) { update_user_book_read(id: \$id, " +
        "object: \$object) { error user_book_read { id progress_pages } } }"

    const val DELETE = "mutation (\$id: Int!) { delete_user_book(id: \$id) { id } }"

    /** The user's shelves except Ignored, [PER_PAGE] a page. */
    const val LIST = "query (\$user: Int!, \$limit: Int!, \$offset: Int!) { user_books(where: " +
        "{user_id: {_eq: \$user}, status_id: {_in: [1, 2, 3, 4, 5]}}, order_by: {id: asc}, limit: \$limit, " +
        "offset: \$offset) { $USER_BOOK } }"

    // Answers

    private val json = Json { ignoreUnknownKeys = true }

    /**
     * What a response tells: 401 and an `invalid-jwt` error are a bad or expired token; otherwise the `data` object.
     * Nothing about the token or the body is kept in a message.
     */
    fun judge(code: Int, body: String): JsonObject {
        when (code) {
            401 -> throw AnimeTrackerAuthException("$NAME: Not authenticated")
            403 -> throw IOException(
                "$NAME refused this token. Make a new token with library access at hardcover.app/account/api.",
            )
            429, in 500..599 -> throw HttpException(code)
            in 200..299 -> Unit
            else -> throw IOException("$NAME refused the request (HTTP $code).")
        }
        val root = runCatching { json.parseToJsonElement(body) as? JsonObject }.getOrNull()
            ?: throw IOException("$NAME sent something unexpected.")
        val first = (root["errors"] as? JsonArray)?.firstOrNull() as? JsonObject
        if (first != null) {
            val code = ((first["extensions"] as? JsonObject)?.get("code") as? JsonPrimitive)?.contentOrNull
            val message = (first["message"] as? JsonPrimitive)?.contentOrNull ?: "Hardcover returned an error."
            if (code == "invalid-jwt" || "JWT" in message) throw AnimeTrackerAuthException("$NAME: Not authenticated")
            throw IOException("$NAME: $message")
        }
        return root["data"] as? JsonObject ?: JsonObject(emptyMap())
    }

    /** A mutation's `error` field, when it sets one. */
    fun mutationError(result: JsonElement?) {
        val error = ((result as? JsonObject)?.get("error") as? JsonPrimitive)?.contentOrNull
        if (!error.isNullOrEmpty()) throw IOException("$NAME: $error")
    }

    /** `me` is a list on the schema; older docs show one object. */
    fun parseMe(data: JsonObject): Pair<Long, String>? {
        val me = data["me"]
        val obj = ((me as? JsonArray)?.firstOrNull() ?: me) as? JsonObject ?: return null
        val id = obj.long("id")?.takeIf { it > 0 } ?: return null
        return id to obj.string("username").orEmpty()
    }

    private fun JsonElement?.obj() = this as? JsonObject

    private fun JsonObject.string(key: String) = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull

    private fun JsonObject.long(key: String): Long? =
        (this[key] as? JsonPrimitive)?.let { it.longOrNull ?: it.contentOrNull?.trim()?.toLongOrNull() }

    private fun JsonObject.double(key: String): Double? = (this[key] as? JsonPrimitive)?.doubleOrNull

    private fun coverOf(image: JsonElement?): String? =
        ((image as? JsonObject)?.get("url") ?: image).let { it as? JsonPrimitive }?.contentOrNull
            ?.takeIf { it.startsWith("http") }

    /** A Typesense search document (`results.hits[].document`) as a card. */
    fun searchResult(d: JsonObject): AnimeSearchResult? {
        val id = d.long("id")?.takeIf { it > 0 } ?: return null
        val title = d.string("title")?.takeIf { it.isNotEmpty() } ?: return null
        return AnimeSearchResult(
            remoteId = id,
            title = title,
            altTitles = emptyList(),
            cover = coverOf(d["image"]),
            totalEpisodes = 0,
            year = d.long("release_year")?.toInt(),
            format = "Book",
            remoteUrl = bookUrl(d.string("slug"), id),
        )
    }

    /** The cards in a `search` answer (`results` is Typesense's response, or its JSON text). */
    fun parseSearch(data: JsonObject): List<AnimeSearchResult> {
        val search = data["search"].obj()
        search?.string("error")?.takeIf { it.isNotEmpty() }?.let { throw IOException("$NAME: $it") }
        val results = search?.get("results")
        val parsed = (results as? JsonPrimitive)?.takeIf { it.isString }
            ?.let { runCatching { json.parseToJsonElement(it.content) }.getOrNull() } ?: results
        return ((parsed.obj()?.get("hits")) as? JsonArray).orEmpty()
            .mapNotNull { (it.obj()?.get("document")).obj()?.let(::searchResult) }
    }

    private fun currentRead(row: JsonObject): JsonObject? = (row["user_book_reads"] as? JsonArray)?.firstOrNull().obj()

    /** The pages of the edition the user reads, else the book's. */
    fun pagesOf(row: JsonObject): Long =
        row["edition"].obj()?.long("pages")?.takeIf { it > 0 }
            ?: row["book"].obj()?.long("pages")?.takeIf { it > 0 } ?: 0

    /** The read in progress of a row, for the page write. */
    fun readOf(row: JsonObject): JsonObject? = currentRead(row)

    private fun dateMillis(date: String?): Long = date?.take(10)?.let {
        runCatching { LocalDate.parse(it).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli() }.getOrNull()
    } ?: 0

    private fun instantMillis(value: String?): Long = value?.let {
        runCatching { OffsetDateTime.parse(it).toInstant().toEpochMilli() }.getOrNull()
    } ?: 0

    /** A `user_books` row as the user's entry; [total] is the novel's chapter count (0 when unknown). */
    fun entryOf(row: JsonObject, total: Int): AnimeListEntry? {
        val libraryId = row.long("id") ?: return null
        val hc = row.long("status_id")?.toInt() ?: return null
        val book = row["book"].obj()
        val remoteId = book?.long("id") ?: return null
        val read = currentRead(row)
        val progress = when {
            hc == READ && total > 0 -> total
            hc == WANT_TO_READ -> 0
            else -> read?.long("progress_pages")?.let { chaptersFor(it, pagesOf(row), total) } ?: 0
        }
        return AnimeListEntry(
            remoteId = remoteId,
            libraryId = libraryId,
            title = book.string("title").orEmpty(),
            status = storedStatus(hc),
            progress = progress,
            totalEpisodes = total,
            score = (row.double("rating") ?: 0.0) * 2,
            startDate = dateMillis(read?.string("started_at")),
            finishDate = 0,
            updatedAt = instantMillis(row.string("updated_at")),
            private = false,
            remoteUrl = bookUrl(book.string("slug"), remoteId),
            cover = coverOf(book["image"]),
            format = "Book",
        )
    }

    fun userBooks(data: JsonObject): List<JsonObject> =
        (data["user_books"] as? JsonArray).orEmpty().mapNotNull { it.obj() }

    fun userBookByPk(data: JsonObject): JsonObject? = data["user_books_by_pk"].obj()

    fun nullable(value: Double?): JsonElement = value?.let(::JsonPrimitive) ?: JsonNull
}
