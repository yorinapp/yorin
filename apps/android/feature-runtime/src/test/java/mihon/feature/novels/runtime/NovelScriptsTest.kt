package mihon.feature.novels.runtime

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import org.junit.jupiter.api.Test
import java.io.File
import java.nio.file.Files

class NovelScriptsTest {

    private val copied = File(System.getProperty("novel.runtime.assets"))
    private val dist = File(System.getProperty("novel.runtime.dist"))

    private fun pins(directory: File): Map<String, String> = File(directory, "SHA256SUMS").readLines()
        .filter { it.isNotBlank() }
        .associate { line -> line.trim().split(Regex("\\s+"), limit = 2).let { it[1] to it[0] } }

    @Test
    fun `the copied files are byte for byte the dist files and match SHA256SUMS`() {
        val sums = pins(copied)
        (NovelScripts.FILES + "vendor-licenses.txt").forEach { name ->
            val bytes = File(copied, name).readBytes()
            bytes.contentEquals(File(dist, name).readBytes()) shouldBe true
            NovelScripts.sha256(bytes) shouldBe sums.getValue(name)
        }
        sums shouldBe pins(dist)
    }

    @Test
    fun `the scripts load from the assets directory`() {
        val scripts = NovelScripts.fromDirectory(copied)

        scripts.runtime.contains("__novelRuntime") shouldBe true
        scripts.vendor.isNotEmpty() shouldBe true
    }

    @Test
    fun `a changed file is refused`() {
        val directory = Files.createTempDirectory("novel-scripts").toFile().apply { deleteOnExit() }
        copied.listFiles()!!.forEach { it.copyTo(File(directory, it.name)) }
        File(directory, "prelude.js").appendText("\n// tampered")

        shouldThrow<NovelRuntimeException.Load> { NovelScripts.fromDirectory(directory) }.message shouldContain
            "prelude.js"
    }
}
