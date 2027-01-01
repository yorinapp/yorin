package mihon.feature.novels.reader

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class NovelCustomFontTest {

    @Test
    fun `fonts are told by their signature`() {
        NovelCustomFont.extensionOf(byteArrayOf(0, 1, 0, 0)) shouldBe "ttf"
        NovelCustomFont.extensionOf("OTTO".toByteArray()) shouldBe "otf"
        NovelCustomFont.extensionOf("wOFF".toByteArray()) shouldBe "woff"
        NovelCustomFont.extensionOf("wOF2".toByteArray()) shouldBe "woff2"
        NovelCustomFont.extensionOf("%PDF".toByteArray()) shouldBe null
        NovelCustomFont.extensionOf(byteArrayOf(0, 1)) shouldBe null
    }

    @Test
    fun `family name comes from the file name without quotes`() {
        NovelCustomFont.familyName("My \"Font\"; Regular.ttf") shouldBe "My Font Regular"
        NovelCustomFont.familyName(null) shouldBe "Custom font"
    }
}
