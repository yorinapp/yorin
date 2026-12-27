package mihon.feature.media.discover.seeall

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.platform.LocalContext
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.discover.CatalogMedia
import mihon.feature.media.discover.CatalogSeason
import mihon.feature.media.discover.CatalogSort
import mihon.feature.media.discover.ui.catalogSubtitle
import mihon.feature.media.discover.ui.formatLabel
import mihon.feature.media.discover.ui.label
import mihon.feature.media.discover.ui.rememberCatalogActions
import mihon.feature.media.stremio.StremioMetaPreview
import mihon.feature.media.stremio.ui.posterFacts
import mihon.feature.media.stremio.ui.stremioAnimeLabel
import mihon.feature.media.stremio.ui.typeLabel
import mihon.feature.media.tracking.tv.TvRec
import mihon.feature.titles.aniListTitle
import shiori.domain.media.model.MediaSources
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.Route

/** One poster of the grid, whatever list it came from. */
data class SeeAllPoster(val key: String, val title: String, val cover: String?, val subtitle: String?)

@Composable
fun seeAllPoster(item: Any): SeeAllPoster = when (item) {
    is CatalogMedia -> SeeAllPoster(
        "anilist:${item.id}",
        aniListTitle(item.title, item.english),
        item.cover,
        catalogSubtitle(item),
    )
    is StremioMetaPreview -> SeeAllPoster(
        "${item.type}:${item.id}",
        item.name,
        item.poster,
        posterFacts(item, anime = stremioAnimeLabel(item)),
    )
    is TvRec -> SeeAllPoster(
        "rec:${item.kind}:${item.traktId ?: item.imdbId ?: item.title}",
        item.title,
        item.poster,
        item.year?.toString(),
    )
    else -> error("Unknown poster: $item")
}

/** Opens a poster the way its row does. */
@Composable
fun rememberSeeAllOpener(originAddon: String?): (Any) -> Unit {
    val appNavigator = LocalAppNavigator.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val catalog = rememberCatalogActions()
    return remember(appNavigator, catalog, originAddon) {
        { item ->
            when (item) {
                is CatalogMedia -> catalog.open(item)
                is StremioMetaPreview -> {
                    originAddon?.let {
                        context.appGraph.mediaPreferences.originAddon("${MediaSources.STREMIO_ID}|${item.ref.url}")
                            .set(it)
                    }
                    appNavigator?.push(
                        Route.MediaDetail(MediaSources.STREMIO_ID, item.ref.url, item.name, item.poster),
                    )
                }
                is TvRec -> scope.launch {
                    val url = context.appGraph.tvRecommendations.withImdb(item).stremioUrl ?: return@launch
                    appNavigator?.push(Route.MediaDetail(MediaSources.STREMIO_ID, url, item.title, item.poster))
                }
            }
        }
    }
}

/** A capsule's name, shown on the phone while nothing is picked and on TV before the value. */
@Composable
fun capsuleName(key: SeeAllCapsule.Key): String = stringResource(
    when (key) {
        SeeAllCapsule.Key.SORT -> MR.strings.see_all_sort
        SeeAllCapsule.Key.KIND -> MR.strings.see_all_type
        SeeAllCapsule.Key.YEAR -> MR.strings.discover_filter_year
        SeeAllCapsule.Key.SEASON -> MR.strings.discover_filter_season
        SeeAllCapsule.Key.FORMAT -> MR.strings.discover_filter_format
        SeeAllCapsule.Key.GENRE -> MR.strings.discover_filter_genre
    },
)

@Composable
fun optionLabel(key: SeeAllCapsule.Key, value: String, option: SeeAllCapsule.Option?): String = when (key) {
    SeeAllCapsule.Key.SORT -> stringResource(
        when (value) {
            CatalogSort.TRENDING_DESC.name -> MR.strings.discover_sort_trending
            CatalogSort.SCORE_DESC.name, "rating" -> MR.strings.discover_sort_score
            CatalogSort.START_DATE_DESC.name -> MR.strings.discover_sort_newest
            else -> MR.strings.discover_sort_popular
        },
    )
    SeeAllCapsule.Key.KIND -> typeLabel(option?.label.orEmpty())
    SeeAllCapsule.Key.YEAR -> if (value.startsWith(SeeAllCapsule.DECADE_PREFIX)) {
        stringResource(MR.strings.see_all_decade, value.drop(1).toInt())
    } else {
        value
    }
    SeeAllCapsule.Key.SEASON -> CatalogSeason.valueOf(value).label()
    SeeAllCapsule.Key.FORMAT -> formatLabel(value)
    SeeAllCapsule.Key.GENRE -> option?.label ?: value
}

@Composable
fun SeeAllCapsule.selectedLabel(): String? = selected?.let { value ->
    optionLabel(key, value, options.firstOrNull { it.value == value })
}
