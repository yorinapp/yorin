package yorin.sync

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class MergeTest {
    @Test
    fun laterChangeWinsPerFieldAndReadRaces() {
        val first = snap(manga(true, 1) { it.copy(viewerFlags = Stamped(1L, 10), chapterFlags = Stamped(5L, 30)) })
        val second = snap(manga(true, 1) { it.copy(viewerFlags = Stamped(2L, 20), chapterFlags = Stamped(6L, 25)) })
        val result = SyncMerge.merge(listOf(first, second)).snapshot.manga[0]
        result.viewerFlags shouldBe Stamped(2L, 20)
        result.chapterFlags shouldBe Stamped(5L, 30)

        val readLatest = snap(manga(true, 1) { it.copy(chapters = listOf(chapter("/c/1", true, 30))) })
        val unreadSame = snap(manga(true, 1) { it.copy(chapters = listOf(chapter("/c/1", false, 30))) })
        for (order in listOf(listOf(readLatest, unreadSame), listOf(unreadSame, readLatest))) {
            SyncMerge.merge(order).snapshot.manga[0].chapters[0].read.value shouldBe true
        }
    }

    @Test
    fun mergeIsIdempotentAndOrderIndependentAcrossThreeDevices() {
        val a = SyncSnapshot(
            listOf(SyncCategory("a", Stamped("Reading", 3))),
            listOf(
                manga(true, 5) {
                    it.copy(
                        categories = Stamped(listOf("a"), 5),
                        chapters = listOf(chapter("/c/1", true, 6), chapter("/c/2", true, 8)),
                    )
                },
            ),
        )
        val b = SyncSnapshot(
            listOf(SyncCategory("a", Stamped("Now reading", 9))),
            listOf(
                manga(true, 5) {
                    it.copy(
                        chapters = listOf(chapter("/c/2", false, 12)),
                        customInfo = Stamped(SyncCustomInfo(title = "Mine"), 11),
                        tracks = listOf(
                            SyncTrack(
                                2,
                                Stamped(SyncTrackLink(42, null, "On AniList", "", 0, false), 1),
                                Stamped(1L, 10),
                                Stamped.unset(0.0),
                                Stamped.unset(0.0),
                                Stamped.unset(false),
                            ),
                        ),
                    )
                },
            ),
        )
        val c = snap(manga(false, 4) { it.copy(viewerFlags = Stamped(3L, 2)) })
        val orders = listOf(
            listOf(a, b, c),
            listOf(a, c, b),
            listOf(b, a, c),
            listOf(b, c, a),
            listOf(c, a, b),
            listOf(c, b, a),
        )
        val results = orders.map { SyncMerge.merge(it) }
        results.all { it == results[0] } shouldBe true
        val result = results[0]
        SyncMerge.merge(listOf(result.snapshot)) shouldBe result
        SyncMerge.merge(listOf(result.snapshot, a, b, c)).snapshot shouldBe result.snapshot
        val entry = result.snapshot.manga[0]
        entry.library.value.favorite shouldBe true
        entry.chapters.map { it.read.value } shouldBe listOf(true, false)
        entry.customInfo.value!!.title shouldBe "Mine"
        entry.viewerFlags.value shouldBe 3L
        entry.tracks[0].status.value shouldBe 1L
        result.snapshot.categories[0].name.value shouldBe "Now reading"
    }

    @Test
    fun sameNameCategoriesAliasToSmallestId() {
        val first = SyncSnapshot(
            listOf(SyncCategory("b", Stamped("Reading", 1)), SyncCategory("c", Stamped("Done", 1))),
            listOf(manga(true, 1) { it.copy(categories = Stamped(listOf("b", "c"), 4)) }),
        )
        val second = SyncSnapshot(listOf(SyncCategory("a", Stamped("reading ", 2))), emptyList())
        val result = SyncMerge.merge(listOf(first, second))
        result.categoryAliases shouldBe mapOf("b" to "a")
        result.snapshot.categories.map { it.id } shouldBe listOf("a", "c")
        result.snapshot.manga[0].categories.value shouldBe listOf("a", "c")

        val renamed = SyncCategory("a", Stamped("Current", 20))
        val deleted = SyncCategory("a", Stamped.unset(""), deleted = Stamped(true, 10))
        val after = SyncMerge.merge(
            listOf(SyncSnapshot(listOf(renamed), emptyList()), SyncSnapshot(listOf(deleted), emptyList())),
        )
        after.snapshot.categories[0].deleted.value shouldBe true
    }

    @Test
    fun positionsCarryTheirDevice() {
        val phone = SyncPositionDevice("P", "iPhone")
        val tablet = SyncPositionDevice("T", "iPad")
        val older = SyncChapter("/c/1", lastPageRead = Stamped(4L, 100), lastPageDevice = phone)
        val newer = SyncChapter("/c/1", lastPageRead = Stamped(9L, 200), lastPageDevice = tablet)
        for (order in listOf(listOf(older, newer), listOf(newer, older))) {
            val merged = SyncMerge.mergeChapters(order)
            merged[0].lastPageRead.value shouldBe 9L
            merged[0].lastPageDevice shouldBe tablet
        }
        val relayed = SyncChapter("/c/1", lastPageRead = Stamped(4L, 100))
        for (order in listOf(listOf(older, relayed), listOf(relayed, older))) {
            SyncMerge.mergeChapters(order)[0].lastPageDevice shouldBe phone
        }
    }

    @Test
    fun keepsTheLatestUpdateFetchTime() {
        fun withFetch(f: Long?) = SyncChapter("/c/1", info = SyncChapterInfo("Ch", 1.0, null, 0, 0, f))
        val merged = SyncMerge.mergeChapters(listOf(withFetch(null), withFetch(5), withFetch(9)))
        merged[0].info!!.dateFetch shouldBe 9L
    }

    @Test
    fun mediaMergeIsOrderIndependentAndKeepsTheWinningDevice() {
        fun snapshot(position: Long, at: Long, device: String, seen: Boolean, seenAt: Long): MediaSyncSnapshot {
            val episode = MediaSyncEpisode(
                "/x/1",
                position = Stamped(position, at),
                positionDevice = SyncPositionDevice(device, device),
                seen = Stamped(seen, seenAt),
            )
            return MediaSyncSnapshot(
                emptyList(),
                listOf(MediaSyncEntry(MediaSyncKey(1, "/x"), episodes = listOf(episode))),
            )
        }
        val early = snapshot(900_000, 100, "A", true, 100)
        val late = snapshot(30_000, 200, "B", false, 0)
        val forward = SyncMerge.mergeMedia(listOf(early, late)).snapshot
        val backward = SyncMerge.mergeMedia(listOf(late, early)).snapshot
        forward shouldBe backward
        val merged = forward.media[0].episodes[0]
        merged.position.value shouldBe 30_000L
        merged.positionDevice!!.id shouldBe "B"
        merged.seen.value shouldBe true
        SyncMerge.mergeMedia(listOf(forward)).snapshot shouldBe forward
    }

    @Test
    fun hintsOfAnotherDevice() {
        val row = PositionRow(1, "Ch. 5", null, 22, false, 1_764_400_003_000, "AAA", "iPhone", 1_764_400_003_000)
        val hint = mangaPositionHint(row, "MAC")!!
        hint.label shouldBe "Continue from page 23 · iPhone"
        hint.deviceId shouldBe "AAA"
        mangaPositionHint(row, "AAA") shouldBe null
        mangaPositionHint(row.copy(deviceAt = 5), "MAC") shouldBe null
        mangaPositionHint(row.copy(position = 0), "MAC") shouldBe null
        mangaPositionHint(row.copy(finished = true), "MAC") shouldBe null
        val watch = row.copy(number = 5.0, position = 751_000, deviceName = "")
        mediaPositionHint(watch, "MAC")!!.label shouldBe "Continue at 12:31 · another device"
        mediaPositionHint(watch.copy(position = 4000), "MAC") shouldBe null
    }
}
