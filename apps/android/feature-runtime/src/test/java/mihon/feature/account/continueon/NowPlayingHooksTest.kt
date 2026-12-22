package mihon.feature.account.continueon

import eu.kanade.tachiyomi.ui.player.PlaybackEvent
import io.kotest.matchers.shouldBe
import io.mockk.coEvery
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import mihon.feature.account.AccountPreferences
import mihon.feature.account.YorinAccount
import org.junit.jupiter.api.Test
import shiori.domain.media.model.Media
import shiori.domain.media.model.MediaEpisode
import shiori.domain.media.model.MediaKind
import yorin.account.NowPlayingRecord

private class FakeSink(private val enabled: Boolean = true, private val clock: () -> Long) : NowPlayingSink {
    val sent = mutableListOf<NowPlayingRecord>()
    val later = mutableListOf<NowPlayingRecord>()
    override val active get() = enabled
    override val deviceId = "me"
    override fun now() = clock()
    override fun publish(record: NowPlayingRecord) {
        sent += record
    }
    override fun publishReadingLater(record: NowPlayingRecord) {
        later += record
    }
}

@OptIn(ExperimentalCoroutinesApi::class)
class NowPlayingHooksTest {

    private fun episode(id: Long, season: Double, number: Double) = MediaEpisode.create("u$id", "E$number").copy(
        id = id,
        seasonNumber = season,
        episodeNumber = number,
    )

    private val media = Media.create(7, "series/tt1", "Frieren").copy(kind = MediaKind.TV, thumbnailUrl = "c")

    private fun TestScope.video(sink: FakeSink, last: Long? = 2) = NowPlayingVideoHooks(
        sink = sink,
        scope = this,
        media = media,
        sourceName = "Cinemeta",
        lastEpisodeId = last,
        clock = { currentTime },
        heartbeatMs = 60_000,
    )

    @Test
    fun `play, seek, pause and close are published with the running position`() = runTest {
        val sink = FakeSink { currentTime }
        val hooks = video(sink)
        val e1 = episode(1, 1.0, 4.0)
        hooks.playback(e1, PlaybackEvent.PLAY, 10_000, 100_000)
        sink.sent.single().apply {
            state shouldBe NowPlayingRecord.State.PLAYING
            unitKey shouldBe "ep:1:4"
            unitLabel shouldBe "S1 E4"
            itemKey shouldBe "media:7:series/tt1"
            position shouldBe 10_000
            length shouldBe 100_000
            source shouldBe NowPlayingRecord.Origin("7", "Cinemeta")
        }
        advanceTimeBy(5_000)
        // Playing on as expected: no write.
        hooks.progress(e1, 15_000)
        sink.sent.size shouldBe 1
        // A jump of more than 3 s is a seek.
        hooks.progress(e1, 60_000)
        sink.sent.size shouldBe 2
        sink.sent.last().position shouldBe 60_000
        advanceTimeBy(2_000)
        hooks.playback(e1, PlaybackEvent.PAUSE, 62_000, 100_000)
        sink.sent.last().state shouldBe NowPlayingRecord.State.PAUSED
        sink.sent.last().position shouldBe 62_000
        hooks.playback(e1, PlaybackEvent.CLOSE, 62_000, 100_000)
        sink.sent.last().state shouldBe NowPlayingRecord.State.PAUSED
        hooks.close()
    }

    @Test
    fun `a playing video repeats its record every 60 s and stops when paused`() = runTest {
        val sink = FakeSink { currentTime }
        val hooks = video(sink)
        val e1 = episode(1, 1.0, 4.0)
        hooks.playback(e1, PlaybackEvent.PLAY, 0, 1_000_000)
        advanceTimeBy(60_001)
        sink.sent.size shouldBe 2
        sink.sent.last().position shouldBe 60_000
        advanceTimeBy(60_000)
        sink.sent.size shouldBe 3
        hooks.playback(e1, PlaybackEvent.PAUSE, 120_000, 1_000_000)
        val count = sink.sent.size
        advanceTimeBy(300_000)
        sink.sent.size shouldBe count
        hooks.close()
    }

