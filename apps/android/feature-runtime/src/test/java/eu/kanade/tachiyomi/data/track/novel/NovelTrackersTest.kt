package eu.kanade.tachiyomi.data.track.novel

import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldNotBeBlank
import org.junit.jupiter.api.Test

class NovelTrackersTest {

    @Test
    fun `every novel tracker id has a name and a badge letter`() {
        NovelTrackers.ALL.forEach { id ->
            NovelTrackers.name(id).shouldNotBeBlank()
            (NovelTrackers.initial(id) != "?") shouldBe true
        }
    }
}
