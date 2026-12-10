package eu.kanade.tachiyomi.data.track.hardcover

import eu.kanade.tachiyomi.data.track.anime.AnimeListEntry
import eu.kanade.tachiyomi.data.track.anime.AnimeSearchResult
import eu.kanade.tachiyomi.data.track.anime.AnimeTrackerAuthException
import eu.kanade.tachiyomi.data.track.anime.SavedEntry
import eu.kanade.tachiyomi.data.track.novel.NovelTrackerApi
import eu.kanade.tachiyomi.data.track.novel.NovelTrackers
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import shiori.domain.novel.model.NovelTrack
import java.io.IOException
import kotlin.math.abs

/** Sends one GraphQL document with the token and answers its `data`. */
fun interface HardcoverTransport {
    suspend fun run(token: String, query: String, variables: JsonObject): JsonObject
}

/** What the api needs of the login. */
interface HardcoverSession {
    val isLoggedIn: Boolean
    fun token(): String?
    fun userId(): Long?
    fun save(token: String, userId: Long, username: String)
}

/**
 * Hardcover for books (tracker 7702), ported from desktop's `yorin-track` crate. The login is a personal API token
 * (Settings › Tracking); the api writes what differs from Hardcover's own row (read before write): the status (it
 * starts or finishes a read there, so it is never sent twice), the rating, and the pages of the read in progress.
 */
