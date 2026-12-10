package yorin.sync

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import java.io.File

private const val NOW = 1_764_600_000_000L

class EngineTest {
    private fun SyncFile.Companion.read(file: File) = decode(file.readBytes())

    @Test
    fun iosFileLandsInAnEmptyStoreAndIsRepublishedTheSame() {
        TempFolder().use { folder ->
            folder.devices.mkdirs()
            File(folder.devices, "AAA.json").writeBytes(fixture("ios-devices-format3.json"))
            val store = FakeStore()
            val report = runSync(folder.dir, store, install("MAC", "Pixel"), NOW)
            report.manga.mangaAdded shouldBe 1
            report.changedLocal shouldBe true
            report.wroteManga shouldBe true
            report.wroteMedia shouldBe false
            report.devicesRead.map { it.name } shouldBe listOf("iPhone")
            report.devicesRead[0].libraryCount shouldBe 1
            report.remoteCovers.size shouldBe 1
            report.remoteCovers[0].url shouldBe "/manga/abc"
            report.remoteSettings.keys shouldBe setOf("readerMode", "theme")
            (report.errors.isEmpty() && report.skippedNewer.isEmpty()) shouldBe true

            val ours = SyncFile.read(File(folder.devices, "MAC.json"))
            ours.snapshot shouldBe SyncFile.decode(fixture("ios-devices-format3.json")).snapshot
            ours.extras shouldBe null
            Triple(ours.format, ours.minReader, ours.writtenAt) shouldBe Triple(3L, 1L, NOW)
            ours.device.name shouldBe "Pixel"
            (String(File(folder.devices, "MAC.json").readBytes()).contains("\"x\":{")) shouldBe false

            val again = runSync(folder.dir, store, install("MAC", "Pixel"), NOW + 60_000)
            again.wroteManga shouldBe false
            again.changedLocal shouldBe false
            runSync(folder.dir, store, install("MAC", "Pixel"), NOW + 7 * 3600 * 1000).wroteManga shouldBe true
        }
    }

    @Test
    fun losingAccessWhileReadingFailsTheRun() {
        TempFolder().use { folder ->
            folder.devices.mkdirs()
            File(folder.devices, "AAA.json").writeBytes(fixture("ios-devices-format3.json"))
            val lost = object : SyncDir by folder.dir {
                override fun read(dir: String, name: String): ByteArray = throw FolderAccessLostException("revoked")
            }
            shouldThrow<FolderAccessLostException> { runSync(lost, FakeStore(), install("MAC", "Pixel"), NOW) }
        }
    }

    @Test
    fun iosMediaFileLandsAndIsRepublishedTheSame() {
        TempFolder().use { folder ->
            folder.media.mkdirs()
            File(folder.media, "BBB.json.gz").writeBytes(MediaSyncFile.decode(fixture("ios-media.json")).encoded())
            val store = FakeStore()
            val report = runSync(folder.dir, store, install("MAC", "Pixel"), NOW)
            report.media.mediaAdded shouldBe 1
            report.wroteMedia shouldBe true
            report.devicesRead.map { it.name } shouldBe listOf("iPad")
            val ours = MediaSyncFile.decode(File(folder.media, "MAC.json.gz").readBytes())
            ours.snapshot shouldBe MediaSyncFile.decode(fixture("ios-media.json")).snapshot
            runSync(folder.dir, store, install("MAC", "Pixel"), NOW + 60_000).wroteMedia shouldBe false
            runSync(folder.dir, store, install("MAC", "Pixel"), NOW + 7 * 3600 * 1000).wroteMedia shouldBe true
        }
    }

    @Test
    fun installsExchangeTheirLibrariesAndMedia() {
        TempFolder().use { folder ->
            val a = FakeStore(snap(manga(true, 1).copy(key = SyncMangaKey(1, "/a"))))
            val show = MediaSyncEntry(
                MediaSyncKey(1, "/show"),
                library = Stamped(SyncLibraryState(true, 1), 1),
                episodes = listOf(
                    MediaSyncEpisode(
                        "/show/e/1",
                        position = Stamped(751_000L, 5000),
                        positionDevice = SyncPositionDevice("AAA", "Phone"),
                    ),
                ),
            )
            a.media = MediaSyncSnapshot(emptyList(), listOf(show))
            val b = FakeStore(snap(manga(true, 1).copy(key = SyncMangaKey(1, "/b"))))
            val first = runSync(folder.dir, a, install("AAA", "Phone"), 1000)
            first.wroteManga shouldBe true
            first.wroteMedia shouldBe true
            first.devicesRead shouldBe emptyList()
            val second = runSync(folder.dir, b, install("BBB", "Tablet"), 1000)
            second.manga.mangaAdded shouldBe 1
            second.media.mediaAdded shouldBe 1
            second.devicesRead.map { it.id } shouldBe listOf("AAA")
            runSync(folder.dir, a, install("AAA", "Phone"), 1000).manga.mangaAdded shouldBe 1
            for (store in listOf(a, b)) {
                store.manga.manga.map { it.key.url } shouldBe listOf("/a", "/b")
            }
            folder.devices.list()!!.sorted() shouldBe listOf("AAA.json", "BBB.json")
            folder.media.list()!!.sorted() shouldBe listOf("AAA.json.gz", "BBB.json.gz")
            val episode = b.media.media[0].episodes[0]
            mediaPositionHint(
                PositionRow(
                    1,
                    "e1",
                    1.0,
                    episode.position.value,
                    false,
                    episode.position.updatedAt,
                    "AAA",
                    "Phone",
                    5000,
                ),
                "BBB",
            )!!.label shouldBe "Continue at 12:31 · Phone"
        }
    }