    @Test
    fun `finishing the last episode publishes finished`() = runTest {
        val sink = FakeSink { currentTime }
        val hooks = video(sink, last = 2)
        val first = episode(1, 1.0, 1.0)
        val last = episode(2, 1.0, 2.0)
        hooks.playback(first, PlaybackEvent.PLAY, 0, 1_000)
        hooks.watched(first)
        hooks.playback(first, PlaybackEvent.PAUSE, 990, 1_000)
        sink.sent.last().state shouldBe NowPlayingRecord.State.PAUSED
        hooks.playback(last, PlaybackEvent.PLAY, 0, 1_000)
        hooks.watched(last)
        hooks.playback(last, PlaybackEvent.PAUSE, 990, 1_000)
        sink.sent.last().state shouldBe NowPlayingRecord.State.FINISHED
        sink.sent.last().position shouldBe 1_000
        hooks.close()
    }

    @Test
    fun `nothing is published while sharing is off, and a movie has its single unit`() = runTest {
        val sink = FakeSink(enabled = false) { currentTime }
        val hooks = video(sink)
        hooks.playback(episode(1, 1.0, 4.0), PlaybackEvent.PLAY, 0, 1_000)
        sink.sent.size shouldBe 0
        hooks.close()

        val movieSink = FakeSink { currentTime }
        val movie = NowPlayingVideoHooks(
            sink = movieSink,
            scope = this,
            media = media.copy(kind = MediaKind.MOVIE),
            sourceName = "Cinemeta",
            lastEpisodeId = 1,
            clock = { currentTime },
        )
        movie.playback(episode(1, -1.0, -1.0), PlaybackEvent.PAUSE, 500, 1_000)
        movieSink.sent.single().unitKey shouldBe "ep:0:1"
        movieSink.sent.single().unitLabel shouldBe ""
        movie.close()
    }

    @Test
    fun `reading publishes a new chapter now and page turns later, the last page of the last chapter finishes`() {
        val sink = FakeSink { 1_000 }
        val hooks = NowPlayingReadingHooks(sink, 5, "Source", "/m/1", "Dungeon Meshi", "cover")
        val ch42 = NowPlayingReadingHooks.Unit("/c/42", "Ch. 42")
        hooks.page(ch42, 0, 31, isLastChapter = false)
        sink.sent.single().apply {
            unitKey shouldBe "ch:/c/42"
            itemKey shouldBe "manga:5:/m/1"
            position shouldBe 0
            length shouldBe 31
            state shouldBe NowPlayingRecord.State.PAUSED
            unitLabel shouldBe "Ch. 42"
        }
        hooks.page(ch42, 13, 31, isLastChapter = false)
        sink.sent.size shouldBe 1
        sink.later.single().position shouldBe 13
        hooks.close()
        sink.sent.size shouldBe 2
        sink.sent.last().position shouldBe 13
        val last = NowPlayingReadingHooks.Unit("/c/43", "Ch. 43")
        hooks.page(last, 30, 31, isLastChapter = true)
        sink.sent.last().state shouldBe NowPlayingRecord.State.FINISHED
    }

    private val page = NowPlayingRecord(
        "d", "TV", NowPlayingRecord.Kind.MANGA, "manga:5:/m/1", "ch:/c/42", 1, 4,
        NowPlayingRecord.State.PAUSED, 1,
    )

    private fun watchNext(writes: MutableList<NowPlayingRecord>) = mockk<WatchNextPublisher> {
        every { active } returns true
        every { publish(any()) } answers { writes += firstArg<NowPlayingRecord>() }
    }

