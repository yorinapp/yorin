package mihon.feature.tv

import android.app.Application
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.isFocused
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.requestFocus
import androidx.compose.ui.unit.dp
import androidx.tv.material3.DrawerValue
import androidx.tv.material3.Icon
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.ModalNavigationDrawer
import androidx.tv.material3.NavigationDrawerItem
import androidx.tv.material3.NavigationDrawerItemDefaults
import androidx.tv.material3.Text
import androidx.tv.material3.rememberDrawerState
import com.github.takahirom.roborazzi.ExperimentalRoborazziApi
import com.github.takahirom.roborazzi.captureRoboImage
import com.github.takahirom.roborazzi.captureScreenRoboImage
import eu.kanade.domain.ui.UiPreferences
import eu.kanade.tachiyomi.data.download.model.Download
import eu.kanade.tachiyomi.source.model.Filter
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.ui.manga.ChapterList
import io.mockk.every
import io.mockk.mockk
import mihon.app.di.FeatureRuntimeGraph
import mihon.core.metro.GraphProvider
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Explore
import mihon.icons.materialsymbols.rounded.MoreHoriz
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import tachiyomi.domain.chapter.model.Chapter
import tachiyomi.domain.manga.model.Manga
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.core.capabilities.DeviceCapabilities
import yorin.designsystem.theme.YorinFocusTokens
import yorin.designsystem.theme.YorinTheme
import yorin.shell.tv.TvArtworkFixtures
import kotlin.time.Instant

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w1280dp-h720dp-xhdpi", application = TvVisualSuiteScreenshotTest.VisualTestApp::class)
class TvVisualSuiteScreenshotTest {

    class VisualTestApp : Application(), GraphProvider<FeatureRuntimeGraph> {
        override val graph: FeatureRuntimeGraph by lazy {
            val prefs = mockk<UiPreferences>(relaxed = true) {
                every { relativeTime.get() } returns true
                every { dateFormat.get() } returns ""
            }
            mockk<FeatureRuntimeGraph>(relaxed = true) {
                every { uiPreferences } returns prefs
            }
        }
    }

    @get:Rule
    val compose = createComposeRule()

    private fun tv(
        inShell: Boolean = true,
        content: @Composable () -> Unit,
    ) {
        compose.setContent {
            YorinTheme(DeviceCapabilities.TvDefault, darkColorScheme()) {
                TvTheme {
                    val mode = LocalInputModeManager.current
                    LaunchedEffect(mode) { mode.requestInputMode(InputMode.Keyboard) }
                    val start = if (inShell) 104.dp else YorinFocusTokens.SafeHorizontal
                    CompositionLocalProvider(LocalTvContentStart provides start) {
                        Box(Modifier.fillMaxSize().background(TvBackground)) {
                            content()
                        }
                    }
                }
            }
        }
    }

    private fun settleAndCapture(name: String) {
        compose.mainClock.advanceTimeBy(600)
        compose.waitForIdle()
        compose.onRoot().captureRoboImage("src/test/snapshots/images/$name.png")
    }

    @OptIn(ExperimentalRoborazziApi::class)
    private fun settleAndCaptureScreen(name: String) {
        compose.mainClock.advanceTimeBy(600)
        compose.waitForIdle()
        captureScreenRoboImage("src/test/snapshots/images/$name.png")
    }

    private fun press(key: Key, times: Int = 1) {
        repeat(times) {
            compose.onRoot().performKeyInput { pressKey(key) }
            compose.mainClock.advanceTimeBy(180)
            compose.waitForIdle()
        }
    }

    private fun cinemaItems(): List<TvItem> = TvArtworkFixtures.CinemaPalettes.mapIndexed { idx, p ->
        TvItem(
            key = "cinema:${p.seed}",
            title = p.title,
            image = TvArtworkFixtures.poster(p),
            backdrop = TvArtworkFixtures.backdrop(p),
            meta = "${p.subtitle}  ·  Sci-Fi, Drama  ·  ★ 8.${9 - idx}",
            description = "A sweeping 10-foot cinema showcase framed for living-room viewing with remote-first focus.",
            progress = if (idx % 2 == 0) 0.48f else null,
            accent = when (idx % 3) {
                0 -> TvAccents.Anime
                1 -> TvAccents.Shows
                else -> TvAccents.Movies
            },
            eyebrow = if (idx == 0) "Continue watching" else "Featured",
            onPlay = {},
            onClick = {},
        )
    }

