package mihon.feature.account.continueon

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class ContinueOnGatingTest {

    @Test
    fun `listens only in the foreground with a usable account and show on`() {
        ContinueOnCenter.listens(foreground = true, canUseNowPlaying = true, show = true) shouldBe true
        ContinueOnCenter.listens(foreground = true, canUseNowPlaying = true, show = false) shouldBe false
        ContinueOnCenter.listens(foreground = false, canUseNowPlaying = true, show = true) shouldBe false
        ContinueOnCenter.listens(foreground = true, canUseNowPlaying = false, show = true) shouldBe false
    }
}