class HardcoverNovelApi(
    private val account: HardcoverSession,
    private val transport: HardcoverTransport,
) : NovelTrackerApi {

    override val trackerId: Long = NovelTrackers.HARDCOVER
    override val name: String = HardcoverRequests.NAME
    override val isLoggedIn: Boolean get() = account.isLoggedIn
    override val totalFromNovel: Boolean = true

    private suspend fun run(query: String, variables: JsonObject = JsonObject(emptyMap())): JsonObject {
        val token = account.token() ?: throw AnimeTrackerAuthException("Hardcover: Not authenticated")
        return transport.run(token, query, variables)
    }

    private fun userId(): Long = account.userId() ?: throw AnimeTrackerAuthException("Hardcover: Not authenticated")

    /** Checks a pasted token with `me` and keeps the user's id and name. */
    suspend fun login(raw: String) {
        val token = HardcoverRequests.cleanToken(raw)
        if (token.isEmpty()) throw IOException("Paste your Hardcover API token.")
        val data = try {
            transport.run(token, HardcoverRequests.ME, JsonObject(emptyMap()))
        } catch (e: AnimeTrackerAuthException) {
            throw IOException("Hardcover didn't accept that token.", e)
        }
        val (id, username) = HardcoverRequests.parseMe(data)
            ?: throw IOException("Hardcover didn't say who this token belongs to. Does it have the read:me scope?")
        account.save(token, id, username)
    }

    override suspend fun search(query: String): List<AnimeSearchResult> {
        if (query.isBlank()) return emptyList()
        return HardcoverRequests.parseSearch(run(HardcoverRequests.SEARCH, buildJsonObject { put("q", query.trim()) }))
    }

    /** The user's row for a book, if they have one. */
    private suspend fun find(bookId: Long): JsonObject? = HardcoverRequests.userBooks(
        run(
            HardcoverRequests.FIND,
            buildJsonObject {
                put("book", bookId)
                put("user", userId())
            },
        ),
    ).firstOrNull()

    private suspend fun fetch(libraryId: Long): JsonObject? = HardcoverRequests.userBookByPk(
        run(HardcoverRequests.FETCH, buildJsonObject { put("id", libraryId) }),
    )

    private suspend fun rowOf(track: NovelTrack): JsonObject? =
        (track.libraryId?.takeIf { it > 0 }?.let { fetch(it) }) ?: find(track.remoteId)

    override suspend fun getEntry(remoteId: Long): AnimeListEntry? = getEntry(remoteId, 0)

    override suspend fun getEntry(remoteId: Long, totalChapters: Int): AnimeListEntry? =
        find(remoteId)?.let { HardcoverRequests.entryOf(it, totalChapters) }

    /** Adds the book as Want to read and answers the new row's id. */
    private suspend fun add(bookId: Long): Long {
        val data = run(
            HardcoverRequests.INSERT,
            buildJsonObject {
                put(
                    "object",
                    buildJsonObject {
                        put("book_id", bookId)
                        put("status_id", HardcoverRequests.WANT_TO_READ)
                    },
                )
            },
        )
        val result = data["insert_user_book"] as? JsonObject
        HardcoverRequests.mutationError(result)
        return (result?.get("id") as? JsonPrimitive)?.content?.toLongOrNull()
            ?: throw IOException("Hardcover didn't add the book.")
    }

    override suspend fun save(track: NovelTrack): SavedEntry {
        val row = rowOf(track) ?: return save(track.copy(libraryId = add(track.remoteId)))
        val id = (row["id"] as JsonPrimitive).content.toLong()
        val wantStatus = HardcoverRequests.hcStatus(track.status)
        val changes = mutableMapOf<String, JsonElement>()
        if ((row["status_id"] as? JsonPrimitive)?.content?.toIntOrNull() != wantStatus) {
            changes["status_id"] = JsonPrimitive(wantStatus)
        }
        val wantRating = HardcoverRequests.ratingOf(track.score)
        val haveRating = (row["rating"] as? JsonPrimitive)?.content?.toDoubleOrNull() ?: 0.0
        if (abs((wantRating ?: 0.0) - haveRating) > 0.01) {
            changes["rating"] = HardcoverRequests.nullable(wantRating)
        }
        var read = HardcoverRequests.readOf(row)
        if (changes.isNotEmpty()) {
            val data = run(
                HardcoverRequests.UPDATE,
                buildJsonObject {
                    put("id", id)
                    put("object", JsonObject(changes))
                },
            )
            val result = data["update_user_book"] as? JsonObject
            HardcoverRequests.mutationError(result)
            // The server may have started a read by now.
            read = (result?.get("user_book") as? JsonObject)?.let(HardcoverRequests::readOf) ?: read
        }
        val total = track.totalChapters.toInt()
        if (wantStatus == HardcoverRequests.CURRENTLY_READING && total > 0 && track.lastChapterRead > 0) {
            val target = HardcoverRequests.pagesFor(track.lastChapterRead, total, HardcoverRequests.pagesOf(row))
            val have = (read?.get("progress_pages") as? JsonPrimitive)?.content?.toLongOrNull()
            if (read != null && target > 0 && have != target) {
                val data = run(
                    HardcoverRequests.UPDATE_READ,
                    buildJsonObject {
                        put("id", (read["id"] as JsonPrimitive).content.toLong())
                        put("object", buildJsonObject { put("progress_pages", target) })
                    },
                )
                HardcoverRequests.mutationError(data["update_user_book_read"])
            }
        }
        return SavedEntry(libraryId = id, updatedAt = System.currentTimeMillis())
    }

    /** Takes the book off the user's shelves; a book already gone is fine. */
    override suspend fun delete(track: NovelTrack) {
        val id = track.libraryId?.takeIf { it > 0 } ?: return
        run(HardcoverRequests.DELETE, buildJsonObject { put("id", id) })
    }

    /** The user's shelves except Ignored, [HardcoverRequests.PER_PAGE] a page, up to [HardcoverRequests.LIST_CAP]. */
    override suspend fun list(): List<AnimeListEntry> {
        val user = userId()
        val out = mutableListOf<AnimeListEntry>()
        for (page in 0 until HardcoverRequests.LIST_CAP / HardcoverRequests.PER_PAGE) {
            val rows = HardcoverRequests.userBooks(
                run(
                    HardcoverRequests.LIST,
                    buildJsonObject {
                        put("user", user)
                        put("limit", HardcoverRequests.PER_PAGE)
                        put("offset", page * HardcoverRequests.PER_PAGE)
                    },
                ),
            )
            // Chapter totals are unknown here: progress reads 0 until the book is linked to a novel.
            out += rows.mapNotNull { HardcoverRequests.entryOf(it, 0) }
            if (rows.size < HardcoverRequests.PER_PAGE) break
        }
        return out
    }
}
