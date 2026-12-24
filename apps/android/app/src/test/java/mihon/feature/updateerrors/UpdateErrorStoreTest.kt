package mihon.feature.updateerrors

import eu.kanade.tachiyomi.network.HttpException
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import tachiyomi.domain.chapter.model.NoChaptersException
import tachiyomi.domain.source.model.SourceNotInstalledException
import java.io.File
import java.io.IOException
import java.net.SocketTimeoutException
import java.net.UnknownHostException

class UpdateErrorStoreTest {

    @TempDir
    lateinit var folder: File

    private val json = Json

    private fun store() = UpdateErrorStore(File(folder, "update_errors.json"), json)

    private fun error(kind: UpdateErrorKind, id: Long, reason: UpdateErrorReason = UpdateErrorReason.NETWORK) =
        UpdateError(kind, id, "Title $id", sourceId = 1, sourceName = "Source", reason = reason)

    @Test
    fun `a run replaces the failures of its kind and keeps the others`() {
        val store = store()
        store.finish(UpdateErrorKind.MANGA, listOf(error(UpdateErrorKind.MANGA, 1)), now = 100)
        store.finish(UpdateErrorKind.NOVEL, listOf(error(UpdateErrorKind.NOVEL, 7)), now = 200)

        store.begin(UpdateErrorKind.MANGA)
        store.log.value.errors.map { it.id } shouldBe listOf(7L)
        store.finish(UpdateErrorKind.MANGA, listOf(error(UpdateErrorKind.MANGA, 2)), now = 300)

        store.log.value.errors.map { it.kind to it.id } shouldBe
            listOf(UpdateErrorKind.NOVEL to 7L, UpdateErrorKind.MANGA to 2L)
        store.log.value.lastUpdate shouldBe 300
    }

    @Test
    fun `a retry replaces only the retried titles`() {
        val store = store()
        val failed = (1L..3L).map { error(UpdateErrorKind.MANGA, it) }
        store.finish(UpdateErrorKind.MANGA, failed, now = 100)

        store.finish(
            UpdateErrorKind.MANGA,
            listOf(error(UpdateErrorKind.MANGA, 2, UpdateErrorReason.OTHER)),
            200,
            setOf(1L, 2L),
        )

        store.log.value.errors.map { it.id to it.reason } shouldBe
            listOf(3L to UpdateErrorReason.NETWORK, 2L to UpdateErrorReason.OTHER)
    }

    @Test
    fun `the failures survive a restart`() {
        store().finish(UpdateErrorKind.MEDIA, listOf(error(UpdateErrorKind.MEDIA, 5)), now = 42)

        val reopened = store().log.value
        reopened.errors.map { it.id } shouldBe listOf(5L)
        reopened.lastUpdate shouldBe 42
    }

    @Test
    fun `an unreadable file starts empty`() {
        File(folder, "update_errors.json").writeText("not json")
        store().log.value.errors shouldBe emptyList()
    }

    @Test
    fun `a title that updates is no longer an error`() {
        val store = store()
        store.finish(UpdateErrorKind.NOVEL, listOf(error(UpdateErrorKind.NOVEL, 1), error(UpdateErrorKind.NOVEL, 2)), 1)
        store.resolve(UpdateErrorKind.NOVEL, 1)
        store.log.value.errors.map { it.id } shouldBe listOf(2L)
    }

    @Test
    fun `errors fall into the reasons of the screen`() {
        UpdateErrorReason.of(SocketTimeoutException()) shouldBe UpdateErrorReason.SOURCE_UNRESPONSIVE
        UpdateErrorReason.of(HttpException(503)) shouldBe UpdateErrorReason.SOURCE_UNRESPONSIVE
        UpdateErrorReason.of(HttpException(404)) shouldBe UpdateErrorReason.NOT_FOUND
        UpdateErrorReason.of(NoChaptersException()) shouldBe UpdateErrorReason.NOT_FOUND
        UpdateErrorReason.of(UnknownHostException()) shouldBe UpdateErrorReason.NETWORK
        UpdateErrorReason.of(IOException("reset")) shouldBe UpdateErrorReason.NETWORK
        UpdateErrorReason.of(SourceNotInstalledException()) shouldBe UpdateErrorReason.SOURCE_MISSING
        UpdateErrorReason.of(IllegalStateException("bad page")) shouldBe UpdateErrorReason.OTHER
        // The cause counts, not only the wrapper
        UpdateErrorReason.of(RuntimeException("wrapped", SocketTimeoutException())) shouldBe
            UpdateErrorReason.SOURCE_UNRESPONSIVE
    }
}
