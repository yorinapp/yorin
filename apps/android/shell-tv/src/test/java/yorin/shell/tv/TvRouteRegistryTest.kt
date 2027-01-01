package yorin.shell.tv

import androidx.compose.runtime.Composable
import cafe.adriel.voyager.core.screen.Screen
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import yorin.navigation.Route

class TvRouteRegistryTest {
    private val registry = TvRouteRegistry { TestScreen }

    @Test
    fun `utility routes get a nested focus host`() {
        val routes = listOf(
            Route.Settings(),
            Route.Sources(),
            Route.Account,
            Route.CatalogInfo(1, "catalog"),
            Route.Categories,
            Route.BingeQueue,
            Route.LibrarySections,
            Route.MigrationConfig,
            Route.ManageSources,
            Route.Contributors,
            Route.NovelDetail(5L),
            Route.WebView("https://example.org"),
        )
        routes.forEach {
            (registry.resolve(it) is TvUtilityHostScreen) shouldBe true
            registry.resolveUnwrapped(it) shouldBe TestScreen
        }
    }

    @Test
    fun `hero routes keep the factory screen`() {
        val routes = listOf(
            Route.Home(),
            Route.MangaDetail(1),
            Route.MediaDetail(2, "/show"),
            Route.Search(),
            Route.GlobalSearch("query"),
        )
        routes.forEach { registry.resolve(it) shouldBe TestScreen }
    }

    private object TestScreen : Screen {
        @Composable
        override fun Content() = Unit
    }
}