    @Test
    fun `with cloud sharing off a finished chapter supersedes queued Watch Next page turns`() = runTest {
        val writes = mutableListOf<NowPlayingRecord>()
        val preferences = mockk<AccountPreferences> { every { shareNowPlaying.get() } returns false }
        val publisher = NowPlayingPublisher(mockk(), preferences, watchNext(writes), this)
        publisher.publishReadingLater(page)
        advanceTimeBy(NowPlayingPublisher.READING_DEBOUNCE_MS + 1)
        writes shouldBe listOf(page)

        publisher.publishReadingLater(page.copy(position = 2))
        advanceTimeBy(1_000)
        val finished = page.copy(position = 3, state = NowPlayingRecord.State.FINISHED)
        publisher.publish(finished)
        advanceTimeBy(NowPlayingPublisher.READING_DEBOUNCE_MS + 1)

        writes shouldBe listOf(page, finished)
    }

    @Test
    fun `switching titles preserves each launcher tile but only the latest cloud record`() = runTest {
        val launcher = mutableListOf<NowPlayingRecord>()
        val cloud = mutableListOf<NowPlayingRecord>()
        val preferences = mockk<AccountPreferences> { every { shareNowPlaying.get() } returns true }
        val account = mockk<YorinAccount> {
            every { canUseNowPlaying } returns true
            coEvery { nowPlayingSet(any()) } answers { cloud += firstArg<NowPlayingRecord>() }
        }
        val publisher = NowPlayingPublisher(account, preferences, watchNext(launcher), this)
        val latestPage = page.copy(position = 2)
        val otherBook = page.copy(itemKey = "manga:5:/m/2")
        val video = page.copy(kind = NowPlayingRecord.Kind.MEDIA, itemKey = "media:7:tt1", unitKey = "ep:1:1")

        publisher.publishReadingLater(page)
        publisher.publishReadingLater(latestPage)
        advanceTimeBy(1_000)
        launcher shouldBe emptyList()

        publisher.publishReadingLater(otherBook)
        launcher shouldBe listOf(latestPage)
        advanceTimeBy(1_000)
        cloud shouldBe emptyList()

        publisher.publish(video)
        advanceTimeBy(NowPlayingPublisher.READING_DEBOUNCE_MS + 1)
        launcher shouldBe listOf(latestPage, otherBook, video)
        cloud shouldBe listOf(video)
    }

    @Test
    fun `on phones a video supersedes a queued page without publishing a launcher tile`() = runTest {
        val cloud = mutableListOf<NowPlayingRecord>()
        val preferences = mockk<AccountPreferences> { every { shareNowPlaying.get() } returns true }
        val account = mockk<YorinAccount> {
            every { canUseNowPlaying } returns true
            coEvery { nowPlayingSet(any()) } answers { cloud += firstArg<NowPlayingRecord>() }
        }
        val launcher = mockk<WatchNextPublisher> { every { active } returns false }
        val publisher = NowPlayingPublisher(account, preferences, launcher, this)
        val video = page.copy(kind = NowPlayingRecord.Kind.MEDIA, itemKey = "media:7:tt1", unitKey = "ep:1:1")

        publisher.publishReadingLater(page)
        advanceTimeBy(NowPlayingPublisher.READING_DEBOUNCE_MS - 1)
        publisher.publish(video)
        advanceTimeBy(NowPlayingPublisher.READING_DEBOUNCE_MS + 1)

        cloud shouldBe listOf(video)
    }

    @Test
    fun `positions read as clocks and fractions`() {
        ContinueOnFormat.clock(1_421_000) shouldBe "23:41"
        ContinueOnFormat.clock(4_325_000) shouldBe "1:12:05"
        val media = NowPlayingRecord(
            "d", "D", NowPlayingRecord.Kind.MEDIA, "k", "u", 1_450_000, 1_450_000, NowPlayingRecord.State.PAUSED, 1,
        )
        ContinueOnFormat.fraction(media, 725_000) shouldBe 0.5f
        ContinueOnFormat.fraction(media.copy(length = 0), 1) shouldBe 0f
        val manga = media.copy(kind = NowPlayingRecord.Kind.MANGA, position = 13, length = 31)
        ContinueOnFormat.page(manga) shouldBe 14
        ContinueOnFormat.fraction(manga, 13) shouldBe 14f / 31f
    }
}
