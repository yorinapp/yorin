package mihon.feature.library

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.manga.components.MangaCover
import eu.kanade.tachiyomi.ui.home.HomeScreen
import eu.kanade.tachiyomi.ui.library.LibrarySettingsViewModel
import eu.kanade.tachiyomi.ui.manga.MangaScreen
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.ui.MediaLibrarySort
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.detail.MediaDetailScreen
import mihon.feature.novels.NovelLibrarySort
import mihon.feature.novels.ui.NovelCover
import mihon.feature.novels.ui.NovelDetailScreen
import mihon.feature.titles.TitleKind
import mihon.feature.titles.displayTitle
import mihon.feature.titles.titleKind
import tachiyomi.domain.library.model.LibrarySort
import tachiyomi.domain.manga.model.asMangaCover
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import kotlin.time.Clock

/** Whether the Recents row is on (Recents menu, off by default). */
@Composable
private fun rememberShowRecentlyAdded(): Boolean {
    val context = LocalContext.current
    val pref = remember { context.appGraph.uiPreferences.showRecentlyAdded }
    val show by pref.collectAsState()
    return show
}

/** The Recents menu entry that turns the row on or off. */
@Composable
fun recentlyAddedToggleAction(): AppBar.OverflowAction {
    val context = LocalContext.current
    val pref = remember { context.appGraph.uiPreferences.showRecentlyAdded }
    val show by pref.collectAsState()
    return AppBar.OverflowAction(
        title = stringResource(if (show) MR.strings.recently_added_hide else MR.strings.recently_added_show),
        onClick = { pref.set(!show) },
    )
}

/** One cover of the row: [cover] draws it at the width it is given. */
private class RecentlyAddedCard(
    val key: String,
    val title: String,
    val addedAt: Long,
    val onOpen: () -> Unit,
    val cover: @Composable (Modifier) -> Unit,
)

/** Recents in Manga mode: nothing shows while no title joined the library in the last 30 days. */
@Composable
fun MangaRecentlyAdded(modifier: Modifier = Modifier) {
    if (!rememberShowRecentlyAdded()) return
    val navigator = LocalNavigator.currentOrThrow
    val scope = rememberCoroutineScope()
    val viewModel = metroViewModel<RecentlyAddedViewModel>()
    val settings = metroViewModel<LibrarySettingsViewModel>()
    val items by viewModel.manga.collectAsStateWithLifecycle(initialValue = emptyList())
    val cards = items.map { item ->
        val manga = item.manga
        RecentlyAddedCard(
            key = "m${manga.id}",
            title = displayTitle(manga.title, TitleKind.MANGA),
            addedAt = manga.favoriteAt?.toEpochMilliseconds() ?: 0,
            onOpen = { navigator.push(MangaScreen(manga.id)) },
            cover = { MangaCover.Book(data = manga.asMangaCover(), modifier = it) },
        )
    }
    RecentlyAddedRow(cards, modifier) {
        settings.setSort(null, LibrarySort.Type.DateAdded, LibrarySort.Direction.Descending)
        scope.launch { HomeScreen.openTab(HomeScreen.Tab.Library()) }
    }
}

/** Recents in Anime or Movies & TV mode. */
@Composable
fun MediaRecentlyAdded(mode: MediaMode, modifier: Modifier = Modifier) {
    if (!rememberShowRecentlyAdded()) return
    val navigator = LocalNavigator.currentOrThrow
    val scope = rememberCoroutineScope()
    val viewModel = metroViewModel<RecentlyAddedViewModel>()
    val preferences = LocalContext.current.appGraph.mediaPreferences
    val items by remember(mode) { viewModel.media(mode) }.collectAsStateWithLifecycle(initialValue = emptyList())
    val cards = items.map { media ->
        RecentlyAddedCard(
            key = "v${media.id}",
            title = displayTitle(media.title, media.titleKind),
            addedAt = media.dateAdded,
            onOpen = { navigator.push(MediaDetailScreen(media.sourceId, media.url, media.title)) },
            cover = { MangaCover.Book(data = media.thumbnailUrl, modifier = it) },
        )
    }
    RecentlyAddedRow(cards, modifier) {
        val display = preferences.libraryDisplay(mode)
        display.sort.set(MediaLibrarySort.DATE_ADDED)
        display.descending.set(false)
        scope.launch { HomeScreen.openTab(HomeScreen.Tab.Library()) }
    }
}

/** Recents in Novels mode. */
@Composable
fun NovelRecentlyAdded(modifier: Modifier = Modifier) {
    if (!rememberShowRecentlyAdded()) return
    val navigator = LocalNavigator.currentOrThrow
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val viewModel = metroViewModel<RecentlyAddedViewModel>()
    val preferences = context.appGraph.novelPreferences
    val items by viewModel.novels.collectAsStateWithLifecycle(initialValue = emptyList())
    val cards = items.map { item ->
        val novel = item.novel
        RecentlyAddedCard(
            key = "n${novel.id}",
            title = novel.title,
            addedAt = novel.dateAdded,
            onOpen = { navigator.push(NovelDetailScreen(novel.id)) },
            cover = { NovelCover(context.appGraph.novelFiles.cover(novel), novel.title, it) },
        )
    }
    RecentlyAddedRow(cards, modifier) {
        preferences.librarySort.set(NovelLibrarySort.DATE_ADDED)
        preferences.librarySortDescending.set(false)
        scope.launch { HomeScreen.openTab(HomeScreen.Tab.Library()) }
    }
}

@Composable
private fun RecentlyAddedRow(cards: List<RecentlyAddedCard>, modifier: Modifier, onSeeAll: () -> Unit) {
    if (cards.isEmpty()) return
    val now = remember(cards) { Clock.System.now().toEpochMilliseconds() }
    Column(modifier.padding(bottom = 8.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = stringResource(MR.strings.recently_added),
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.weight(1f).semantics { heading() },
            )
            Box(
                modifier = Modifier
                    .defaultMinSize(minHeight = 48.dp)
                    .clip(MaterialTheme.shapes.small)
                    .clickable(role = Role.Button, onClick = onSeeAll)
                    .padding(horizontal = 12.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = stringResource(MR.strings.see_all),
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.primary,
                )
            }
        }
        LazyRow(
            contentPadding = PaddingValues(horizontal = 16.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            items(cards, key = { it.key }) { card ->
                Column(
                    modifier = Modifier
                        .width(CARD_WIDTH)
                        .clip(MaterialTheme.shapes.medium)
                        .clickable(role = Role.Button, onClick = card.onOpen),
                ) {
                    card.cover(Modifier.fillMaxWidth())
                    Text(
                        text = card.title,
                        style = MaterialTheme.typography.titleSmall,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(top = 6.dp),
                    )
                    Text(
                        text = addedText(RecentlyAdded.daysAgo(card.addedAt, now)),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

@Composable
private fun addedText(days: Int): String = if (days == 0) {
    stringResource(MR.strings.recently_added_today)
} else {
    pluralStringResource(MR.plurals.recently_added_days_ago, days, days)
}

private val CARD_WIDTH = 104.dp
