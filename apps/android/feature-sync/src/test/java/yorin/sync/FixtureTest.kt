package yorin.sync

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import java.util.zip.GZIPInputStream

class FixtureTest {
    @Test
    fun iosMangaFileReencodesByteForByte() {
        val data = fixtureLine("ios-devices-format3.json")
        val file = SyncFile.decode(data)
        file.format shouldBe 3L
        file.device.name shouldBe "iPhone"
        val manga = file.snapshot.manga[0]
        manga.key.source shouldBe 2_499_283_573_021_220_255L
        manga.chapters[0].info!!.number shouldBe 5.0
        manga.chapters[1].info!!.dateFetch shouldBe 1_764_400_005_000L
        manga.tracks[0].score.value shouldBe 8.5
        file.extras!!.covers.size shouldBe 1
        file.extras.settings.size shouldBe 2
        String(file.encoded(), Charsets.UTF_8) shouldBe String(data, Charsets.UTF_8)
    }

    @Test
    fun iosMediaFileReencodesByteForByteAndGzips() {
        val data = fixtureLine("ios-media.json")
        val file = MediaSyncFile.decode(data)
        String(file.json(), Charsets.UTF_8) shouldBe String(data, Charsets.UTF_8)
        val entry = file.snapshot.media[0]
        entry.kind shouldBe 1L
        entry.externalIds["mal"] shouldBe "52991"
        entry.tracks[0].dates.value shouldBe listOf(1_764_400_000_000L, 0L)
        entry.tracks[0].link.value.libraryId shouldBe null
        val gz = file.encoded()
        gz[0] shouldBe 0x1F.toByte()
        gz[1] shouldBe 0x8B.toByte()
        GZIPInputStream(gz.inputStream()).readBytes().toList() shouldBe data.toList()
        MediaSyncFile.decode(gz) shouldBe file
    }

    @Test
    fun format1FilesReadWithDefaults() {
        val file = SyncFile.decode(fixture("ios-devices-format1.json"))
        file.extras shouldBe null
        file.snapshot.categories[0].sort shouldBe Stamped.unset("")
    }

    @Test
    fun newerFormatsAreRefusedWithIosMessage() {
        val error = shouldThrow<FileError.NewerFormat> { SyncFile.decode(fixture("ios-devices-newer.json")) }
        error shouldBe FileError.NewerFormat("Future", 9)
        error.message shouldBe "Future uses a newer sync format. Update the app on this device to sync with it."
    }

    @Test
    fun newerMediaFormatsAreRefused() {
        val json = """{"fv":9,"mr":9,"d":{"id":"Z","n":"Mac","b":"Yorin","m":"","v":""},"at":1,"s":{"c":[],"m":[]}}"""
        shouldThrow<FileError.NewerFormat> { MediaSyncFile.decode(json.toByteArray()) } shouldBe
            FileError.NewerFormat("Mac", 9)
    }

    @Test
    fun olderBuildsStillFindTheirKeys() {
        val category = SyncCategory("c", Stamped.unset("A"), sort = Stamped("c", 5))
        val file = SyncFile.create(
            SyncDevice("N", "New", "Yorin", "", ""),
            1,
            SyncSnapshot(listOf(category), emptyList()),
        )
        val text = String(file.encoded(), Charsets.UTF_8)
        text shouldBe
            """{"at":1,"d":{"b":"Yorin","id":"N","m":"","n":"New","v":""},"fv":3,"mr":1,""" +
            """"s":{"c":[{"f":[0,0],"id":"c","n":["A",0],"o":[0,0],"so":["c",5],"x":[false,0]}],"m":[]}}"""
    }

    @Test
    fun gzippedMangaFilesAreRead() {
        val plain = fixture("ios-devices-format3.json")
        val gz = java.io.ByteArrayOutputStream().also { o -> java.util.zip.GZIPOutputStream(o).use { it.write(plain) } }
        SyncFile.decode(gz.toByteArray()) shouldBe SyncFile.decode(plain)
    }

    @Test
    fun invalidFilesAreInvalid() {
        shouldThrow<FileError.Invalid> { SyncFile.decode("not json".toByteArray()) }
    }
}
