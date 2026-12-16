package mihon.feature.media.discover.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.platform.LocalContext
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.currentOrThrow
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.anilist.AniListAnimeProvider
import mihon.feature.media.discover.CatalogMedia
import mihon.feature.media.discover.PlanResult
import mihon.feature.media.ui.detail.MediaDetailScreen
import shiori.domain.media.model.MediaSources
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import eu.kanade.tachiyomi.util.system.toast as showToast

/** What tapping a catalog title does, and "Add to Plan to watch". */
class CatalogActions(val open: (CatalogMedia) -> Unit, val addToPlan: (CatalogMedia) -> Unit)

/** Where tapping an AniList title goes: the AniList-backed title page, which finds its sources itself. */
data class CatalogOpenTarget(val sourceId: Long, val url: String, val title: String, val cover: String?) {
    companion object {
        /** The one route every list takes (Discover rows, View all, schedule, recommendations, Search). */
        fun of(media: CatalogMedia, englishTitles: Boolean) = CatalogOpenTarget(
            MediaSources.ANILIST_ID,
            AniListAnimeProvider.url(media.id.toLong()),
            AniListAnimeProvider.displayTitle(media, englishTitles),
            media.cover,
        )
    }
}

/** Opens [media] exactly as Search does. */
fun Navigator.openCatalogTitle(media: CatalogMedia, englishTitles: Boolean) {
    val target = CatalogOpenTarget.of(media, englishTitles)
    push(MediaDetailScreen(target.sourceId, target.url, target.title, target.cover))
}

/** Tapping an AniList title opens the same AniList-backed detail page Search opens. */
@Composable
fun rememberCatalogActions(): CatalogActions {
    val navigator = LocalNavigator.currentOrThrow
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    return remember(navigator) {
        CatalogActions(
            open = { navigator.openCatalogTitle(it, context.appGraph.libraryPreferences.englishTitles.get()) },
            addToPlan = { media ->
                scope.launch {
                    val result = try {
                        context.appGraph.catalogLibrary.addToPlanToWatch(media)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        PlanResult.NOT_FOUND
                    }
                    context.showToast(context.stringResource(planMessage(result), media.title))
                }
            },
        )
    }
}

fun planMessage(result: PlanResult) = when (result) {
    PlanResult.ADDED -> MR.strings.discover_added_plan
    PlanResult.ADDED_ON_ANILIST -> MR.strings.discover_added_anilist
    PlanResult.ALREADY -> MR.strings.discover_already_in_library
    PlanResult.NOT_FOUND -> MR.strings.discover_not_found_plan
}
