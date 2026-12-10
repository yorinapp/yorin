package mihon.feature.novels.runtime

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.NovelIds
import java.io.File
import java.nio.file.Files

class NovelRepoAndStoreTest {

    private val repo = "https://raw.githubusercontent.com/example/plugins/main/plugins.json"

    private val index = """
        [
          {"id":"novels.example","name":"Example","site":"https://novels.example","lang":"English","version":"1.2.0",
           "url":"dist/example.js","iconUrl":"icons/example.png","customJS":"ignored.js"},
          {"id":"novels.example","name":"Duplicate","version":"9","url":"dist/dup.js"},
          {"id":"no-url","name":"Broken"},
          {"id":"numeric","url":"https://cdn.example/n.js","version":2}
        ]
    """.trimIndent()

    @Test
    fun `an index lists unique entries with urls resolved against the repository`() {
        val parsed = NovelRepoParser.parse(repo, index)

        parsed.name shouldBe "example/plugins"
        parsed.entries.map { it.pluginId } shouldContainExactly listOf("novels.example", "numeric")
        parsed.entries.first().apply {
            scriptUrl shouldBe "https://raw.githubusercontent.com/example/plugins/main/dist/example.js"
            iconUrl shouldBe "https://raw.githubusercontent.com/example/plugins/main/icons/example.png"
            sourceId shouldBe NovelIds.lnReaderSourceId("novels.example")
        }
        parsed.entries.last().version shouldBe "2"
    }

    @Test
    fun `something that is not a plugin index is refused`() {
        shouldThrow<NovelRuntimeException.Repository> { NovelRepoParser.parse(repo, """{"sources":[]}""") }
        shouldThrow<NovelRuntimeException.Repository> { NovelRepoParser.parse(repo, """[{"id":"x"}]""") }
        NovelRepoParser.parse(repo, "[]").entries.shouldBeEmpty()
    }

    @Test
    fun `versions compare numerically with pre-releases first`() {
        (NovelVersion.compare("1.10.0", "1.9.9") > 0) shouldBe true
        (NovelVersion.compare("v2", "2.0.0") == 0) shouldBe true
        (NovelVersion.compare("2.0.0-beta.2", "2.0.0") < 0) shouldBe true
        (NovelVersion.compare("2.0.0-beta.10", "2.0.0-beta.9") > 0) shouldBe true
        (NovelVersion.compare("1.0", "1.0.1") < 0) shouldBe true
    }

    @Test
    fun `the store keeps plugins, reports changed files and finds updates`() {
        val directory = Files.createTempDirectory("novel-plugins").toFile().apply { deleteOnExit() }
        val store = NovelPluginStore(directory)
        val entry = NovelRepoParser.parse(repo, index).entries.first()
        val record = store.install(entry, "exports.default = {}".toByteArray(), now = 5)

        record.sha256.length shouldBe 64
        store.installed() shouldContainExactly listOf(record)
        store.script(record) shouldBe "exports.default = {}"

        val newer = entry.copy(version = "1.3.0")
        NovelPluginStore.updates(store.installed(), listOf(NovelRepoIndex(repo, "r", listOf(entry, newer))))
            .map { it.second.version } shouldContainExactly listOf("1.3.0")
        NovelPluginStore.updates(store.installed(), listOf(NovelRepoIndex(repo, "r", listOf(entry)))).shouldBeEmpty()

        File(directory, record.sourceId.toString() + "/plugin.js").appendText(" // changed")

        store.scan().valid.shouldBeEmpty()
        store.scan().corrupt shouldContainExactly listOf(record)
        shouldThrow<NovelRuntimeException.Integrity> { store.script(record) }

        store.remove(record)
        store.scan().corrupt.shouldBeEmpty()
    }

    @Test
    fun `file storage keeps values across instances`() {
        val file = File(Files.createTempDirectory("novel-storage").toFile().apply { deleteOnExit() }, "a/p.json")
        FileNovelPluginStorage(file).apply {
            set("a", "1")
            set("b", "2")
            set("a", "")
        }

        FileNovelPluginStorage(file).keys() shouldContainExactly listOf("b")
        FileNovelPluginStorage(file).apply { clear() }.keys().shouldBeEmpty()
    }
}
