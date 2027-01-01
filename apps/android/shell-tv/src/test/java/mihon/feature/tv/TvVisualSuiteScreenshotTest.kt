package mihon.feature.tv

import android.app.Application
import android.content.Context
import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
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
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.isFocused
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.requestFocus
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.map.Mapper
import coil3.request.Options
import com.github.takahirom.roborazzi.ExperimentalRoborazziApi
import com.github.takahirom.roborazzi.captureRoboImage
import com.github.takahirom.roborazzi.captureScreenRoboImage
import eu.kanade.domain.ui.UiPreferences
import eu.kanade.presentation.player.PlayerSheetActions
import eu.kanade.presentation.player.TvNextEpisodeOverlay
import eu.kanade.presentation.player.TvSubtitlesAudioPanel
import eu.kanade.tachiyomi.data.download.model.Download
import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import eu.kanade.tachiyomi.source.model.Filter
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.ui.manga.ChapterList
import eu.kanade.tachiyomi.ui.player.PlayerEpisode
import eu.kanade.tachiyomi.ui.player.PlayerState
import eu.kanade.tachiyomi.ui.player.SubtitleOption
import eu.kanade.tachiyomi.ui.player.SubtitleOrigin
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.Dispatchers
import mihon.app.di.FeatureRuntimeGraph
import mihon.core.metro.GraphProvider
import mihon.feature.media.core.CinemetaMeta
import mihon.feature.media.core.SubtitleRef
import mihon.feature.media.discover.Loadable
import mihon.feature.media.tracking.SyncMeta
import mihon.feature.media.tracking.SyncState
import mihon.feature.media.tracking.TrackRow
import mihon.feature.media.tracking.TrackerScope
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.detail.EpisodeRow
import mihon.feature.media.ui.detail.MediaDetailViewModel
import mihon.feature.media.ui.detail.ShowInfo
import mihon.feature.media.ui.search.SearchScope
import mihon.feature.sources.browse.BrowseEntry
import mihon.feature.sources.browse.BrowseTarget
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Explore
import mihon.icons.materialsymbols.rounded.MoreHoriz
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import shiori.domain.media.model.Media
import shiori.domain.media.model.MediaKind
import shiori.domain.media.model.MediaTrack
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

    class VisualTestApp : Application(), GraphProvider<FeatureRuntimeGraph>, SingletonImageLoader.Factory {
        override fun newImageLoader(context: Context): ImageLoader {
            // Title and episode models accept only URL strings, not fixture bitmaps.
            val artwork = object : Mapper<String, Bitmap> {
                override fun map(data: String, options: Options): Bitmap? {
                    val index = data.substringAfter(':').toIntOrNull() ?: return null
                    val palette = TvArtworkFixtures.CinemaPalettes.getOrNull(index) ?: return null
                    return when (data.substringBefore(':')) {
                        "backdrop" -> TvArtworkFixtures.backdrop(palette)
                        "still" -> TvArtworkFixtures.still(palette)
                        else -> null
                    }
                }
            }
            return ImageLoader.Builder(context)
                .components { add(artwork) }
                .coroutineContext(Dispatchers.Main.immediate)
                .build()
        }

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

    private fun onboarding(step: TvOnboardingStep) {
        tv(inShell = false) {
            TvOnboardingShowcase(
                step = step,
                selectedModes = setOf(MediaMode.ANIME, MediaMode.MOVIES_TV),
            )
        }
    }

    @Test
    fun onboardingWelcome() {
        onboarding(TvOnboardingStep.WELCOME)
        settleAndCapture("tv-onboarding-welcome")
    }

    @Test
    fun onboardingModes() {
        onboarding(TvOnboardingStep.MODES)
        settleAndCapture("tv-onboarding-modes")
    }

    @Test
    fun onboardingSources() {
        onboarding(TvOnboardingStep.SOURCES)
        settleAndCapture("tv-onboarding-sources")
    }

    private fun home(mode: MediaMode, expanded: Boolean = false) {
        val reading = mode == MediaMode.MANGA
        val anime = mode == MediaMode.ANIME
        val posters = when (mode) {
            MediaMode.MANGA -> mangaItems()
            MediaMode.ANIME -> animeItems()
            else -> cinemaItems().drop(1)
        }
        val lead = posters.first()
        val action = if (reading) "Continue" else "Resume"
        val hero = TvItem(
            key = lead.key,
            title = when (mode) {
                MediaMode.MANGA -> "Kagurabachi"
                MediaMode.ANIME -> "Cyberpunk: Edgerunners"
                else -> "Dune: Part Two"
            },
            image = lead.image,
            backdrop = lead.backdrop,
            meta = when (mode) {
                MediaMode.MANGA -> "Ch. 64  ·  Action, Fantasy  ·  5 unread"
                MediaMode.ANIME -> "2022  ·  S1 E4  ·  Sci-Fi, Action  ·  ★ 8.3"
                else -> "2024  ·  2h 46m  ·  Sci-Fi, Adventure  ·  ★ 8.5"
            },
            description = when (mode) {
                MediaMode.MANGA -> "Chihiro follows the trail of six stolen blades, each forged by his father."
                MediaMode.ANIME -> "In Night City, a street kid with a military implant joins a crew of mercenaries."
                else -> "Paul joins Chani and the Fremen as he seeks justice for the fall of House Atreides."
            },
            eyebrow = if (reading) "Continue reading" else "Continue watching",
            playLabel = action,
            onPlay = {},
            onClick = {},
        )
        val rows = when {
            reading -> listOf(
                TvRowData("reading", "Continue reading", posters),
                TvRowData("updates", "Recent updates", posters.reversed()),
            )
            anime -> listOf(
                TvRowData("watching", "Continue watching", animeItems(wide = true), wide = true),
                TvRowData("trending", "Trending anime", posters),
            )
            else -> listOf(
                TvRowData("popular", "Popular movies & TV", posters),
                TvRowData("watching", "Continue watching", cinemaStills().drop(2), wide = true),
            )
        }
        tv {
            TvNavigationRailShowcase(expanded, mode, TvSection.HOME) {
                TvBrowse(hero = listOf(hero) + posters.drop(1).take(3), rows = rows, requestFocus = false)
            }
        }
        if (!expanded) compose.onNodeWithText(action).requestFocus()
    }

    @Test
    fun animeHome() {
        home(MediaMode.ANIME)
        settleAndCapture("tv-home-anime")
    }

    @Test
    fun menuOpen() {
        home(MediaMode.ANIME, expanded = true)
        settleAndCapture("tv-menu-open")
    }

    @Test
    fun moviesHome() {
        home(MediaMode.MOVIES_TV)
        settleAndCapture("tv-home-movies")
    }

    @Test
    fun mangaHome() {
        home(MediaMode.MANGA)
        settleAndCapture("tv-home-manga")
    }

    @Test
    fun sideRailFocusedOverCinema() {
        home(MediaMode.MANGA, expanded = true)
        settleAndCapture("tv-side-rail-focused")
    }

    private fun animeItems(wide: Boolean = false): List<TvItem> {
        val titles = listOf(
            "Cyberpunk", "Pluto", "Samurai 7", "Cowboy Bebop", "Your Name", "Akira", "Spy x Family",
            "Frieren", "Berserk", "Vinland Saga", "Dandadan", "Dungeon Meshi", "Mob Psycho", "Monster",
        )
        val palettes = TvArtworkFixtures.CinemaPalettes + TvArtworkFixtures.MangaPalettes
        return (if (wide) titles.take(4) else titles).mapIndexed { i, title ->
            val palette = palettes[i].copy(seed = 100 + i, title = title.uppercase(), subtitle = "Anime")
            TvItem(
                key = "anime:${palette.seed}",
                title = title,
                image = if (wide) TvArtworkFixtures.still(palette) else TvArtworkFixtures.poster(palette),
                backdrop = TvArtworkFixtures.backdrop(palette),
                meta = if (wide) "S1 E${i + 4}  ·  ${15 - i * 3}m left" else null,
                accent = TvAccents.Anime,
                progress = if (wide) 0.38f + i * 0.12f else null,
                onClick = {},
            )
        }
    }

    private fun titleState(movie: Boolean = false): MediaDetailViewModel.State {
        val palette = TvArtworkFixtures.CinemaPalettes[if (movie) 1 else 0]
        val title = if (movie) "Dune: Part Two" else "Cyberpunk: Edgerunners"
        val names = if (movie) {
            listOf(title)
        } else {
            listOf(
                "Let You Down", "Like a Boy", "Smooth Criminal", "Lucky You", "All Eyez on Me",
                "Girl on Fire", "Stronger", "Stay", "Humanity", "My Moon My Man",
            )
        }
        val episodes = names.mapIndexed { i, name ->
            EpisodeRow(
                url = "/episode/${i + 1}",
                number = i + 1.0,
                season = 1.0,
                title = name,
                still = "still:${i % TvArtworkFixtures.CinemaPalettes.size}",
                durationMs = if (movie) 9_960_000L else 1_440_000L,
                positionMs = when {
                    movie -> 3_600_000L
                    i == 3 -> 540_000L
                    else -> 0L
                },
                seen = !movie && i < 3,
                filler = false,
                id = i + 1L,
            )
        }
        val metadata = CinemetaMeta(
            imdbId = if (movie) "tt15239678" else "tt12590266",
            cast = emptyList(),
            directors = listOf(if (movie) "Denis Villeneuve" else "Hiroyuki Imaishi"),
            writers = emptyList(),
            genres = if (movie) listOf("Sci-Fi", "Adventure") else listOf("Animation", "Action", "Sci-Fi"),
            imdbRating = if (movie) 8.5 else 8.3,
            runtime = if (movie) "2h 46m" else "24m",
            releaseInfo = palette.subtitle,
            country = if (movie) "US" else "Japan",
            awards = null,
            background = if (movie) "backdrop:1" else "backdrop:0",
            videos = emptyMap(),
        )
        return MediaDetailViewModel.State(
            loading = false,
            media = Media.create(1L, "/title/${palette.seed}", title).copy(
                kind = if (movie) MediaKind.MOVIE else MediaKind.ANIME,
                description = if (movie) {
                    "Paul Atreides unites with Chani and the Fremen as he seeks revenge against the " +
                        "conspirators who destroyed his family."
                } else {
                    "A street kid tries to survive in a city obsessed with technology and body modification. " +
                        "With everything to lose, he chooses the life of an edgerunner."
                },
                favorite = !movie,
            ),
            episodes = episodes,
            sourceName = if (movie) "Plex" else "Crunchyroll",
            dubAvailable = !movie,
            info = ShowInfo(cinemeta = metadata),
        )
    }

    @Test
    fun showTitle() {
        val state = titleState()
        tv(inShell = false) { TvTitleShowcase(state) }
        settleAndCapture("tv-title-show")
    }

    @Test
    fun movieTitle() {
        val state = titleState(movie = true)
        val similar = cinemaItems().filterNot { it.title == "DUNE: PART TWO" }
        tv(inShell = false) {
            TvTitleShowcase(
                state = state,
                suggestions = { TvRow(TvRowData("similar", "More like this", similar), onFocus = {}) },
            )
        }
        settleAndCapture("tv-title-movie")
    }

    private fun showPanel(panel: @Composable (String, EpisodeRow) -> Unit) {
        val state = titleState()
        tv(inShell = false) {
            TvTitleShowcase(state)
            panel(requireNotNull(state.media).title, requireNotNull(state.resume))
        }
    }

    @Test
    fun whereToWatchPanel() {
        showPanel { title, episode ->
            TvWhereToWatchShowcase(
                eyebrow = "$title · ${episodeCaption(episode)}",
                streams = listOf(
                    TvWatchStream("Plex", "Living room", "Japanese · English subtitles", "4K"),
                    TvWatchStream("Plex", "Home server", "English · 5.1 surround", "1080p"),
                    TvWatchStream("Jellyfin", "Media server", "Dual audio · HDR", "1080p"),
                    TvWatchStream("Jellyfin", "Mobile copy", "English · Stereo", "720p"),
                ),
                filters = listOf(TvTitleTab("All", true) {}, TvTitleTab("Sub", false) {}, TvTitleTab("Dub", false) {}),
            )
        }
        settleAndCaptureScreen("tv-panel-where-to-watch")
    }

    @Test
    fun episodeMenuPanel() {
        showPanel { title, episode ->
            TvEpisodeMenuShowcase(
                title = title,
                row = episode,
                actions = TvTitleActions(onSetWatched = { _, _ -> }, onMarkPrevious = {}, onDownload = {}),
            )
        }
        settleAndCaptureScreen("tv-panel-episode-menu")
    }

    @Test
    fun trackingPanel() {
        showPanel { title, _ ->
            val tracks = TrackerScope.trackerIds(MediaKind.ANIME).mapIndexed { i, tracker ->
                TrackRow(
                    track = MediaTrack(
                        id = i + 1L,
                        mediaId = 1L,
                        trackerId = tracker,
                        remoteId = 120377L,
                        libraryId = null,
                        title = title,
                        lastEpisodeSeen = 3.0,
                        totalEpisodes = 10L,
                        status = AnimeStatus.WATCHING.value,
                        score = 9.0,
                        remoteUrl = "",
                        startDate = 0L,
                        finishDate = 0L,
                        private = false,
                    ),
                    api = null,
                    meta = SyncMeta(if (i == 2) SyncState.QUEUED else SyncState.SYNCED),
                )
            }
            TvTrackingShowcase(title, tracks)
        }
        settleAndCaptureScreen("tv-panel-tracking")
    }

    @Composable
    private fun PlayerFrame() {
        Image(
            bitmap = TvArtworkFixtures.backdrop(TvArtworkFixtures.CinemaPalettes.first()).asImageBitmap(),
            contentDescription = null,
            modifier = Modifier.fillMaxSize(),
            contentScale = ContentScale.Crop,
        )
    }

    @Test
    fun playerSubtitles() {
        val languages = listOf("English", "English (CC)", "Japanese", "Español", "Français", "Deutsch")
        val state = PlayerState(
            title = "Cyberpunk: Edgerunners",
            episode = PlayerEpisode("4", 4.0, "Lucky You"),
            subtitles = languages.mapIndexed { i, language ->
                SubtitleOption(
                    ref = SubtitleRef("/subtitles/$i.vtt", language),
                    label = language,
                    origin = if (i < 3) SubtitleOrigin.EMBEDDED else SubtitleOrigin.SOURCE,
                )
            },
            selectedSubtitle = 0,
        )
        val actions = mockk<PlayerSheetActions>(relaxed = true)
        tv(inShell = false) {
            PlayerFrame()
            TvSubtitlesAudioPanel(state, actions)
        }
        settleAndCaptureScreen("tv-player-subtitles")
    }

    @Test
    fun playerNextUp() {
        tv(inShell = false) {
            PlayerFrame()
            TvNextEpisodeOverlay(
                countdown = 8,
                episodeTitle = "All Eyez on Me",
                metadata = "Cyberpunk: Edgerunners  ·  S1 E5  ·  24m",
                artwork = TvArtworkFixtures.still(TvArtworkFixtures.CinemaPalettes[4]),
                onPlayNow = {},
                onWatchCredits = {},
            )
        }
        settleAndCapture("tv-player-next-up")
    }

    @Test
    fun bookReader() {
        tv(inShell = false) {
            TvBookReaderShowcase(
                bookAndVolume = "The Lantern Coast · Volume 2",
                chapterTitle = "Chapter 12 · The Night Ferry",
                leftColumn = "The last ferry left at midnight. From the hill above the port, Mina could see " +
                    "its lantern drawing a thin gold thread across the black water.\n\n" +
                    "She folded the map along its old creases. At low tide the path should have been visible, " +
                    "a line of white stones leading from the beach to the island.",
                rightColumn = "Instead, the sea came right up to the foot of the steps. A brass bell hung " +
                    "from the railing, bright where a hundred hands had held it.\n\n" +
                    "Mina rang it once. Far out in the dark, the ferry slowed. Then a second light appeared " +
                    "beneath the waves, rising slowly toward the surface.",
            )
        }
        settleAndCapture("tv-book-reader")
    }

    @Test
    fun libraryGridAndFilter() {
        val titles = animeItems()
        var filters by mutableStateOf(false)
        tv {
            TvNavigationRailShowcase(false, MediaMode.ANIME, TvSection.LIBRARY) {
                TvLibraryShowcase(
                    titles = titles,
                    categories = listOf(
                        TvLibraryCategory(null, "All", titles.size),
                        TvLibraryCategory(1L, "Watching", 5),
                        TvLibraryCategory(2L, "Plan to watch", 6),
                        TvLibraryCategory(3L, "Completed", 3),
                    ),
                    onPanel = { filters = true },
                )
            }
            if (filters) {
                TvSidePanel(
                    title = stringResource(MR.strings.tvui_library_filter_display),
                    eyebrow = "Library · Anime",
                    onDismissRequest = { filters = false },
                ) { first ->
                    item { TvLibraryFilterShowcase(first = first, unread = true) }
                }
            }
        }
        compose.onNode(hasContentDescription(titles.first().title)).requestFocus()
        settleAndCapture("tv-library-grid")
        compose.runOnIdle { filters = true }
        settleAndCaptureScreen("tv-library-filter")
    }

    @Test
    fun searchKeyboard() {
        val anime = animeItems().filter { it.title.contains("A", ignoreCase = true) }
        val cinema = cinemaItems().filter { it.title.contains("A", ignoreCase = true) }
        tv {
            TvNavigationRailShowcase(false, MediaMode.ANIME, TvSection.SEARCH) {
                TvSearchShowcase(
                    query = "A",
                    history = listOf("Frieren", "Dune", "Kagurabachi"),
                    rows = listOf(
                        TvRowData("anime", "Anime", anime),
                        TvRowData("movies", "Movies & TV", cinema),
                    ),
                    scopes = listOf(SearchScope.ALL, SearchScope.ANIME, SearchScope.MOVIES_TV, SearchScope.MANGA),
                    onSpeak = {},
                )
            }
        }
        settleAndCapture("tv-search-keyboard")
    }

    @Test
    fun browseHubAndSourceOptions() {
        val sources = listOf("Crunchyroll", "HIDIVE", "Plex", "Jellyfin", "RetroCrush", "AniList", "Kitsu", "Tubi")
            .mapIndexed { i, name ->
                BrowseEntry(
                    key = "source:$i",
                    name = name,
                    lang = "en",
                    target = BrowseTarget.Media(i + 1L),
                    pinned = i < 2,
                    lastUsed = i == 0,
                    subtitle = if (i == 2 || i == 3) "Media server" else "Anime",
                )
            }
        val preview = Loadable.Ready(animeItems().take(8))
        var focused by mutableStateOf(sources.first())
        var options by mutableStateOf(false)
        tv {
            TvNavigationRailShowcase(false, MediaMode.ANIME, TvSection.BROWSE) {
                TvBrowseHubContent(
                    mode = MediaMode.ANIME,
                    sources = sources,
                    loaded = true,
                    focused = focused,
                    preview = preview,
                    onFocus = { focused = it },
                    onOpen = {},
                    onOptions = { options = true },
                    onGetMore = {},
                )
            }
            if (options) {
                TvSourceOptionsPanel(
                    sourceName = focused.name,
                    mode = MediaMode.ANIME,
                    pinned = focused.pinned,
                    onTogglePin = {},
                    onHide = {},
                    onSettings = {},
                    onRemove = {},
                    onDismissRequest = { options = false },
                )
            }
        }
        settleAndCapture("tv-browse-hub")
        compose.runOnIdle { options = true }
        settleAndCaptureScreen("tv-source-options")
    }

    private fun settings(section: TvSettingsSection) {
        tv {
            TvNavigationRailShowcase(false, MediaMode.ANIME, TvSection.SETTINGS) {
                TvSettingsShowcase(section)
            }
        }
        val tab = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab)
        compose.onNode(isSelected() and tab).requestFocus()
        compose.waitForIdle()
        press(Key.DirectionRight)
    }

    @Test
    fun settingsModes() {
        settings(TvSettingsSection.MODES)
        settleAndCapture("tv-settings-modes")
    }

    @Test
    fun settingsAppearance() {
        settings(TvSettingsSection.APPEARANCE)
        settleAndCapture("tv-settings-appearance")
    }

    @Test
    fun settingsSources() {
        settings(TvSettingsSection.SOURCES)
        settleAndCapture("tv-settings-sources")
    }

    @Test
    fun settingsSync() {
        settings(TvSettingsSection.BACKUP_SYNC)
        settleAndCapture("tv-settings-sync")
    }

    @Test
    fun systemStates() {
        tv(inShell = false) {
            Row(
                modifier = Modifier.fillMaxSize().padding(horizontal = 40.dp, vertical = 56.dp),
                horizontalArrangement = Arrangement.spacedBy(20.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                TvLoadingSkeleton(modifier = Modifier.weight(1f), cardCount = 2)
                TvEmptyState(
                    title = "Your library is empty",
                    modifier = Modifier.weight(1f),
                    subtitle = "Add a title to keep it here.",
                    actionLabel = "Browse sources",
                    actionIcon = MaterialSymbols.Rounded.Explore,
                    onAction = {},
                )
                TvErrorState(
                    title = "Unable to load titles",
                    modifier = Modifier.weight(1f),
                    subtitle = "Check your connection and try again.",
                    onRetry = {},
                    requestFocus = true,
                )
            }
        }
        settleAndCapture("tv-system-states")
    }
}
