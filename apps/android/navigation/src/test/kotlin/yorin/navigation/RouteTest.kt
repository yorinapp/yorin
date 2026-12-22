package yorin.navigation

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.ObjectInputStream
import java.io.ObjectOutputStream

class RouteTest {
    private val utilityRoutes = listOf(
        Route.Sources("manga", "query"),
        Route.Sources("manga", "query", link = ""),
        Route.Settings(SettingsSection.ACCOUNT),
        Route.Settings(SettingsSection.MEDIA),
        Route.CatalogInfo(1L, "catalog", "Title"),
        Route.Categories,
        Route.BingeQueue,
        Route.LibrarySections,
        Route.Account,
        Route.MigrationConfig,
        Route.ManageSources,
        Route.Contributors,
        Route.NovelDetail(5L),
        Route.WebView("https://example.org", "Example", 2L),
    )

    private val shellRoutes = listOf(
        Route.Home(AppSection.MANGA),
        Route.MangaDetail(3L, fromSource = true),
        Route.MediaDetail(4L, "/media", "Title", "/poster"),
        Route.Search("query", "library"),
        Route.GlobalSearch("query", "extension"),
        Route.DownloadQueue,
        Route.History,
        Route.Updates,
        Route.Reader(6L, 7L, initialPage = 8),
        Route.Player(9L, "/media", "/episode"),
    )

    @Test
    fun `routes preserve arguments through Java serialization`() {
        for (route in utilityRoutes + shellRoutes) {
            val buffer = ByteArrayOutputStream()
            ObjectOutputStream(buffer).use { it.writeObject(route) }
            val restored = ObjectInputStream(ByteArrayInputStream(buffer.toByteArray())).use { it.readObject() }
            restored shouldBe route
        }
    }

    @Test
    fun `only shared utilities are utility routes`() {
        utilityRoutes.forEach { it.isUtilityRoute shouldBe true }
        shellRoutes.forEach { it.isUtilityRoute shouldBe false }
    }

    @Test
    fun `registry resolves every route to its screen`() {
        for (route in utilityRoutes + shellRoutes) {
            FakeRegistry.resolve(route) shouldBe route.javaClass.simpleName
        }
    }

    private object FakeRegistry : RouteRegistry<String> {
        override fun resolve(route: Route): String = when (route) {
            is Route.Home -> "Home"
            is Route.MangaDetail -> "MangaDetail"
            is Route.MediaDetail -> "MediaDetail"
            is Route.Search -> "Search"
            is Route.GlobalSearch -> "GlobalSearch"
            is Route.Sources -> "Sources"
            is Route.Settings -> "Settings"
            is Route.CatalogInfo -> "CatalogInfo"
            Route.DownloadQueue -> "DownloadQueue"
            Route.History -> "History"
            Route.Updates -> "Updates"
            Route.Categories -> "Categories"
            Route.BingeQueue -> "BingeQueue"
            Route.LibrarySections -> "LibrarySections"
            Route.Account -> "Account"
            Route.MigrationConfig -> "MigrationConfig"
            Route.ManageSources -> "ManageSources"
            Route.Contributors -> "Contributors"
            is Route.NovelDetail -> "NovelDetail"
            is Route.WebView -> "WebView"
            is Route.Reader -> "Reader"
            is Route.Player -> "Player"
        }
    }
}