    private fun cinemaStills(): List<TvItem> = TvArtworkFixtures.CinemaPalettes.take(5).mapIndexed { idx, p ->
        TvItem(
            key = "still:${p.seed}",
            title = p.title,
            image = TvArtworkFixtures.still(p),
            backdrop = TvArtworkFixtures.backdrop(p),
            meta = "S1 E${idx + 3}  ·  24m left",
            progress = 0.25f + idx * 0.14f,
            accent = if (idx % 2 == 0) TvAccents.Anime else TvAccents.Shows,
            onClick = {},
        )
    }

    private fun mangaItems(): List<TvItem> = TvArtworkFixtures.MangaPalettes.mapIndexed { idx, p ->
        TvItem(
            key = "manga:${p.seed}",
            title = p.title,
            image = TvArtworkFixtures.poster(p),
            backdrop = TvArtworkFixtures.backdrop(p),
            meta = "${p.subtitle}  ·  ${(idx * 5 + 3) % 19 + 1} unread  ·  Ongoing",
            description = "A quiet, artwork-forward manga showcase with crisp focus and instant chapter resumption.",
            accent = TvAccents.Manga,
            eyebrow = if (idx < 2) "Continue reading" else "Recent updates",
            badge = "${(idx * 7 + 4) % 24 + 1}",
            playLabel = if (idx < 2) "Continue" else "Read",
            onPlay = {},
            onClick = {},
        )
    }

    private fun sampleChapters(): List<ChapterList.Item> {
        val now = System.currentTimeMillis()
        return (1..24).map { num ->
            val read = num <= 14
            val inProgress = num == 15
            val chapter = Chapter.create().copy(
                id = num.toLong(),
                mangaId = 1L,
                url = "/ch/$num",
                name = "Chapter $num: " + when (num % 4) {
                    0 -> "The Crimson Blade"
                    1 -> "Echoes of Ash"
                    2 -> "Under the Lantern Moon"
                    else -> "Threshold of Dawn"
                },
                chapterNumber = num.toDouble(),
                dateUpload = Instant.fromEpochMilliseconds(now - (25L - num) * 86_400_000L),
                read = read,
                bookmark = num == 15 || num == 18,
                lastPageRead = if (inProgress) 11 else 0,
                scanlator = if (num % 3 == 0) "Kagura Scans" else "Official",
            )
            ChapterList.Item(
                chapter = chapter,
                downloadState = when {
                    num in 15..17 -> Download.State.DOWNLOADED
                    num == 18 -> Download.State.DOWNLOADING
                    else -> Download.State.NOT_DOWNLOADED
                },
                selected = false,
            )
        }
    }

    @Test
    fun cinemaHomeHeroAndEdgeFocusStress() {
        val hero = cinemaItems().take(3)
        val stills = cinemaStills()
        val posters = cinemaItems()
        val popular = posters.reversed()

        fun assertFocusedCard(item: TvItem) {
            compose.onNode(hasContentDescription("${item.title}, ${item.meta}") and isFocused()).assertIsFocused()
        }

        tv {
            TvBrowse(
                hero = hero,
                rows = listOf(
                    TvRowData("continue", "Continue watching", stills, wide = true),
                    TvRowData("trending", "Trending anime", posters),
                    TvRowData("popular", "Popular movies", popular),
                ),
            )
        }
        compose.mainClock.advanceTimeBy(200)
        compose.waitForIdle()
        assertFocusedCard(stills.first())
        settleAndCapture("tv-cinema-home-hero")

        press(Key.DirectionDown)
        assertFocusedCard(posters.first())
        settleAndCapture("tv-cinema-row-first-card")

        press(Key.DirectionRight, times = posters.size - 1)
        assertFocusedCard(posters.last())
        settleAndCapture("tv-cinema-row-last-card")

        press(Key.DirectionDown)
        assertFocusedCard(popular.last())
        settleAndCapture("tv-cinema-bottom-row")
    }

