package mihon.feature.novels

import cafe.adriel.voyager.core.screen.Screen
import io.kotest.matchers.shouldBe
import mihon.feature.media.discover.CatalogMedia
import mihon.feature.media.discover.CatalogQuery
import mihon.feature.media.discover.seeall.SeeAllScreen
import mihon.feature.media.discover.seeall.SeeAllSource
import mihon.feature.media.discover.ui.CatalogInfoScreen
import mihon.feature.novels.opds.Gutenberg
import mihon.feature.novels.ui.GutenbergScreen
import mihon.feature.novels.ui.NovelDetailScreen
import mihon.feature.novels.ui.NovelPluginSettingsScreen
import mihon.feature.novels.ui.NovelQueryScreen
import mihon.feature.novels.ui.NovelSourceScreen
import mihon.feature.novels.ui.OpdsCatalogScreen
import org.junit.jupiter.api.Test
import java.io.ByteArrayOutputStream
import java.io.ObjectOutputStream

/** Voyager saves screens into the activity's state bundle with Java serialization; a screen holding anything else crashes. */
class NovelScreensSerializableTest {

    private fun assertSerializable(screen: Screen) {
        ObjectOutputStream(ByteArrayOutputStream()).use { it.writeObject(screen) }
        true shouldBe true
    }

    @Test
    fun `novel screens serialize`() {
        assertSerializable(NovelDetailScreen(1L))
        assertSerializable(NovelSourceScreen(2L))
        assertSerializable(NovelQueryScreen("moby"))
        assertSerializable(NovelPluginSettingsScreen(3L))
        assertSerializable(OpdsCatalogScreen(4L, "https://example.org/opds", "Title"))
        assertSerializable(GutenbergScreen())
        assertSerializable(GutenbergScreen(Gutenberg.Entry(2701L, "Moby Dick", "Herman Melville")))
    }

    @Test
    fun `discover screens serialize`() {
        assertSerializable(CatalogInfoScreen(CatalogMedia(id = 1, synonyms = listOf("a"))))
        assertSerializable(SeeAllScreen("Trending", SeeAllSource.AniList(CatalogQuery())))
        assertSerializable(SeeAllScreen("Popular", SeeAllSource.Catalog("addon", "movie/top", "Drama")))
        assertSerializable(SeeAllScreen("Recommended", SeeAllSource.TraktRecommendations))
        assertSerializable(SeeAllScreen("Because", SeeAllSource.Because(1)))
    }
}
