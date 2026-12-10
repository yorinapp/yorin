package mihon.feature.novels.details

import android.content.Context
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.data.track.anilist.AnilistAnimeRequests
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import mihon.feature.novels.books.BookCatalogs
import mihon.feature.novels.runtime.NovelSourceManager
import okhttp3.Request
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.repository.NovelRepository
import java.io.File
import java.io.IOException

/** What the title page shows for the Details block. */
sealed interface DetailsView {
    data class Linked(val details: CatalogDetails, val manual: Boolean, val stale: Boolean) : DetailsView

    /** Nothing matched well enough: "Find details". */
    data object None : DetailsView

    /** The user unlinked. */
    data object Unlinked : DetailsView

    /** A catalog did not answer: a quiet retry. */
    data object Offline : DetailsView
}

data class DetailsResults(val results: List<CatalogDetails>, val failed: List<String>)

@Serializable
private data class DetailsCacheEntry(val fetchedAt: Long, val details: CatalogDetails? = null)

@Serializable
private data class CoverCacheEntry(val fetchedAt: Long, val cover: String? = null)

/**
 * Details from catalogs for a novel (`docs/NOVELS_PLAN.md`, "Details from catalogs"). The link lives in
 * `novel_external_id` (provider `details`), the details in a cache file per novel that no backup holds. Requests
 * carry the generic user agent and nothing of a plugin's session. Details are never written into the novel row.
 */
