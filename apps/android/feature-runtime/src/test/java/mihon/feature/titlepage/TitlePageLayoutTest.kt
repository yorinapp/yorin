package mihon.feature.titlepage

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class TitlePageLayoutTest {

    @Test
    fun `defaults per kind`() {
        val base = listOf(TitleAction.LIBRARY, TitleAction.TRACKING, TitleAction.WEB_VIEW)
        TitlePageLayout.defaults(TitlePageKind.MANGA).barButtons shouldBe base
        TitlePageLayout.defaults(TitlePageKind.ANIME).barButtons shouldBe base
        TitlePageLayout.defaults(TitlePageKind.BOOKS).barButtons shouldBe base
        TitlePageLayout.defaults(TitlePageKind.MOVIES).barButtons shouldBe
            listOf(TitleAction.LIBRARY, TitleAction.TRACKING, TitleAction.TRAILER, TitleAction.WEB_VIEW)
        val manga = TitlePageLayout.defaults(TitlePageKind.MANGA)
        manga.barStyle shouldBe TitleBarStyle.CONNECTED
        manga.iconColor shouldBe TitleIconColor.THEME
        manga.topShare shouldBe true
        manga.showOtherTitle shouldBe true
    }

    @Test
    fun `max buttons per style and label placement`() {
        TitleBarStyle.CONNECTED.maxButtons shouldBe 5
        TitleBarStyle.TILES.maxButtons shouldBe 4
        TitleBarStyle.COMPACT.maxButtons shouldBe 5
        TitlePageLayout.labelsBeside(3) shouldBe true
        TitlePageLayout.labelsBeside(4) shouldBe false
        TitlePageLayout.labelsBeside(5) shouldBe false
    }

    @Test
    fun `the bar is cut to what the style fits and what the page offers`() {
        val all = TitleAction.available(TitlePageKind.MANGA)
        val layout = TitlePageLayout(barStyle = TitleBarStyle.TILES, barButtons = all, topShare = false)
        layout.shownButtons(all.toSet()) shouldBe all.take(4)
        layout.copy(barStyle = TitleBarStyle.COMPACT).shownButtons(all.toSet()) shouldBe all.take(5)
        // No web page: the WebView button drops out and the next one moves up
        layout.shownButtons(all.toSet() - TitleAction.WEB_VIEW) shouldBe
            listOf(TitleAction.LIBRARY, TitleAction.TRACKING, TitleAction.SHARE, TitleAction.DOWNLOAD)
    }

    @Test
    fun `share leaves the bar while it sits at the top right`() {
        val layout = TitlePageLayout(
            barButtons = listOf(TitleAction.LIBRARY, TitleAction.SHARE, TitleAction.WEB_VIEW),
            topShare = true,
        )
        val available = TitleAction.available(TitlePageKind.MANGA).toSet()
        layout.shownButtons(available) shouldBe listOf(TitleAction.LIBRARY, TitleAction.WEB_VIEW)
        layout.copy(topShare = false).shownButtons(available) shouldBe
            listOf(TitleAction.LIBRARY, TitleAction.SHARE, TitleAction.WEB_VIEW)
    }

    @Test
    fun `menu order and hidden entries leave out the actions`() {
        val defaults = listOf("refresh", "editCategories", "migrate", "share", "notes", "download")
        val layout = TitlePageLayout(
            menuOrder = listOf("editCategories", "gone", "refresh"),
            menuHidden = listOf("migrate"),
        )
        layout.arranged(defaults) shouldBe
            listOf("editCategories", "refresh", "migrate", "share", "notes", "download")
        layout.menuItems(defaults) shouldBe listOf("editCategories", "refresh")
    }

    @Test
    fun `every action that is not in the bar is pinned to the menu`() {
        TitlePageLayout.pinned(listOf(TitleAction.LIBRARY, TitleAction.TRACKING), topShare = true) shouldBe
            listOf(
                TitleAction.WEB_VIEW,
                TitleAction.TRAILER,
                TitleAction.DOWNLOAD,
                TitleAction.INTERVAL,
                TitleAction.NOTES,
            )
        TitlePageLayout.pinned(TitleAction.entries - TitleAction.SHARE, topShare = false) shouldBe
            listOf(TitleAction.SHARE)
        TitlePageLayout.pinned(emptyList(), topShare = false) shouldBe TitleAction.entries
    }

    @Test
    fun `the bar fills from what the title offers before it is cut`() {
        val layout = TitlePageLayout(
            barStyle = TitleBarStyle.TILES,
            barButtons = listOf(
                TitleAction.LIBRARY,
                TitleAction.TRAILER,
                TitleAction.WEB_VIEW,
                TitleAction.TRACKING,
                TitleAction.DOWNLOAD,
                TitleAction.NOTES,
            ),
        )
        layout.shownButtons(
            setOf(
                TitleAction.LIBRARY,
                TitleAction.WEB_VIEW,
                TitleAction.TRACKING,
                TitleAction.DOWNLOAD,
                TitleAction.NOTES,
            ),
        ) shouldBe
            listOf(TitleAction.LIBRARY, TitleAction.WEB_VIEW, TitleAction.TRACKING, TitleAction.DOWNLOAD)
    }

    @Test
    fun `moving visible entries keeps the place of those not shown`() {
        val full = listOf("a", "b", "c", "d", "e")
        TitlePageLayout.merged(full, shown = listOf("a", "c", "e"), reordered = listOf("c", "a", "e")) shouldBe
            listOf("c", "b", "a", "d", "e")
    }

    @Test
    fun `other title shows only when switched on and different`() {
        TitlePageLayout.otherTitle("Attack on Titan", "Shingeki no Kyojin", enabled = true) shouldBe
            "Shingeki no Kyojin"
        TitlePageLayout.otherTitle("Attack on Titan", "Shingeki no Kyojin", enabled = false) shouldBe null
        TitlePageLayout.otherTitle("Attack on Titan", null, enabled = true) shouldBe null
        TitlePageLayout.otherTitle("Attack on Titan", "  attack on TITAN ", enabled = true) shouldBe null
        TitlePageLayout.otherTitle("Pokémon", "POKEMON", enabled = true) shouldBe null
        TitlePageLayout.otherTitle("Attack on Titan", "   ", enabled = true) shouldBe null
    }

    @Test
    fun `layouts survive storage and bad data falls back to the defaults`() {
        val layout = TitlePageLayout(
            barStyle = TitleBarStyle.COMPACT,
            iconColor = TitleIconColor.WHITE,
            barButtons = listOf(TitleAction.TRACKING, TitleAction.DOWNLOAD),
            topShare = false,
            menuHidden = listOf("notes"),
            menuOrder = listOf("refresh"),
            showOtherTitle = false,
        )
        TitlePageLayout.decode(TitlePageLayout.encode(layout), TitlePageKind.MANGA) shouldBe layout
        TitlePageLayout.decode("", TitlePageKind.MOVIES) shouldBe TitlePageLayout.defaults(TitlePageKind.MOVIES)
        TitlePageLayout.decode("{nope", TitlePageKind.BOOKS) shouldBe TitlePageLayout.defaults(TitlePageKind.BOOKS)
    }

    @Test
    fun `decoding is lenient field by field`() {
        val raw = """
            {"barStyle":"HOLOGRAM","iconColor":"WHITE","barButtons":["TRACKING","TELEPORT","LIBRARY"],
             "topShare":false,"menuOrder":["refresh"],"future":1}
        """.trimIndent()
        val layout = TitlePageLayout.decode(raw, TitlePageKind.MOVIES)
        layout.barStyle shouldBe TitleBarStyle.CONNECTED
        layout.iconColor shouldBe TitleIconColor.WHITE
        layout.barButtons shouldBe listOf(TitleAction.TRACKING, TitleAction.LIBRARY)
        layout.topShare shouldBe false
        layout.menuOrder shouldBe listOf("refresh")
        layout.menuHidden shouldBe emptyList()
        layout.showOtherTitle shouldBe true
        TitlePageLayout.decode("""{"topShare":false}""", TitlePageKind.MOVIES).barButtons shouldBe
            TitlePageLayout.defaults(TitlePageKind.MOVIES).barButtons
    }

    @Test
    fun `every kind offers the default buttons and menu ids are unique`() {
        TitlePageKind.entries.forEach { kind ->
            TitleAction.available(kind).containsAll(TitlePageLayout.defaults(kind).barButtons) shouldBe true
            TitleMenuIds.forKind(kind).distinct() shouldBe TitleMenuIds.forKind(kind)
        }
    }
}
