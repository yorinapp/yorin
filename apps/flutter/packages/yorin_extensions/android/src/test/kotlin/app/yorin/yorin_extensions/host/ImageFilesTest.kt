package app.yorin.yorin_extensions.host

import io.kotest.matchers.shouldBe
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class ImageFilesTest {

    @TempDir
    lateinit var dir: File

    private fun response(bytes: ByteArray, type: String = "image/png", code: Int = 200) = Response.Builder()
        .request(Request.Builder().url("https://example.org/img").build())
        .protocol(Protocol.HTTP_1_1)
        .code(code)
        .message("OK")
        .header("Content-Type", "$type; charset=binary")
        .body(bytes.toResponseBody(type.toMediaType()))
        .build()

    @Test
    fun `a saved image is found again with its content type`() {
        val images = ImageFiles(dir)
        images.cached(1, "https://example.org/a.png") shouldBe null
        val saved = images.save(1, "https://example.org/a.png", response(byteArrayOf(1, 2, 3)))
        saved.file.extension shouldBe "png"
        saved.contentType shouldBe "image/png"

        val cached = images.cached(1, "https://example.org/a.png")!!
        cached.file shouldBe saved.file
        cached.contentType shouldBe "image/png"
        cached.json()["path"].toString() shouldBe "\"${saved.file.absolutePath}\""
        // Another source's image at the same address is another file.
        images.cached(2, "https://example.org/a.png") shouldBe null
    }

    @Test
    fun `parallel downloads of one image leave one whole file and no partial ones`() {
        val images = ImageFiles(dir)
        val bytes = ByteArray(256 * 1024) { (it % 251).toByte() }
        val pool = Executors.newFixedThreadPool(8)
        val tasks = (1..16).map { pool.submit<ImageFiles.ImageFile> { images.save(7, "https://example.org/p", response(bytes)) } }
        val files = tasks.map { it.get(30, TimeUnit.SECONDS).file }.toSet()
        pool.shutdown()

        files.size shouldBe 1
        files.single().readBytes().contentEquals(bytes) shouldBe true
        dir.listFiles()!!.map { it.name } shouldBe listOf(files.single().name)
    }

    @Test
    fun `an error answer is not kept`() {
        val images = ImageFiles(dir)
        val failed = runCatching { images.save(1, "https://example.org/x", response(byteArrayOf(1), code = 404)) }
        (failed.exceptionOrNull() as eu.kanade.tachiyomi.network.HttpException).code shouldBe 404
        images.cached(1, "https://example.org/x") shouldBe null
    }

    @Test
    fun `trim removes the least recently used images and partial files`() {
        val images = ImageFiles(dir)
        val old = images.save(1, "https://example.org/old", response(ByteArray(100))).file
        val new = images.save(1, "https://example.org/new", response(ByteArray(100))).file
        old.setLastModified(1_000_000L)
        new.setLastModified(2_000_000L)
        File(dir, "stray.png.part").writeBytes(ByteArray(10))

        images.trim(150)

        old.exists() shouldBe false
        new.exists() shouldBe true
        File(dir, "stray.png.part").exists() shouldBe false
    }
}