@Inject
@SingleIn(AppScope::class)
class NovelDetailsService(
    context: Context,
    network: NetworkHelper,
    private val novels: NovelRepository,
    private val manager: NovelSourceManager,
) {
    private val http = network.client
    private val json = Json { ignoreUnknownKeys = true }
    private val detailsDir = File(context.cacheDir, "novels/details")
    private val coversFile = File(context.cacheDir, "novels/covers.json")
    private val coversLock = Mutex()

    // Requests

    private suspend fun getJson(request: Request): JsonObject = withContext(Dispatchers.IO) {
        http.newCall(request.newBuilder().header("User-Agent", NovelDetailsRules.USER_AGENT).build()).await().use {
            if (!it.isSuccessful) throw IOException("${request.url.host} answered HTTP ${it.code}")
            Json.parseToJsonElement(it.body.string()).jsonObject
        }
    }

    private suspend fun get(url: String) =
        getJson(Request.Builder().url(url).header("Accept", "application/json").build())

    private suspend fun anilist(query: String, variables: JsonObject) =
        getJson(AnilistAnimeRequests.request(query, variables))

    /** The catalogs of this kind of entry; one that fails is named, the rest still count. */
    private suspend fun search(group: Group, title: String, author: String?): DetailsResults = coroutineScope {
        val lookups = group.catalogs.map { catalog ->
            catalog to async {
                runCatching {
                    when (catalog) {
                        DetailsCatalog.OPEN_LIBRARY -> NovelCatalogParsers.parseOpenLibrary(
                            get(NovelCatalogParsers.openLibraryUrl(title, author, LIMIT)),
                        )
                        DetailsCatalog.GOOGLE_BOOKS -> NovelCatalogParsers.parseGoogleBooks(
                            get(NovelCatalogParsers.googleBooksSearchUrl(title, author, LIMIT)),
                        )
                        DetailsCatalog.ANILIST -> NovelCatalogParsers.parseAnilist(
                            anilist(
                                NovelCatalogParsers.ANILIST_SEARCH,
                                NovelCatalogParsers.anilistSearchVariables(title),
                            ),
                        )
                    }
                }
            }
        }.map { (catalog, deferred) -> catalog to deferred.await() }
        val lists = lookups.mapNotNull { it.second.getOrNull() }
        if (lists.isEmpty()) throw IOException("No catalog answered")
        // Interleaved so both book catalogs show their best first.
        val merged = (0 until lists.maxOf { it.size }).flatMap { i -> lists.mapNotNull { it.getOrNull(i) } }
        DetailsResults(merged, lookups.filter { it.second.isFailure }.map { it.first.label })
    }

    /** One work by id, complete (Open Library's description is a second request). */
    private suspend fun fetch(catalog: DetailsCatalog, id: String): CatalogDetails {
        val missing = IOException("The catalog has no such entry any more.")
        return when (catalog) {
            DetailsCatalog.OPEN_LIBRARY -> {
                val found = NovelCatalogParsers.parseOpenLibrary(get(NovelCatalogParsers.openLibraryIdUrl(id)))
                    .firstOrNull { it.id == id } ?: throw missing
                enrich(found)
            }
            DetailsCatalog.GOOGLE_BOOKS ->
                NovelCatalogParsers.parseGoogleVolume(get(NovelCatalogParsers.googleBooksVolumeUrl(id)))
                    ?: throw missing
            DetailsCatalog.ANILIST -> {
                val number = id.toLongOrNull() ?: throw missing
                NovelCatalogParsers.parseAnilistMedia(
                    anilist(NovelCatalogParsers.ANILIST_MEDIA, NovelCatalogParsers.anilistMediaVariables(number)),
                ) ?: throw missing
            }
        }
    }

    /** Open Library's search has no description: the work's own page gives it (best effort). */
    private suspend fun enrich(details: CatalogDetails): CatalogDetails {
        if (details.catalog != DetailsCatalog.OPEN_LIBRARY || details.description != null) return details
        val text = runCatching {
            NovelCatalogParsers.parseOpenLibraryWork(get(NovelCatalogParsers.openLibraryWorkUrl(details.id)))
        }.getOrNull()
        return details.copy(description = text)
    }

    // The link and the cache

    private enum class Group(val catalogs: List<DetailsCatalog>) {
        BOOKS(DetailsCatalog.searched(true)),
        ANILIST(DetailsCatalog.searched(false)),
        ALL(DetailsCatalog.searched(true) + DetailsCatalog.searched(false)),
        ;

        fun other() = if (this == BOOKS) ANILIST else BOOKS
    }

    /**
     * The catalogs tried first: the book catalogs for books and for novels of a source that offers book files (a
     * catalogue of books, whatever the user's kind tag says), AniList for the rest.
     */
    private suspend fun firstGroup(sourceId: Long, novel: Novel?): Group {
        val bookSource = NovelIds.hasPlugin(sourceId) &&
            runCatching { manager.plugin(sourceId).description.bookFiles }.getOrDefault(false)
        return if ((novel != null && isBook(novel)) || bookSource) Group.BOOKS else Group.ANILIST
    }

    /**
     * The best confident match in the first catalogs, then in the others, and whether every catalog asked answered
     * (only then may "no match" be remembered). Throws when none answered.
     */
    private suspend fun bestInGroups(first: Group, query: DetailsQuery): Pair<CatalogDetails?, Boolean> {
        var complete = true
        var answered = false
        for (group in listOf(first, first.other())) {
            val found = runCatching { search(group, query.title, query.author) }.getOrNull()
            if (found == null) {
                complete = false
                continue
            }
            answered = true
            complete = complete && found.failed.isEmpty()
            NovelDetailsRules.bestMatch(query, found.results)?.let { return it to complete }
        }
        if (!answered) throw IOException("No catalog answered")
        return null to complete
    }

    private fun isBook(novel: Novel) =
        novel.kind == NovelKind.BOOK || NovelIds.isBookEntry(novel) || novel.url.startsWith("sha256:")

    private fun queryOf(novel: Novel) =
        DetailsQuery(novel.title, novel.author?.takeIf { it.isNotBlank() })

    suspend fun link(novelId: Long): DetailsLink =
        NovelDetailsRules.parseLink(novels.getExternalIds(novelId)[NovelDetailsRules.LINK_PROVIDER])

    private suspend fun writeLink(novelId: Long, link: DetailsLink) =
        novels.setExternalIds(novelId, mapOf(NovelDetailsRules.LINK_PROVIDER to NovelDetailsRules.formatLink(link)))

    private fun cacheFile(novelId: Long) = File(detailsDir, "$novelId.json")

    private suspend fun readCache(novelId: Long): DetailsCacheEntry? = withContext(Dispatchers.IO) {
        runCatching { json.decodeFromString<DetailsCacheEntry>(cacheFile(novelId).readText()) }.getOrNull()
    }

    private suspend fun writeCache(novelId: Long, details: CatalogDetails?) = withContext(Dispatchers.IO) {
        runCatching {
            detailsDir.mkdirs()
            val file = cacheFile(novelId)
            val tmp = File(detailsDir, "$novelId.tmp")
            tmp.writeText(json.encodeToString(DetailsCacheEntry(System.currentTimeMillis(), details)))
            tmp.renameTo(file)
        }
    }

    private suspend fun autoMatch(novel: Novel): DetailsView {
        val query = queryOf(novel)
        val (best, complete) = bestInGroups(firstGroup(novel.sourceId, novel), query)
        if (best == null) {
            // A catalog that failed is asked again next time, never cached as a miss.
            if (complete) writeCache(novel.id, null)
            return DetailsView.None
        }
        val chosen = DetailsLink.Linked(best.catalog, best.id, manual = false)
        // The user may have chosen while the search ran: the stored link is read again before writing.
        val next = NovelDetailsRules.afterAuto(link(novel.id), chosen) ?: return DetailsView.None
        val enriched = enrich(best)
        writeLink(novel.id, next)
        writeCache(novel.id, enriched)
        return DetailsView.Linked(enriched, manual = false, stale = false)
    }

    /**
     * The page's view from the stored link and the cache; [force] fetches even when the cache is fresh. With no link
     * and nothing cached the entry is matched automatically (only a good match is linked).
     */
    suspend fun view(novel: Novel, force: Boolean = false): DetailsView {
        val link = link(novel.id)
        val cache = readCache(novel.id)
        val freshness = NovelDetailsRules.freshness(
            cache != null,
            cache?.details,
            cache?.fetchedAt ?: 0,
            link,
            System.currentTimeMillis(),
        )
        return when (link) {
            DetailsLink.Unlinked -> DetailsView.Unlinked
            is DetailsLink.Linked -> {
                val cached = cache?.details?.takeIf { it.catalog == link.catalog && it.id == link.id }
                if (cached != null && !force && freshness == NovelDetailsRules.Freshness.FRESH) {
                    return DetailsView.Linked(cached, link.manual, stale = false)
                }
                if (cached != null && !force && freshness == NovelDetailsRules.Freshness.STALE) {
                    return DetailsView.Linked(cached, link.manual, stale = true)
                }
                runCatching { fetch(link.catalog, link.id) }.fold(
                    onSuccess = {
                        writeCache(novel.id, it)
                        DetailsView.Linked(it, link.manual, stale = false)
                    },
                    // A failed refresh keeps showing what was cached.
                    onFailure = {
                        if (cached !=
                            null
                        ) {
                            DetailsView.Linked(cached, link.manual, stale = false)
                        } else {
                            DetailsView.Offline
                        }
                    },
                )
            }
            DetailsLink.Unset -> {
                if (!force && freshness == NovelDetailsRules.Freshness.FRESH) return DetailsView.None
                runCatching { autoMatch(novel) }.getOrElse { DetailsView.Offline }
            }
        }
    }

    /** The "Change match" search: results of this kind of entry's catalogs, the likeliest first. */
    suspend fun search(novel: Novel, text: String): DetailsResults {
        val wanted = text.trim()
        if (wanted.isEmpty()) return DetailsResults(emptyList(), emptyList())
        // The entry's author narrows the book catalogs only while the search is still the entry's own title.
        val own = BookCatalogs.normalise(wanted) == BookCatalogs.normalise(novel.title)
        val query = if (own) queryOf(novel) else DetailsQuery(wanted)
        val found = search(Group.ALL, query.title, query.author)
        return found.copy(
            results = found.results.sortedByDescending { NovelDetailsRules.score(query, it) },
        )
    }

    /** Links the chosen catalog entry by hand (never overridden by auto-match) and returns its details. */
    suspend fun choose(novel: Novel, catalog: DetailsCatalog, id: String): DetailsView.Linked {
        val details = fetch(catalog, id)
        writeLink(novel.id, NovelDetailsRules.afterManual(DetailsLink.Linked(catalog, id, manual = true)))
        writeCache(novel.id, details)
        return DetailsView.Linked(details, manual = true, stale = false)
    }

    /** Forgets the link and the cached details; the page does not auto-match again. */
    suspend fun unlink(novel: Novel) {
        writeLink(novel.id, NovelDetailsRules.afterUnlink())
        withContext(Dispatchers.IO) { cacheFile(novel.id).delete() }
    }

    // Covers for "Catalog first"

    private suspend fun readCovers(): Map<String, CoverCacheEntry> = withContext(Dispatchers.IO) {
        runCatching { json.decodeFromString<Map<String, CoverCacheEntry>>(coversFile.readText()) }
            .getOrDefault(emptyMap())
    }

    private suspend fun rememberCover(key: String, cover: String?) = coversLock.withLock {
        val all = readCovers() + (key to CoverCacheEntry(System.currentTimeMillis(), cover))
        withContext(Dispatchers.IO) {
            runCatching {
                coversFile.parentFile?.mkdirs()
                val tmp = File(coversFile.parentFile, "covers.tmp")
                tmp.writeText(json.encodeToString(all))
                tmp.renameTo(coversFile)
            }
        }
    }

    /**
     * The matched catalog cover of a novel of a "Catalog first" source, or null (no match, or the user unlinked). A
     * novel with a details link uses the cached cover of the link; otherwise one lookup (the auto-match rules),
     * remembered per source and url including "no match". Throws when no catalog answered, so it is asked again.
     */
    suspend fun catalogCover(sourceId: Long, url: String, title: String): String? {
        val stored = novels.getBySourceAndUrl(sourceId, url)
        if (stored != null) {
            when (val link = link(stored.id)) {
                DetailsLink.Unlinked -> return null
                is DetailsLink.Linked -> readCache(stored.id)?.details
                    ?.takeIf { it.catalog == link.catalog && it.id == link.id }?.coverUrl?.let { return it }
                DetailsLink.Unset -> Unit
            }
        }
        val key = "$sourceId|$url"
        readCovers()[key]?.takeIf { NovelDetailsRules.coverFresh(it.fetchedAt, System.currentTimeMillis()) }
            ?.let { return it.cover }
        val query = stored?.let(::queryOf) ?: DetailsQuery(title)
        val (best, complete) = bestInGroups(firstGroup(sourceId, stored), query)
        val cover = best?.coverUrl
        // A miss is remembered only when every catalog answered.
        if (cover != null || complete) rememberCover(key, cover)
        return cover
    }

    private companion object {
        const val LIMIT = 10
    }
}
