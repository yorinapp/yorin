package mihon.feature.novels

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.model.NovelKind
import java.io.File

/** `contracts/fixtures/novels/page/page-states.json`: what a novel's title page offers, case by case. */
class NovelPageStateTest {

    private val fixture = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .map { File(it, "contracts/fixtures/novels/page/page-states.json") }
        .first { it.isFile }
        .let { Json.parseToJsonElement(it.readText()).jsonObject }

    private fun JsonObject.text(key: String) = getValue(key).jsonPrimitive.contentOrNull

    private fun input(json: JsonObject) = NovelPageState.Input(
        url = json.text("url")!!,
        fileFormat = json.text("fileFormat"),
        hasBookFiles = json.getValue("hasBookFiles").jsonPrimitive.boolean,
        chapterCount = json.getValue("chapterCount").jsonPrimitive.int,
        fileMissing = json.getValue("fileMissing").jsonPrimitive.boolean,
    )

    private val primaries = mapOf(
        "readChapters" to NovelPageState.Primary.READ_CHAPTERS,
        "openEpub" to NovelPageState.Primary.OPEN_EPUB,
        "openPdf" to NovelPageState.Primary.OPEN_PDF,
        "openExternal" to NovelPageState.Primary.OPEN_EXTERNAL,
        "bookFiles" to NovelPageState.Primary.BOOK_FILES,
        "importAgain" to NovelPageState.Primary.IMPORT_AGAIN,
        "none" to NovelPageState.Primary.NONE,
    )

    private val readers = mapOf(
        "chapters" to NovelPageState.Reader.CHAPTERS,
        "epub" to NovelPageState.Reader.EPUB,
        "pdf" to NovelPageState.Reader.PDF,
        "external" to NovelPageState.Reader.EXTERNAL,
        "none" to NovelPageState.Reader.NONE,
    )

    private val contentsIds = mapOf(
        "toc" to NovelPageState.Contents.TOC,
        "chapters" to NovelPageState.Contents.CHAPTERS,
        "outline" to NovelPageState.Contents.OUTLINE,
        "none" to NovelPageState.Contents.NONE,
    )

    @Test
    fun `every fixture case`() {
        val cases = fixture.getValue("cases").jsonArray.map { it.jsonObject }
        (cases.size >= 10) shouldBe true
        for (case in cases) {
            val name = case.text("name")
            val expected = case.getValue("expected").jsonObject
            val state = NovelPageState.of(input(case.getValue("input").jsonObject))
            val actual = listOf(
                state.entry.name.lowercase(),
                primaries.entries.first { it.value == state.primary }.key,
                readers.entries.first { it.value == state.reader }.key,
                state.chapterList,
                contentsIds.entries.first { it.value == state.contents }.key,
                state.updates,
                state.bookFilesAction,
                state.badge,
            )
            val wanted = listOf(
                expected.text("entry"),
                expected.text("primary"),
                expected.text("reader"),
                expected.getValue("chapterList").jsonPrimitive.boolean,
                expected.text("contents"),
                expected.getValue("updates").jsonPrimitive.boolean,
                expected.getValue("bookFilesAction").jsonPrimitive.boolean,
                expected.text("badge"),
            )
            "$name: $actual" shouldBe "$name: $wanted"
        }
    }

    @Test
    fun `an entry is decided by its file, never by the kind tag`() {
        val web = Novel.create(1, "novel/short-tale", "Short Tale", NovelKind.BOOK)
        NovelPageState.of(web, hasBookFiles = true, chapterCount = 12, fileMissing = false).entry shouldBe
            NovelPageState.Entry.WEB
        NovelIds.hasPlugin(web.copy(sourceId = 77)) shouldBe true

        val book = Novel.create(1, "novel/short-tale#file:https://novels.example/f", "Short Tale", NovelKind.WEB)
            .copy(fileSha256 = "ab".repeat(32), filePath = "books/${"ab".repeat(32)}.fb2.zip")
        val state = NovelPageState.of(book, hasBookFiles = false, chapterCount = 0, fileMissing = false)
        state.entry shouldBe NovelPageState.Entry.BOOK
        state.badge shouldBe "FB2.ZIP"
        NovelIds.hasPlugin(book.copy(sourceId = 77)) shouldBe false
    }
}
