package mihon.feature.discord

import android.app.Activity
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import tachiyomi.core.common.preference.InMemoryPreferenceStore

private class FakeClient : DiscordClient {
    val calls = mutableListOf<String>()
    val images = mutableListOf<String>()
    override val link: StateFlow<DiscordLink> = MutableStateFlow<DiscordLink>(DiscordLink.UsingApp)
    override var onPresenceFailed: ((Long) -> Unit)? = null
    override fun start() {
        calls += "start"
    }
    override fun stop() {
        calls += "stop"
    }
    override fun runCallbacks() = Unit
    override fun setActivity(activity: DiscordActivity) {
        calls += "set ${activity.state}"
        images += activity.largeImage
    }
    override fun clearActivity() {
        calls += "clear"
    }
    override fun connect(activity: Activity) = Unit
    override fun disconnect() = Unit
}

@OptIn(ExperimentalCoroutinesApi::class)
class DiscordPresenceTest {

    private fun TestScope.presence(
        client: FakeClient,
        on: Boolean = true,
        covers: CoverLookup = NoCoverLookup,
    ): DiscordPresence {
        val preferences = DiscordPreferences(InMemoryPreferenceStore())
        preferences.enabled.set(on)
        return DiscordPresence(preferences, client, backgroundScope, covers, clock = { currentTime })
    }

    private fun episode(number: Double, playing: Boolean = true) = PresenceEvent(
        kind = PresenceEvent.Kind.EPISODE,
        title = "Frieren",
        playing = playing,
        episode = number,
        positionMs = 0,
        durationMs = 1_440_000,
    )

    private fun page(n: Int) = PresenceEvent(
        kind = PresenceEvent.Kind.MANGA,
        title = "Dandadan",
        episode = 152.0,
        page = n,
        pageCount = 20,
        openedAtMs = 1,
    )

    @Test
    fun `off sends nothing and never starts the SDK`() = runTest {
        val client = FakeClient()
        val presence = presence(client, on = false)
        presence.update(episode(5.0))
        runCurrent()
        client.calls shouldBe emptyList()
    }

    @Test
    fun `at most one update every 4 s, the newest wins`() = runTest {
        val client = FakeClient()
        val presence = presence(client)
        presence.update(episode(1.0))
        runCurrent()
        presence.update(episode(2.0))
        presence.update(episode(3.0))
        runCurrent()
        client.calls shouldContainExactly listOf("start", "set E1")
        advanceTimeBy(4_000)
        runCurrent()
        client.calls shouldContainExactly listOf("start", "set E1", "set E3")
    }

    @Test
    fun `page turns settle for 15 s`() = runTest {
        val client = FakeClient()
        val presence = presence(client)
        presence.update(page(1))
        runCurrent()
        presence.update(page(2), slow = true)
        runCurrent()
        advanceTimeBy(14_000)
        runCurrent()
        client.calls.count { it.startsWith("set") } shouldBe 1
        advanceTimeBy(1_001)
        runCurrent()
        client.calls.count { it.startsWith("set") } shouldBe 2
    }

    @Test
    fun `closing clears, and a reader closing leaves a video alone`() = runTest {
        val client = FakeClient()
        val presence = presence(client)
        presence.update(episode(1.0))
        runCurrent()
        presence.stop(reading = true)
        advanceTimeBy(5_000)
        client.calls.last() shouldBe "set E1"
        presence.stop(reading = false)
        advanceTimeBy(5_000)
        client.calls.last() shouldBe "clear"
    }

    @Test
    fun `paused for 10 minutes leaves the profile`() = runTest {
        val client = FakeClient()
        val presence = presence(client)
        presence.update(episode(1.0, playing = false))
        runCurrent()
        client.calls.last() shouldBe "set Paused · E1"
        advanceTimeBy(DiscordPresence.PAUSE_LIMIT_MS + 5_000)
        client.calls.last() shouldBe "clear"
    }

    @Test
    fun `a rejected update is tried again after 10 s`() = runTest {
        val client = FakeClient()
        val presence = presence(client)
        presence.update(episode(1.0))
        runCurrent()
        client.onPresenceFailed!!(0)
        runCurrent()
        advanceTimeBy(9_000)
        client.calls.count { it.startsWith("set") } shouldBe 1
        advanceTimeBy(2_000)
        client.calls.count { it.startsWith("set") } shouldBe 2
    }

    @Test
    fun `the logo goes first, the AniList cover follows once, once per title`() = runTest {
        var searches = 0
        val lookup = object : CoverLookup {
            override suspend fun byId(id: Long, manga: Boolean): ResolvedCover? = null
            override suspend fun search(kind: PresenceEvent.Kind, title: String): ResolvedCover? {
                searches++
                return ResolvedCover("https://s4.anilist.co/c.jpg", adult = false)
            }
        }
        val client = FakeClient()
        val presence = presence(client, covers = lookup)
        val event = page(1).copy(cover = "https://my-source.example/c.jpg")
        presence.update(event)
        runCurrent()
        advanceTimeBy(5_000)
        runCurrent()
        client.images shouldContainExactly listOf("logo", "https://s4.anilist.co/c.jpg")
        presence.update(page(2).copy(cover = event.cover), slow = true)
        advanceTimeBy(20_000)
        runCurrent()
        searches shouldBe 1
        client.images.last() shouldBe "https://s4.anilist.co/c.jpg"
    }
}