    @Test
    fun mangaLibraryCinemaHeroAndRow() {
        val manga = mangaItems()
        tv {
            TvBrowse(
                hero = manga.take(4),
                rows = listOf(
                    TvRowData("reading", "Continue reading", manga.take(6)),
                    TvRowData("updates", "Recent updates", manga.drop(2)),
                    TvRowData("cat:reading", "Reading", manga),
                    TvRowData("cat:favorites", "Favorites", manga.reversed()),
                ),
                heroExtraActions = {
                    TvButton(
                        stringResource(
                            MR.strings.tvui_browse_sources,
                        ),
                        MaterialSymbols.Rounded.Explore,
                        onClick = {
                        },
                    )
                    TvButton(stringResource(MR.strings.label_more), MaterialSymbols.Rounded.MoreHoriz, onClick = {})
                },
            )
        }
        compose.onNodeWithText("Continue").requestFocus()
        settleAndCapture("tv-manga-library-hero")

        press(Key.DirectionDown)
        settleAndCapture("tv-manga-library-row-focus")
    }

    @Test
    fun mangaBrowseCinemaSpotlight() {
        val manga = mangaItems()
        tv(inShell = false) {
            var focused by remember { mutableStateOf<TvItem?>(manga.first()) }
            TvMangaBrowseBody(
                sourceName = "MangaDex",
                sourceLang = "en",
                modeLabel = "Popular",
                focusedItem = focused,
                items = manga + manga.reversed().map {
                    TvItem(
                        key = "${it.key}:2",
                        title = it.title,
                        image = it.image,
                        backdrop = it.backdrop,
                        meta = it.meta,
                        accent = TvAccents.Manga,
                        onClick = {},
                    )
                },
                filtered = true,
                onFocus = { focused = it },
                onLatest = {},
                onSwitchSource = {},
                onFilter = {},
                onSettings = {},
            )
        }
        settleAndCapture("tv-manga-browse-focused")
    }

    @Test
    fun mangaTitleCinemaHeroAndChapters() {
        val palette = TvArtworkFixtures.MangaPalettes.first()
        val chapters = sampleChapters()
        val recs = mangaItems().drop(1)
        tv(inShell = false) {
            TvMangaTitleShowcase(
                title = "Kagurabachi",
                cover = TvArtworkFixtures.poster(palette),
                facts = "Takeru Hokazono  ·  Ongoing  ·  24 chapters",
                genres = listOf("Action", "Fantasy", "Supernatural", "Shounen"),
                description = "Young Chihiro spends his days training under his famous swordsmith father. " +
                    "One day he hopes to become a great sword-maker himself, until tragedy strikes and " +
                    "six enchanted blades are stolen.",
                notes = "",
                sourceName = "MangaDex",
                favorite = true,
                readLabel = "Continue · Ch. 15",
                chapters = chapters,
                unreadCount = 10,
                totalChapterCount = chapters.size,
                suggestions = { TvRow(TvRowData("more", "More like this", recs), onFocus = {}) },
                nextChapterId = 15L,
                actions = TvMangaTitleActions(onDownload = {}),
            )
        }
        settleAndCapture("tv-manga-title-hero")

        press(Key.DirectionDown)
        settleAndCapture("tv-manga-title-chapter-card")
    }

    @Test
    fun mangaChaptersSidePanel() {
        val palette = TvArtworkFixtures.MangaPalettes[1]
        val chapters = sampleChapters()
        val manga = Manga.create().copy(id = 1L, title = "Frieren: Beyond Journey's End")
        tv(inShell = false) {
            Box(Modifier.fillMaxSize()) {
                TvBackdrop(
                    TvItem(
                        "bg",
                        palette.title,
                        TvArtworkFixtures.poster(
                            palette,
                        ),
                        TvArtworkFixtures.backdrop(palette),
                        onClick = {
                        },
                    ),
                )
                TvChaptersSidePanel(
                    manga = manga,
                    chapters = chapters,
                    nextChapterId = 15L,
                    filterActive = true,
                    canDownload = true,
                    downloadProgress = { 62 },
                    onFilter = {},
                    onSort = {},
                    onChapterClick = {},
                    onMenu = {},
                    onDismissRequest = {},
                )
            }
        }
        settleAndCaptureScreen("tv-manga-chapters-panel")
    }

