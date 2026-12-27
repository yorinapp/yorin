package mihon.feature.tv

import cafe.adriel.voyager.navigator.Navigator
import io.kotest.matchers.shouldBe
import io.mockk.mockk
import io.mockk.verify
import org.junit.jupiter.api.Test
import tachiyomi.domain.manga.model.Manga

class TvMangaSearchTest {
    private val navigator = mockk<Navigator>(relaxed = true)
    private val items = TvItems(mockk(), navigator, mockk(), mockk())
    private val target = Manga.create().copy(id = 42L, source = 7L)

    @Test
    fun `OK selects a migration target and long press previews it without selecting`() {
        val selected = mutableListOf<Manga>()
        val card = items.manga(target, fromSource = true, onSelect = { selected.add(it) })

        card.onClick()
        selected shouldBe listOf(target)
        verify(exactly = 0) { navigator.push(any<TvMangaDetailScreen>()) }

        checkNotNull(card.onLongClick).invoke()
        selected shouldBe listOf(target)
        verify(exactly = 1) { navigator.push(match<TvMangaDetailScreen> { it.mangaId == target.id && it.fromSource }) }
    }

    @Test
    fun `without a migration record OK opens the source title`() {
        val card = items.manga(target, fromSource = true)

        card.onClick()
        card.onLongClick shouldBe null
        verify(exactly = 1) { navigator.push(match<TvMangaDetailScreen> { it.mangaId == target.id && it.fromSource }) }
    }
}
