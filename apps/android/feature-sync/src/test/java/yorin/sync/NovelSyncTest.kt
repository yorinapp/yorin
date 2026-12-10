package yorin.sync

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import java.io.File

private const val SOURCE = 3_635_821_895_227_388_696L
private const val URL = "/novel/the-quiet-tower/"
private const val NOW = 1_764_600_000_000L

/** The file `docs/media-sync.md`, "Novels", documents (desktop `tests/novels.rs` reads and re-encodes it too). */
private const val DOC_FILE =
    """{"at":1764500000000,"d":{"b":"Yorin","id":"IPAD","m":"iPad","n":"iPad","v":"1.60"},"fv":1,"mr":1,"s":{"c":[{"f":[0,0],"id":"cat-1","n":["Reading",1764],"o":[0,0],"x":[false,0]}],"n":[{"c":[["cat-1"],1764],"ch":[{"h":1764,"ht":600000,"i":{"d":0,"n":"Chapter 48","no":48,"vo":"Volume 2"},"ld":{"i":"IPAD","n":"iPad"},"lo":[{"l":"loc-48","p":0.4213},1764],"r":[false,1764],"u":"/novel/the-quiet-tower/chapter-48/"}],"ids":{"anilist":"100001"},"l":[{"a":1764400000000,"f":true},1764400000000],"s":3635821895227388696,"t":"The Quiet Tower","th":"https://novels.example/c.jpg","tr":[{"d":[[1764,0],1764],"id":7702,"l":[{"n":0,"p":false,"r":12345,"t":"Quiet","u":"https://hardcover.example/b/1"},1764],"p":[48,1764],"s":[1,1764],"sc":[8,1764],"x":[false,1764]}],"u":"/novel/the-quiet-tower/"}]}}"""

private fun device(id: String, name: String) = SyncPositionDevice(id, name)

private fun entry() = NovelSyncEntry(NovelSyncKey(SOURCE, URL))

private fun chapterWith(url: String, locator: String, progress: Double, at: Long, by: SyncPositionDevice) =
    NovelSyncChapter(
        url,
        locator = Stamped(NovelLocator(locator, progress), at),
        locatorDevice = by,
    )

private fun snapshot(vararg entries: NovelSyncEntry) = NovelSyncSnapshot(emptyList(), entries.toList())

private fun favorite(at: Long, title: String = "Novel") = entry().copy(
    title = title,
    library = Stamped(SyncLibraryState(true, 10), at),
)

class NovelSyncFileTest {
    @Test
    fun theDocumentedFileReadsAndReencodes() {
        val file = NovelSyncFile.decode(DOC_FILE.toByteArray())
        file.device.name shouldBe "iPad"
        val novel = file.snapshot.novels[0]
        novel.key.source shouldBe SOURCE
        novel.externalIds["anilist"] shouldBe "100001"
        novel.tracks[0].trackerId shouldBe 7702L
        val chapter = novel.chapters[0]
        chapter.info!!.volume shouldBe "Volume 2"
        chapter.locator.value.progress shouldBe 0.4213
        chapter.locatorDevice!!.name shouldBe "iPad"
        chapter.readMs shouldBe 600_000L
        String(file.json(), Charsets.UTF_8) shouldBe DOC_FILE
        val gz = file.encoded()
        gz[0] shouldBe 0x1F.toByte()
        gz[1] shouldBe 0x8B.toByte()
        NovelSyncFile.decode(gz) shouldBe file
    }

    @Test
    fun aNewerNovelsFormatIsRefused() {
        val json = """{"fv":9,"mr":9,"d":{"id":"Z","n":"Mac","b":"Yorin","m":"","v":""},"at":1,"s":{"c":[],"n":[]}}"""
        shouldThrow<FileError.NewerFormat> { NovelSyncFile.decode(json.toByteArray()) } shouldBe
            FileError.NewerFormat("Mac", 9)
    }

    @Test
    fun aMangaFileIsNotANovelsFile() {
        shouldThrow<FileError.Invalid> { NovelSyncFile.decode(fixture("ios-devices-format3.json")) }
    }
}

class NovelMergeTest {
    @Test
    fun theLocatorIsLastWriterWinsWithItsDevice() {
        val a = snapshot(entry().copy(chapters = listOf(chapterWith("/c/1", "far", 0.9, 2000, device("P", "iPhone")))))
        // Later and lower: reading the chapter again from the start lowers it everywhere
        val b = snapshot(entry().copy(chapters = listOf(chapterWith("/c/1", "start", 0.0, 3000, device("T", "iPad")))))
        val merged = SyncMerge.mergeNovels(listOf(a, b)).snapshot
        val chapter = merged.novels[0].chapters[0]
        chapter.locator.value.locator shouldBe "start"
        chapter.locatorDevice!!.id shouldBe "T"
        SyncMerge.mergeNovels(listOf(b, a)).snapshot shouldBe merged
        SyncMerge.mergeNovels(listOf(merged)).snapshot shouldBe merged
    }