    @Test
    fun sourceFiltersSidePanel() {
        val palette = TvArtworkFixtures.MangaPalettes[2]
        val filters = FilterList(
            object : Filter.Header("Content") {},
            object : Filter.CheckBox("Completed only", true) {},
            object : Filter.TriState("Action") {}.apply { state = Filter.TriState.STATE_INCLUDE },
            object : Filter.TriState("Horror") {}.apply { state = Filter.TriState.STATE_EXCLUDE },
            object : Filter.Separator() {},
            object : Filter.Select<String>("Demographic", arrayOf("All", "Shounen", "Seinen", "Shoujo"), 2) {},
            object : Filter.Sort("Sort by", arrayOf("Popular", "Latest", "Rating"), Selection(0, false)) {},
        )
        tv(inShell = false) {
            Box(Modifier.fillMaxSize()) {
                TvBackdrop(
                    TvItem(
                        "bg",
                        palette.title,
                        TvArtworkFixtures.poster(
                            palette,
                        ),
                        TvArtworkFixtures.backdrop(palette),
                        onClick = {
                        },
                    ),
                )
                TvSourceFilters(
                    filters = filters,
                    onUpdate = {},
                    onReset = {},
                    onApply = {},
                    onDismissRequest = {},
                )
            }
        }
        settleAndCaptureScreen("tv-source-filters-panel")
    }

    @Test
    fun mangaHistoryCinemaShelves() {
        val manga = mangaItems()
        val today = manga.take(5).mapIndexed { i, item ->
            TvItem(
                key = "today:${item.key}",
                title = item.title,
                image = item.image,
                backdrop = item.backdrop,
                meta = "Ch. ${64 - i * 4}  ·  21:1${5 - i}",
                badge = "Ch. ${64 - i * 4}",
                accent = TvAccents.Manga,
                onClick = {},
            )
        }
        val yesterday = manga.drop(3).mapIndexed { i, item ->
            TvItem(
                key = "yest:${item.key}",
                title = item.title,
                image = item.image,
                backdrop = item.backdrop,
                meta = "Ch. ${120 + i * 3}  ·  Yesterday",
                badge = "Ch. ${120 + i * 3}",
                accent = TvAccents.Manga,
                onClick = {},
            )
        }
        tv(inShell = false) {
            TvMangaHistoryContent(
                rows = listOf(
                    TvRowData("today", "Today", today),
                    TvRowData("yesterday", "Yesterday", yesterday),
                ),
                isEmpty = false,
                onClearHistory = {},
            )
        }
        settleAndCapture("tv-manga-history")
    }

    @Test
    fun downloadQueueCinemaCards() {
        val palettes = TvArtworkFixtures.MangaPalettes
        val sections = listOf(
            TvDownloadSectionData(
                id = 1L,
                name = "MangaDex",
                downloads = listOf(
                    TvDownloadCardData(
                        id = 101L,
                        mangaTitle = "Kagurabachi",
                        chapterName = "Chapter 65: Enten",
                        cover = TvArtworkFixtures.poster(palettes[0]),
                        detail = "14 / 22 pages",
                        progress = 0.64f,
                        isError = false,
                    ),
                    TvDownloadCardData(
                        id = 102L,
                        mangaTitle = "Frieren: Beyond Journey's End",
                        chapterName = "Chapter 139: Golden Land",
                        cover = TvArtworkFixtures.poster(palettes[1]),
                        detail = "Queued",
                        progress = 0f,
                        isError = false,
                    ),
                    TvDownloadCardData(
                        id = 103L,
                        mangaTitle = "Vinland Saga",
                        chapterName = "Chapter 217: Thousand-Year Voyage",
                        cover = TvArtworkFixtures.poster(palettes[3]),
                        detail = "Error",
                        progress = null,
                        isError = true,
                    ),
                ),
            ),
        )
        tv(inShell = false) {
            TvDownloadQueueContent(
                sections = sections,
                running = true,
                onToggle = {},
                onCancelAll = {},
                onActions = {},
            )
        }
        press(Key.DirectionDown)
        settleAndCapture("tv-download-queue")
    }

    @Test
    fun findElsewhereAndSearchCinema() {
        val manga = mangaItems()
        val cinema = cinemaItems()
        tv {
            TvBrowse(
                hero = emptyList(),
                rows = listOf(
                    TvRowData("src:md", "MangaDex", manga.take(5)),
                    TvRowData("src:mp", "MangaPark", manga.drop(2)),
                    TvRowData("src:an", "Anime", cinema.take(5)),
                ),
                requestFocus = false,
                header = {
                    Column {
                        TvSearchField(
                            query = "Kagurabachi",
                            onQuery = {},
                            onSubmit = {},
                            hint = "Search",
                            focusOnOpen = false,
                        )
                        TvChips(
                            options = listOf(
                                "all" to "Everything",
                                "anime" to "Anime",
                                "movies" to "Movies & TV",
                                "manga" to "Manga",
                            ),
                            selected = "manga",
                            onSelect = {},
                        )
                    }
                },
            )
        }
        compose.onNodeWithText("Manga").requestFocus()
        settleAndCapture("tv-search-results")
    }

