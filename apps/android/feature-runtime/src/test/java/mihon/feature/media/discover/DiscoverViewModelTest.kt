package mihon.feature.media.discover

import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.setMain
import mihon.feature.media.runtime.MediaSourceManager
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import shiori.domain.media.repository.MediaEpisodeRepository
import shiori.domain.media.repository.MediaRepository
import tachiyomi.core.common.preference.InMemoryPreferenceStore
import yorin.core.capabilities.DeviceCapabilities

@OptIn(ExperimentalCoroutinesApi::class)
class DiscoverViewModelTest {

    private val dispatcher = StandardTestDispatcher()
    private val scope = TestScope(dispatcher)
    private val client = mockk<AniListCatalogClient>()
    private val library = mockk<CatalogLibrary>()
    private val manager = mockk<MediaSourceManager>()
    private val mediaRepository = mockk<MediaRepository>()
    private val episodeRepository = mockk<MediaEpisodeRepository>()

    @BeforeEach
    fun setUp() {
        Dispatchers.setMain(dispatcher)
        coEvery { client.browse(any(), any(), any()) } returns CatalogPage(emptyList(), hasNextPage = false)
        coEvery { client.schedule(any(), any()) } returns emptyList()
        coEvery { library.links() } returns LibraryLinks()
        coEvery { library.seeds() } returns emptyList()
        coEvery { manager.start() } returns Unit
        every { manager.installed } returns MutableStateFlow(emptyMap())
        coEvery { mediaRepository.getFavorites() } returns emptyList()
        coEvery { episodeRepository.getByMediaIds(any()) } returns emptyMap()
        coEvery { episodeRepository.getHistoryByMediaIds(any()) } returns emptyMap()
    }

    @AfterEach
    fun tearDown() {
        Dispatchers.resetMain()
    }

    private fun viewModel(capabilities: DeviceCapabilities): DiscoverViewModel {
        return DiscoverViewModel(
            client = client,
            library = library,
            manager = manager,
            mediaRepository = mediaRepository,
            episodeRepository = episodeRepository,
            preferences = DiscoverPreferences(InMemoryPreferenceStore()),
            capabilities = capabilities,
        ).also { scope.runCurrent() }
    }

    @Test
    fun `phone loads every row, airing today, the library and the sources`() {
        viewModel(DeviceCapabilities.MobileDefault)

        coVerify(exactly = 4) { client.browse(any(), any(), any()) }
        coVerify(exactly = 1) { client.schedule(any(), any()) }
        coVerify(exactly = 1) { library.links() }
        coVerify(exactly = 1) { library.seeds() }
        coVerify(exactly = 1) { manager.start() }
    }

    @Test
    fun `tv loads only the catalog rows`() {
        val viewModel = viewModel(DeviceCapabilities.TvDefault)

        coVerify(exactly = 4) { client.browse(any(), any(), any()) }
        coVerify(exactly = 0) { client.schedule(any(), any()) }
        coVerify(exactly = 0) { library.links() }
        coVerify(exactly = 0) { library.seeds() }
        coVerify(exactly = 0) { manager.start() }
        assertEquals(
            setOf(DiscoverRow.TRENDING, DiscoverRow.SEASON, DiscoverRow.POPULAR, DiscoverRow.TOP_RATED),
            viewModel.state.value.rows.filterValues { it is Loadable.Ready }.keys,
        )
    }
}
