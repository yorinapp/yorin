package mihon.feature.account

import android.content.Context
import cafe.adriel.voyager.navigator.Navigator
import mihon.app.di.appGraph
import mihon.feature.media.anilist.AniListAnimeProvider
import shiori.domain.media.model.MediaKind
import shiori.domain.media.model.MediaSources
import yorin.account.SharedItem
import yorin.navigation.Route
import kotlin.time.Clock

/**
 * Opens a recommended title (contract § Friends): on its own source when that is installed, else by external id
 * (AniList for anime, Cinemeta for movies and TV), else the search screen with its title.
 */
object RecommendationOpener {

    /** Where a recommendation lives in this app's databases, when it can be resolved without a choice of source. */
    sealed interface Target {
        data class Manga(val sourceId: Long, val url: String) : Target
        data class Media(val sourceId: Long, val url: String, val kind: MediaKind) : Target
    }

    /** The title [item] points at: its own installed source first, else its AniList or IMDb id; null needs a search. */
    suspend fun resolve(context: Context, kind: String, item: SharedItem): Target? {
        val graph = context.appGraph
        val sourceId = item.sourceId.toLongOrNull()
        if (kind == "manga") {
            return if (sourceId != null && item.url.isNotEmpty() && graph.sourceManager.get(sourceId) != null) {
                Target.Manga(sourceId, item.url)
            } else {
                null
            }
        }
        val mediaKind = when (kind) {
            "anime" -> MediaKind.ANIME
            "movie" -> MediaKind.MOVIE
            "tv" -> MediaKind.TV
            else -> return null
        }
        val installed = sourceId != null && item.url.isNotEmpty() && (
            sourceId == MediaSources.STREMIO_ID ||
                sourceId == MediaSources.ANILIST_ID ||
                graph.mediaSourceManager.installed.value?.containsKey(sourceId) == true
            )
        val anilist = item.externalIds["anilist"]?.toLongOrNull()
        val imdb = item.externalIds["imdb"]?.takeIf { it.startsWith("tt") }
        return when {
            installed -> Target.Media(sourceId!!, item.url, mediaKind)
            kind == "anime" && anilist != null ->
                Target.Media(MediaSources.ANILIST_ID, AniListAnimeProvider.url(anilist), mediaKind)
            (kind == "movie" || kind == "tv") && imdb != null ->
                Target.Media(MediaSources.STREMIO_ID, "${if (kind == "movie") "movie" else "series"}/$imdb", mediaKind)
            else -> null
        }
    }

    /** Whether the recommended title is already in the library (resolved as [open] would). */
    suspend fun inLibrary(context: Context, kind: String, item: SharedItem): Boolean {
        val account = context.appGraph.yorinAccount
        return when (val target = resolve(context, kind, item)) {
            is Target.Manga -> account.mangaSource.title(target.sourceId, target.url)?.favoriteAt != null
            is Target.Media -> account.mediaSource.title(target.sourceId, target.url)?.favorite == true
            null -> false
        }
    }

    /**
     * Adds the title to the library in the default category, as the title page's add does and without a dialog.
     * False when that needs the user: an unresolved title, a duplicate under another source, or no default category.
     */
    suspend fun add(context: Context, kind: String, item: SharedItem): Boolean {
        val graph = context.appGraph
        val account = graph.yorinAccount
        when (val target = resolve(context, kind, item) ?: return false) {
            is Target.Manga -> {
                val manga = account.mangaSource
                val existing = manga.title(target.sourceId, target.url)
                if (existing?.favoriteAt != null) return true
                val title = item.title.ifEmpty { item.url }
                if (manga.titles().any { it.favoriteAt != null && it.title.equals(title, ignoreCase = true) }) {
                    return false
                }
                val categories = graph.getCategories.await()
                val defaultId = graph.libraryPreferences.defaultCategory.get().toLong()
                val category = categories.find { it.id == defaultId }
                val categoryIds = when {
                    category != null -> listOf(category.id)
                    defaultId == 0L || categories.isEmpty() -> emptyList()
                    else -> return false
                }
                val now = Clock.System.now()
                val id = if (existing != null) {
                    manga.setFavorite(existing.id, now)
                    existing.id
                } else {
                    manga.insert(target.sourceId, target.url, title, item.cover, now)
                }
                manga.setCategories(id, categoryIds)
            }
            is Target.Media -> {
                val media = account.mediaSource
                val existing = media.title(target.sourceId, target.url)
                if (existing?.favorite == true) return true
                val now = System.currentTimeMillis()
                val id = if (existing != null) {
                    media.setFavorite(existing.id, true, now)
                    existing.id
                } else {
                    media.insert(target.kind.value, target.sourceId, target.url, item.title, item.cover, now)
                }
                item.externalIds["anilist"]?.let { media.addExternalId(id, "anilist", it) }
                item.externalIds["imdb"]?.let { media.addExternalId(id, "imdb", it) }
            }
        }
        return true
    }

    suspend fun open(context: Context, navigator: Navigator, kind: String, item: SharedItem) {
        val graph = context.appGraph
        val manga = graph.yorinAccount.mangaSource
        when (val target = resolve(context, kind, item)) {
            is Target.Manga -> {
                val id = manga.title(target.sourceId, target.url)?.id
                    ?: manga.insert(target.sourceId, target.url, item.title.ifEmpty { item.url }, item.cover, null)
                navigator.push(graph.routeRegistry.resolve(Route.MangaDetail(id, fromSource = true)))
            }
            is Target.Media -> navigator.push(
                graph.routeRegistry.resolve(Route.MediaDetail(target.sourceId, target.url, item.title, item.cover)),
            )
            null -> navigator.push(graph.routeRegistry.resolve(Route.GlobalSearch(item.title)))
        }
    }
}