    @Test
    fun aDeviceWithoutMediaWritesNoMediaFile() {
        TempFolder().use { folder ->
            runSync(folder.dir, FakeStore(), install("AAA", "Pixel"), 1000).wroteMedia shouldBe false
            folder.media.exists() shouldBe false
        }
    }

    @Test
    fun pendingNewerAndUnreadableFilesAreReportedNotFatal() {
        TempFolder().use { folder ->
            folder.devices.mkdirs()
            folder.media.mkdirs()
            File(folder.devices, ".CCC.json.icloud").writeBytes(ByteArray(0))
            File(folder.media, ".CCC.json.gz.icloud").writeBytes(ByteArray(0))
            File(folder.devices, "DDD.json").writeText("not json")
            File(folder.devices, "EEE.json").writeBytes(fixture("ios-devices-newer.json"))
            File(folder.media, "Z.json.gz").writeText(
                """{"fv":9,"mr":9,"d":{"id":"Z","n":"Mac","b":"Yorin","m":"","v":""},"at":1,"s":{"c":[],"m":[]}}""",
            )
            val report = runSync(folder.dir, FakeStore(), install("MAC", "Pixel"), 1000)
            report.pending shouldBe listOf("CCC.json", "media/CCC.json.gz")
            report.pendingPlaceholders shouldBe 2
            report.errors.size shouldBe 1
            report.errors[0].startsWith("DDD.json: ") shouldBe true
            report.skippedNewer shouldBe listOf(
                "EEE.json: Future uses a newer sync format. Update the app on this device to sync with it.",
                "media/Z.json.gz: Mac uses a newer sync format. Update the app on this device to sync with it.",
            )
            report.wroteManga shouldBe true
        }
    }

    @Test
    fun aFileCarryingOurInstallIdIsNeverMergedAsAnotherDevice() {
        TempFolder().use { folder ->
            folder.devices.mkdirs()
            File(folder.devices, "copy.json").writeBytes(fixture("ios-devices-format3.json"))
            val report = runSync(folder.dir, FakeStore(), install("AAA", "Pixel"), NOW)
            report.manga.mangaAdded shouldBe 0
            report.devicesRead shouldBe emptyList()
        }
    }

    @Test
    fun twoDevicesRoundTripThroughATempFolderAndConverge() {
        TempFolder().use { folder ->
            val phone = FakeStore(
                snap(manga(true, 5) { it.copy(chapters = listOf(chapter("/c/1", true, 6))) }),
            )
            val tablet = FakeStore(
                snap(
                    manga(true, 5) {
                        it.copy(chapters = listOf(chapter("/c/1", false, 9), chapter("/c/2", true, 7)))
                    },
                ),
            )
            val p = install("P", "Phone")
            val t = install("T", "Tablet")
            runSync(folder.dir, phone, p, 1000)
            runSync(folder.dir, tablet, t, 1000)
            runSync(folder.dir, phone, p, 1000)
            runSync(folder.dir, tablet, t, 1000)
            phone.manga shouldBe tablet.manga
            phone.manga.manga[0].chapters.map { it.read.value } shouldBe listOf(false, true)
            // Settled: nothing changes and nothing is rewritten.
            val settled = runSync(folder.dir, phone, p, 2000)
            settled.changedLocal shouldBe false
            settled.wroteManga shouldBe false
        }
    }

    @Test
    fun forgettingADeviceRemovesOnlyItsFiles() {
        TempFolder().use { folder ->
            folder.devices.mkdirs()
            folder.media.mkdirs()
            val files = listOf(
                File(folder.devices, "AAA.json"),
                File(folder.devices, "ME.json"),
                File(folder.devices, "BBB.json"),
                File(folder.media, ".AAA.json.gz.icloud"),
                File(folder.media, "ME.json.gz"),
            )
            files.forEach { it.writeText("{}") }
            forgetDevice(folder.dir, "AAA", "ME") shouldBe 2
            File(folder.devices, "AAA.json").exists() shouldBe false
            File(folder.media, ".AAA.json.gz.icloud").exists() shouldBe false
            File(folder.devices, "BBB.json").exists() shouldBe true
            forgetDevice(folder.dir, "ME", "ME") shouldBe 0
            File(folder.devices, "ME.json").exists() shouldBe true
            forgetDevice(folder.dir, "../ME", "X") shouldBe 0
            forgetDevice(folder.dir, "CCC", "ME") shouldBe 0
        }
    }
}