    @Test
    fun readBeatsUnreadOnATieAndALaterUnreadWins() {
        fun withRead(read: Boolean, at: Long) =
            snapshot(entry().copy(chapters = listOf(NovelSyncChapter("/c/1", read = Stamped(read, at)))))
        val read = withRead(true, 1000)
        val unread = withRead(false, 1000)
        val later = withRead(false, 2000)
        SyncMerge.mergeNovels(listOf(read, unread)).snapshot.novels[0].chapters[0].read.value shouldBe true
        SyncMerge.mergeNovels(listOf(unread, read)).snapshot.novels[0].chapters[0].read.value shouldBe true
        SyncMerge.mergeNovels(listOf(read, later)).snapshot.novels[0].chapters[0].read.value shouldBe false
    }

    @Test
    fun libraryTombstonesIdsHistoryAndCategories() {
        val a = entry().copy(
            title = "A",
            library = Stamped(SyncLibraryState(true, 10), 1000),
            externalIds = mapOf("anilist" to "1"),
            categories = Stamped(listOf("c-a"), 1000),
            chapters = listOf(NovelSyncChapter("/c/1", lastRead = 500, readMs = 100)),
        )
        val b = entry().copy(
            title = "B",
            library = Stamped(SyncLibraryState(false, 10), 2000),
            externalIds = mapOf("mal" to "2"),
            categories = Stamped(listOf("c-b"), 1500),
            chapters = listOf(NovelSyncChapter("/c/1", lastRead = 900, readMs = 50, historyCleared = 950)),
        )
        val sa = NovelSyncSnapshot(listOf(SyncCategory("c-a", Stamped("Reading", 10))), listOf(a))
        val sb = NovelSyncSnapshot(listOf(SyncCategory("c-b", Stamped("reading ", 20))), listOf(b))
        val result = SyncMerge.mergeNovels(listOf(sa, sb))
        val novel = result.snapshot.novels[0]
        novel.library.value.favorite shouldBe false
        novel.externalIds.size shouldBe 2
        result.snapshot.categories.size shouldBe 1
        result.categoryAliases["c-b"] shouldBe "c-a"
        novel.categories.value shouldBe listOf("c-a")
        val chapter = novel.chapters[0]
        Triple(chapter.lastRead, chapter.readMs, chapter.historyCleared) shouldBe Triple(900L, 100L, 950L)
        chapter.hasHistory shouldBe false
    }

    @Test
    fun theLibrarySideThatChangedLastGivesTheDetails() {
        val a = favorite(1000, "Old title").copy(author = null, thumbnailUrl = "https://novels.example/a.jpg")
        val b = favorite(2000, "New title").copy(author = "Someone")
        val merged = SyncMerge.mergeNovels(listOf(snapshot(a), snapshot(b))).snapshot.novels[0]
        merged.title shouldBe "New title"
        merged.author shouldBe "Someone"
        merged.thumbnailUrl shouldBe "https://novels.example/a.jpg"
    }

    @Test
    fun trackersMergePerField() {
        val link = MediaSyncTrackLink(1, null, "T", "", 0, false)
        fun track(status: Pair<Long, Long>, progress: Pair<Double, Long>, deleted: Pair<Boolean, Long>) =
            MediaSyncTrack(
                7702,
                Stamped(link, 100),
                Stamped(status.first, status.second),
                Stamped.unset(0.0),
                Stamped(progress.first, progress.second),
                Stamped.unset(listOf(0L, 0L)),
                Stamped(deleted.first, deleted.second),
            )
        val a = snapshot(entry().copy(tracks = listOf(track(1L to 300, 10.0 to 100, false to 0))))
        val b = snapshot(entry().copy(tracks = listOf(track(2L to 200, 20.0 to 400, false to 0))))
        val t = SyncMerge.mergeNovels(listOf(a, b)).snapshot.novels[0].tracks[0]
        t.status.value to t.progress.value shouldBe (1L to 20.0)
        // A tombstone newer than the link removes it
        val gone = snapshot(entry().copy(tracks = listOf(track(0L to 0, 0.0 to 0, true to 500))))
        SyncMerge.mergeNovels(listOf(a, gone)).snapshot.novels[0].tracks[0].deleted.value shouldBe true
    }

    @Test
    fun positionHintNamesTheOtherDeviceAndChapter() {
        val row = PositionRow(5, "Chapter 2", 2.0, 421, false, 2000, "P", "iPhone", 2000)
        val hint = novelPositionHint(row, "M")!!
        hint.label shouldBe "Continue on iPhone · Ch. 2"
        hint.position shouldBe 421L
        hint.deviceId shouldBe "P"
        // On the phone itself the position is its own, a finished chapter is not offered, a number below zero
        // falls back to the chapter's name
        novelPositionHint(row, "P") shouldBe null
        novelPositionHint(row.copy(finished = true), "M") shouldBe null
        novelPositionHint(row.copy(number = -1.0), "M")!!.label shouldBe "Continue on iPhone · Chapter 2"
        novelPositionHint(row.copy(number = 2.5), "M")!!.label shouldBe "Continue on iPhone · Ch. 2.5"
        novelPositionHint(null, "M") shouldBe null
    }
}

