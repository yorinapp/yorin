package mihon.feature.novels.books

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import okhttp3.Request
import java.io.IOException

/** The answer of a book search: the merged books, and the catalogues that did not answer. */
data class BookSearchResults(val books: List<CatalogBook>, val failed: List<String>)

/** A Discover row of book metadata. */
enum class BookRow { ANILIST, OPEN_LIBRARY }

/**
 * Makes the calls of [BookCatalogs]. Requests carry a generic User-Agent and nothing about the user. A catalogue that
 * fails is listed in [BookSearchResults.failed], never fatal while another answered.
 */
@Inject
@SingleIn(AppScope::class)
class BookCatalogClient(network: NetworkHelper) {
    private val http = network.client

    private suspend fun json(request: Request): JsonObject = withContext(Dispatchers.IO) {
        http.newCall(request).await().use { response ->
            if (!response.isSuccessful) throw IOException("${request.url.host} answered HTTP ${response.code}")
            Json.parseToJsonElement(response.body.string()).jsonObject
        }
    }

    private suspend fun get(url: String): JsonObject = json(
        Request.Builder().url(url).header("Accept", "application/json")
            .header("User-Agent", BookCatalogs.USER_AGENT).build(),
    )

    private suspend fun anilist(request: Request): List<CatalogBook> {
        val answer = json(request.newBuilder().header("User-Agent", BookCatalogs.USER_AGENT).build())
        return AnilistLightNovels.parse(answer["data"] as? JsonObject ?: throw IOException("AniList sent no data"))
    }

    suspend fun search(query: String): BookSearchResults {
        val text = query.trim()
        if (text.isEmpty()) return BookSearchResults(emptyList(), emptyList())
        val answers = coroutineScope {
            listOf(
                "Open Library" to async {
                    runCatching { BookCatalogs.parseOpenLibrary(get(BookCatalogs.openLibrarySearchUrl(text, LIMIT))) }
                },
                "Google Books" to async {
                    runCatching { BookCatalogs.parseGoogleBooks(get(BookCatalogs.googleBooksUrl(text, LIMIT))) }
                },
                "AniList" to async {
                    runCatching { anilist(AnilistLightNovels.search(text, LIMIT)) }
                },
            ).map { (name, deferred) -> name to deferred.await() }
        }
        val failed = answers.filter { it.second.isFailure }.map { it.first }
        val lists = answers.mapNotNull { it.second.getOrNull() }
        if (lists.isEmpty()) throw IOException("No book catalogue answered")
        return BookSearchResults(BookCatalogs.merge(lists, MAX_RESULTS), failed)
    }

    suspend fun discover(row: BookRow): List<CatalogBook> = when (row) {
        BookRow.ANILIST -> anilist(AnilistLightNovels.trending(DISCOVER))
        BookRow.OPEN_LIBRARY -> BookCatalogs.parseOpenLibrary(get(BookCatalogs.openLibraryTrendingUrl(DISCOVER)))
    }

    private companion object {
        const val LIMIT = 20
        const val MAX_RESULTS = 40
        const val DISCOVER = 24
    }
}
