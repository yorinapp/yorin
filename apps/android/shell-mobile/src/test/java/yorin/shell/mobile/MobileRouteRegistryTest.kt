package yorin.shell.mobile

import androidx.compose.runtime.Composable
import cafe.adriel.voyager.core.screen.Screen
import org.junit.jupiter.api.Assertions.assertSame
import org.junit.jupiter.api.Test
import yorin.navigation.AppSection
import yorin.navigation.Route
import yorin.navigation.SettingsSection

class MobileRouteRegistryTest {
    @Test
    fun `every route resolves directly to the factory screen`() {
        val routes = listOf(
            Route.Home(AppSection.MANGA),
            Route.MangaDetail(3L, fromSource = true),
            Route.MediaDetail(4L, "/media", "Title", "/poster"),
            Route.Search("query", "library"),
            Route.GlobalSearch("query", "extension"),
            Route.Sources("manga", "query"),
            Route.Settings(SettingsSection.ACCOUNT),
            Route.CatalogInfo(1L, "catalog", "Title"),
            Route.DownloadQueue,
            Route.History,
            Route.Updates,
            Route.Categories,
            Route.BingeQueue,
            Route.LibrarySections,
            Route.Account,
            Route.MigrationConfig,
            Route.ManageSources,
            Route.Contributors,
            Route.NovelDetail(5L),
            Route.WebView("https://example.org", "Example", 2L),
            Route.Reader(6L, 7L, initialPage = 8),
            Route.Player(9L, "/media", "/episode"),
        )
        for (route in routes) {
            val registry = MobileRouteRegistry {
                assertSame(route, it)
                TestScreen
            }
            assertSame(TestScreen, registry.resolve(route))
        }
    }

    private object TestScreen : Screen {
        @Composable
        override fun Content() = Unit
    }
}