class NovelEngineTest {
    private fun novelsStore() = FakeStore(
        novels = snapshot(
            favorite(5000).copy(
                chapters = listOf(chapterWith("/c/1", "{\"o\":1}", 0.3, 5000, device("AAA", "iPhone"))),
            ),
        ),
    )

    @Test
    fun installsExchangeNovelsThroughTheirOwnFiles() {
        TempFolder().use { folder ->
            val phone = novelsStore()
            val mac = FakeStore()
            runSync(folder.dir, phone, install("AAA", "iPhone"), NOW, novels = true).wroteNovels shouldBe true
            val second = runSync(folder.dir, mac, install("BBB", "Mac"), NOW, novels = true)
            second.novels.novelsAdded shouldBe 1
            second.wroteNovels shouldBe true
            second.changedLocal shouldBe true
            folder.novels.list()!!.sorted() shouldBe listOf("AAA.json.gz", "BBB.json.gz")
            mac.novels.novels[0].chapters[0].locator.value.locator shouldBe "{\"o\":1}"
            // Nothing changed: no rewrite until the heartbeat
            runSync(folder.dir, mac, install("BBB", "Mac"), NOW + 60_000, novels = true).wroteNovels shouldBe false
            runSync(folder.dir, mac, install("BBB", "Mac"), NOW + 7 * 3600 * 1000, novels = true)
                .wroteNovels shouldBe true
            // The manga file never holds a novel
            String(File(folder.devices, "BBB.json").readBytes()).contains("quiet-tower") shouldBe false
        }
    }

    @Test
    fun aDeviceThatNeverHadANovelWritesNoNovelsFile() {
        TempFolder().use { folder ->
            val report = runSync(folder.dir, FakeStore(), install("AAA", "Mac"), NOW, novels = true)
            report.wroteNovels shouldBe false
            folder.novels.exists() shouldBe false
            report.errors.isEmpty() shouldBe true
        }
    }

    @Test
    fun aDeviceWithoutNovelsEnabledLeavesTheNovelsFolderAlone() {
        TempFolder().use { folder ->
            val phone = novelsStore()
            runSync(folder.dir, phone, install("AAA", "iPhone"), NOW, novels = true)
            val before = File(folder.novels, "AAA.json.gz").readBytes()
            val mac = novelsStore()
            // Its own novels, a remote file and a newer one: none is read, written or reported
            File(folder.novels, "Z.json.gz").writeBytes(
                """{"fv":9,"mr":9,"d":{"id":"Z","n":"Mac","b":"Yorin","m":"","v":""},"at":1,"s":{"c":[],"n":[]}}"""
                    .toByteArray(),
            )
            val report = runSync(folder.dir, mac, install("BBB", "Mac"), NOW + 1000)
            report.wroteNovels shouldBe false
            report.novels shouldBe NovelSyncApplyReport()
            report.skippedNewer.isEmpty() shouldBe true
            File(folder.novels, "BBB.json.gz").exists() shouldBe false
            File(folder.novels, "AAA.json.gz").readBytes().toList() shouldBe before.toList()
        }
    }

    @Test
    fun newerNovelFormatsAreSkippedWithAReason() {
        TempFolder().use { folder ->
            folder.novels.mkdirs()
            File(folder.novels, "Z.json.gz").writeBytes(
                """{"fv":9,"mr":9,"d":{"id":"Z","n":"Mac","b":"Yorin","m":"","v":""},"at":1,"s":{"c":[],"n":[]}}"""
                    .toByteArray(),
            )
            val report = runSync(folder.dir, FakeStore(), install("AAA", "Mac"), NOW, novels = true)
            report.skippedNewer.size shouldBe 1
            report.skippedNewer[0].startsWith("novels/Z.json.gz: Mac uses a newer sync format") shouldBe true
        }
    }

    @Test
    fun placeholdersInNovelsArePendingAndForgettingRemovesTheFile() {
        TempFolder().use { folder ->
            folder.novels.mkdirs()
            File(folder.novels, ".AAA.json.gz.icloud").writeText("")
            val report = runSync(folder.dir, FakeStore(), install("BBB", "Mac"), NOW, novels = true)
            report.pending shouldBe listOf("novels/AAA.json.gz")
            File(folder.novels, "AAA.json.gz").writeText("x")
            forgetDevice(folder.dir, "AAA", "BBB") shouldBe 2
            folder.novels.list()!!.isEmpty() shouldBe true
        }
    }
}
