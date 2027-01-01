package mihon.feature.sources

import mihon.feature.managesources.ManageSection
import mihon.feature.managesources.ManageTab
import mihon.feature.managesources.ManagedItem
import mihon.feature.managesources.ManagedRef
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class UninstallSourceTest {

    private fun item(ref: ManagedRef, section: ManageSection = ManageSection.INSTALLED, ids: Set<Long> = emptySet()) =
        ManagedItem(ref, "x", section, setOf(ManageTab.MANGA), sourceIds = ids)

    @Test
    fun `installed extensions and sources can be uninstalled`() {
        listOf(
            ManagedRef.MangaExtension("a"),
            ManagedRef.JsExtension("b"),
            ManagedRef.AniyomiExtension("c"),
            ManagedRef.MediaSource(1),
            ManagedRef.NovelPlugin("d"),
        ).forEach { assertTrue(item(it).canUninstall, it.key) }
    }

    @Test
    fun `repositories, servers and add-ons are not uninstalled from a source row`() {
        assertFalse(item(ManagedRef.MangaRepo("u"), ManageSection.REPOSITORIES).canUninstall)
        assertFalse(item(ManagedRef.SuwayomiServer(1), ManageSection.SERVERS).canUninstall)
        assertFalse(item(ManagedRef.MangaExtension("suwayomi"), ManageSection.SERVERS).canUninstall)
        assertFalse(item(ManagedRef.StremioAddon("k")).canUninstall)
    }

    @Test
    fun `only extensions are worded as an extension`() {
        assertTrue(item(ManagedRef.MangaExtension("a")).isExtension)
        assertTrue(item(ManagedRef.JsExtension("a")).isExtension)
        assertFalse(item(ManagedRef.MediaSource(1)).isExtension)
    }

    @Test
    fun `a source id finds the row that provides it`() {
        val rows = listOf(
            item(ManagedRef.MangaExtension("a"), ids = setOf(10, 11)),
            item(ManagedRef.JsExtension("b"), ids = setOf(20)),
        )
        assertEquals("manga-ext:a", uninstallableFor(rows, 11)?.ref?.key)
        assertNull(uninstallableFor(rows, 99))
        assertEquals("js-ext:b", uninstallableByKey(rows, "js-ext:b")?.ref?.key)
        assertNull(uninstallableByKey(rows, null))
    }
}
