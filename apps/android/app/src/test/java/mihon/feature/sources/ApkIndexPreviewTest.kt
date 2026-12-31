package mihon.feature.sources

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.encodeToByteArray
import kotlinx.serialization.json.Json
import kotlinx.serialization.protobuf.ProtoBuf
import mihon.data.extension.model.NetworkExtensionStore
import okio.Buffer
import okio.GzipSink
import okio.buffer
import org.junit.jupiter.api.Test

class ApkIndexPreviewTest {

    private fun extension(pkg: String, lang: String, warning: NetworkExtensionStore.ContentWarning) =
        NetworkExtensionStore.Extension(
            name = "Tachiyomi: $pkg",
            packageName = pkg,
            resources = NetworkExtensionStore.Resources("https://example.org/$pkg.apk", "https://example.org/$pkg.png"),
            extensionLib = "1.5",
            versionCode = 7,
            versionName = "1.5.7",
            contentWarning = warning,
            sources = listOf(
                NetworkExtensionStore.Source(1, "One", lang),
                NetworkExtensionStore.Source(2, "Two", lang),
            ),
        )

    private fun store(list: NetworkExtensionStore.ExtensionList?, listUrl: String? = null) = NetworkExtensionStore(
        name = "Example",
        badgeLabel = "EX",
        signingKey = "abcd",
        contact = NetworkExtensionStore.Contact("https://example.org", null),
        extensionList = list,
        extensionListUrl = listUrl,
    )

    private val list = NetworkExtensionStore.ExtensionList(
        listOf(
            extension("eu.kanade.tachiyomi.extension.en.sample", "en", NetworkExtensionStore.ContentWarning.SAFE),
            extension("eu.kanade.tachiyomi.extension.en.adult", "en", NetworkExtensionStore.ContentWarning.NSFW),
            extension("eu.kanade.tachiyomi.extension.en.mixed", "en", NetworkExtensionStore.ContentWarning.MIXED),
        ),
    )

    @Test
    fun `reads an inline protobuf index`() = runBlocking {
        val data = ProtoBuf.encodeToByteArray(store(list))
        val entries = ApkIndexPreview.read(data) { null }!!
        entries.map { it.pkg } shouldBe listOf(
            "eu.kanade.tachiyomi.extension.en.sample",
            "eu.kanade.tachiyomi.extension.en.adult",
            "eu.kanade.tachiyomi.extension.en.mixed",
        )
        entries[0].lang shouldBe "en"
        entries[0].version shouldBe "1.5.7"
        entries[0].lib shouldBe 1.5
        entries.map { it.nsfw } shouldBe listOf(false, true, true)
    }

    @Test
    fun `reads a gzipped index with a separate extension list`() = runBlocking {
        val index = gzip(ProtoBuf.encodeToByteArray(store(null, "https://example.org/extensions.pb")))
        val listBytes = ProtoBuf.encodeToByteArray(list)
        val asked = mutableListOf<String>()
        val entries = ApkIndexPreview.read(index) { url -> listBytes.also { asked += url } }!!
        asked shouldBe listOf("https://example.org/extensions.pb")
        entries.size shouldBe 3
    }

    @Test
    fun `something that is not an index reads as null`() = runBlocking {
        ApkIndexPreview.read(byteArrayOf(0x08, 0x7F, 0x01)) { null } shouldBe null
        ApkIndexPreview.read(ByteArray(0)) { null }?.size shouldBe null
    }

    @Test
    fun `binary replies are told from json and html`() {
        ApkIndexPreview.looksBinary(ProtoBuf.encodeToByteArray(store(list))) shouldBe true
        ApkIndexPreview.looksBinary(byteArrayOf(0x1f, 0x8b.toByte(), 8)) shouldBe true
        ApkIndexPreview.looksBinary("[{}]".toByteArray()) shouldBe false
        ApkIndexPreview.looksBinary(" {\"a\":1}".toByteArray()) shouldBe false
        ApkIndexPreview.looksBinary("<html>".toByteArray()) shouldBe false
        ApkIndexPreview.looksBinary(ByteArray(0)) shouldBe false
    }

    @Test
    fun `plain text of any shape is not binary, a bom and blanks included`() {
        ApkIndexPreview.looksBinary("\uFEFF \n[{}]".toByteArray()) shouldBe false
        ApkIndexPreview.looksBinary("https://example.org/list.txt".toByteArray()) shouldBe false
        ApkIndexPreview.looksBinary("# list\nexample".toByteArray()) shouldBe false
        ApkIndexPreview.looksBinary("caf\u00e9".toByteArray()) shouldBe false
        ApkIndexPreview.looksBinary(byteArrayOf(0x41, 0x00, 0x42)) shouldBe true
        ApkIndexPreview.looksBinary(byteArrayOf(0x41, 0xFF.toByte(), 0xFE.toByte())) shouldBe true
    }

    @Test
    fun `a gzipped text reply unpacks to text, a protobuf one does not`() {
        ApkIndexPreview.asText(gzip("[{\"a\":1}]".toByteArray())) shouldBe "[{\"a\":1}]"
        ApkIndexPreview.asText(gzip(ProtoBuf.encodeToByteArray(store(list)))) shouldBe null
        ApkIndexPreview.asText(byteArrayOf(0x1f, 0x8b.toByte(), 1, 2, 3)) shouldBe null
        ApkIndexPreview.asText("\uFEFF {\"a\":1}".toByteArray()) shouldBe "{\"a\":1}"
    }

    @Test
    fun `a json store reads through the store reader, with blanks and a bom`() = runBlocking {
        val text = Json.encodeToString(NetworkExtensionStore.serializer(), store(list))
        val entries = ApkIndexPreview.read(("\uFEFF\n$text").toByteArray()) { null }!!
        entries.size shouldBe 3
        ApkIndexPreview.read(gzip(text.toByteArray())) { null }!!.size shouldBe 2
        ApkIndexPreview.read("{\"name\":\"not a store\"}".toByteArray()) { null } shouldBe null
    }

    @Test
    fun `an index_pb address or a json object is worth the store reader`() {
        ApkIndexPreview.maybeStore("https://example.org/index.pb?x=1", null) shouldBe true
        ApkIndexPreview.maybeStore("https://example.org/index", " {\"a\":1}") shouldBe true
        ApkIndexPreview.maybeStore("https://example.org/index", "[{}]") shouldBe false
        ApkIndexPreview.maybeStore("https://example.org/index", null) shouldBe false
    }

    private fun gzip(data: ByteArray): ByteArray {
        val buffer = Buffer()
        GzipSink(buffer).buffer().use { it.write(data) }
        return buffer.readByteArray()
    }
}
