package mihon.feature.novels.reader

import android.webkit.JavascriptInterface
import io.kotest.matchers.booleans.shouldBeTrue
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import java.io.File

class NovelHostBridgeTest {

    @Test
    fun `the reader's post method is exposed to JavaScript`() {
        val post = NovelHostBridge::class.java.getMethod("post", String::class.java)
        post.isAnnotationPresent(JavascriptInterface::class.java).shouldBeTrue()
    }

    // R8 removed or merged `post` (nothing in Kotlin calls it) and the reader stayed blank in release builds.
    @Test
    fun `release shrinking keeps every JavaScript interface method and the bridge class`() {
        val rules = File("proguard-rules.pro").readText()
        rules.contains("@android.webkit.JavascriptInterface <methods>").shouldBeTrue()
        rules.contains("-keep class mihon.feature.novels.reader.NovelHostBridge").shouldBeTrue()
    }

    @Test
    fun `the log tag is stable`() {
        READER_LOG_TAG shouldBe "NovelReaderWeb"
    }
}