    @Test
    fun findElsewhereCinemaHeaderAndRows() {
        val manga = mangaItems()
        tv(inShell = false) {
            TvBrowse(
                hero = emptyList(),
                rows = listOf(
                    TvRowData("src:md", "MangaDex", manga.take(5)),
                    TvRowData("src:bk", "Bato.to", manga.drop(2)),
                ),
                requestFocus = false,
                header = {
                    Column {
                        Column(
                            Modifier.padding(
                                start = LocalTvContentStart.current,
                                end = YorinFocusTokens.SafeHorizontal,
                                bottom = 10.dp,
                            ),
                        ) {
                            Text(
                                stringResource(MR.strings.continue_on_missing_find).uppercase(),
                                style = TvEyebrow,
                                color = TvAccents.Manga,
                            )
                            Text(
                                "Kagurabachi",
                                style = MaterialTheme.typography.headlineSmall,
                                modifier = Modifier.padding(top = 4.dp),
                            )
                        }
                        TvSearchField(
                            query = "Kagurabachi",
                            onQuery = {},
                            onSubmit = {},
                            hint = stringResource(MR.strings.continue_on_missing_find),
                            focusOnOpen = false,
                        )
                    }
                },
            )
        }
        press(Key.DirectionDown)
        settleAndCapture("tv-find-elsewhere")
    }

    @Test
    fun sideRailFocusedOverCinema() {
        val manga = mangaItems()
        tv(inShell = false) {
            val drawerState = rememberDrawerState(DrawerValue.Open)
            val mangaFocus = remember { FocusRequester() }
            LaunchedEffect(Unit) { runCatching { mangaFocus.requestFocus() } }
            ModalNavigationDrawer(
                drawerState = drawerState,
                scrimBrush = Brush.horizontalGradient(
                    listOf(Color.Black.copy(alpha = 0.88f), Color.Black.copy(alpha = 0.25f)),
                ),
                drawerContent = {
                    Column(
                        modifier = Modifier
                            .fillMaxHeight()
                            .background(
                                Brush.horizontalGradient(
                                    0f to MaterialTheme.colorScheme.surface.copy(alpha = 0.96f),
                                    0.78f to MaterialTheme.colorScheme.surface.copy(alpha = 0.82f),
                                    1f to Color.Transparent,
                                ),
                            )
                            .padding(
                                start = 20.dp,
                                end = 12.dp,
                                top = YorinFocusTokens.SafeVertical,
                                bottom = YorinFocusTokens.SafeVertical,
                            ),
                        verticalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterVertically),
                    ) {
                        TvSection.entries.forEach { section ->
                            NavigationDrawerItem(
                                selected = section == TvSection.MANGA,
                                onClick = {},
                                leadingContent = { Icon(section.icon, contentDescription = null) },
                                modifier = if (section ==
                                    TvSection.MANGA
                                ) {
                                    Modifier.focusRequester(mangaFocus)
                                } else {
                                    Modifier
                                },
                                scale = NavigationDrawerItemDefaults.scale(focusedScale = 1.05f),
                                colors = NavigationDrawerItemDefaults.colors(
                                    inactiveContentColor = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.6f),
                                    selectedContainerColor = (section.accent ?: MaterialTheme.colorScheme.primary).copy(
                                        alpha = 0.3f,
                                    ),
                                    selectedContentColor = MaterialTheme.colorScheme.onSurface,
                                ),
                            ) {
                                Text(stringResource(section.label), style = MaterialTheme.typography.titleMedium)
                            }
                        }
                    }
                },
            ) {
                CompositionLocalProvider(LocalTvContentStart provides 104.dp) {
                    TvBrowse(
                        hero = manga.take(2),
                        rows = listOf(TvRowData("reading", "Continue reading", manga.take(5))),
                        requestFocus = false,
                    )
                }
            }
        }
        settleAndCapture("tv-side-rail-focused")
    }
}
