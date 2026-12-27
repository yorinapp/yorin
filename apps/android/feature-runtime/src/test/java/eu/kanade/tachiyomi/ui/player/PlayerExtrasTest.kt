package eu.kanade.tachiyomi.ui.player

import android.view.KeyEvent
import io.kotest.matchers.shouldBe
import mihon.feature.media.core.SkipMode
import mihon.feature.media.core.SkipModes
import mihon.feature.media.core.SkipToggles
import org.junit.jupiter.api.Test
import tachiyomi.core.common.preference.InMemoryPreferenceStore
import tachiyomi.presentation.core.util.GamepadMaps

class PlayerExtrasTest {

    @Test
    fun `sleep timer counts down and end of episode never expires on its own`() {
        val timer = SleepTimer.minutes(15, nowMs = 1_000)
        timer.remainingMs(1_000) shouldBe 15 * 60_000L
        timer.expired(15 * 60_000L) shouldBe false
        timer.expired(15 * 60_000L + 1_000) shouldBe true
        timer.remainingMs(99 * 60_000L) shouldBe 0L
        SleepTimer.endOfEpisode().expired(Long.MAX_VALUE) shouldBe false
        SleepTimer.endOfEpisode().remainingMs(0) shouldBe null
    }

    @Test
    fun `prefetch starts at 85 percent of a known duration`() {
        PlayerViewModel.shouldPrefetch(positionMs = 849, durationMs = 1_000) shouldBe false
        PlayerViewModel.shouldPrefetch(positionMs = 850, durationMs = 1_000) shouldBe true
        PlayerViewModel.shouldPrefetch(positionMs = 5_000, durationMs = 0) shouldBe false
    }

    @Test
    fun `every player button resolves on TV and mobile gamepads`() {
        val shortcuts = mapOf(
            KeyEvent.KEYCODE_BUTTON_L1 to PlayerShortcut.SEEK_BACK,
            KeyEvent.KEYCODE_BUTTON_R1 to PlayerShortcut.SEEK_FORWARD,
            KeyEvent.KEYCODE_BUTTON_L2 to PlayerShortcut.PREVIOUS,
            KeyEvent.KEYCODE_BUTTON_R2 to PlayerShortcut.NEXT,
            KeyEvent.KEYCODE_BUTTON_X to PlayerShortcut.PLAY_PAUSE,
            KeyEvent.KEYCODE_BUTTON_Y to PlayerShortcut.SUBTITLES,
        )
        GamepadMaps.PLAYER.keys shouldBe shortcuts.keys + KeyEvent.KEYCODE_BUTTON_START
        for ((button, key) in GamepadMaps.PLAYER) {
            if (button == KeyEvent.KEYCODE_BUTTON_START) {
                key shouldBe KeyEvent.KEYCODE_MENU
                continue
            }
            val expected = shortcuts.getValue(button)
            PlayerShortcuts.action(key, false, allowMediaTransport = true) shouldBe expected
        }
    }

    @Test
    fun `transport keys stay with the system for phone headsets but not gamepads`() {
        val actions = mapOf(
            KeyEvent.KEYCODE_MEDIA_PLAY to PlayerShortcut.PLAY,
            KeyEvent.KEYCODE_MEDIA_PAUSE to PlayerShortcut.PAUSE,
            KeyEvent.KEYCODE_MEDIA_STOP to PlayerShortcut.STOP,
            KeyEvent.KEYCODE_MEDIA_REWIND to PlayerShortcut.SEEK_BACK,
            KeyEvent.KEYCODE_MEDIA_FAST_FORWARD to PlayerShortcut.SEEK_FORWARD,
        )
        for ((key, action) in actions) {
            PlayerShortcuts.action(key, false, allowMediaTransport = true) shouldBe action
            PlayerShortcuts.action(key, false) shouldBe null
        }
    }

    @Test
    fun `keyboard shortcuts`() {
        PlayerShortcuts.action(KeyEvent.KEYCODE_SPACE, false) shouldBe PlayerShortcut.PLAY_PAUSE
        PlayerShortcuts.action(KeyEvent.KEYCODE_K, false) shouldBe PlayerShortcut.PLAY_PAUSE
        PlayerShortcuts.action(KeyEvent.KEYCODE_DPAD_LEFT, false) shouldBe PlayerShortcut.SEEK_BACK
        PlayerShortcuts.action(KeyEvent.KEYCODE_L, false) shouldBe PlayerShortcut.SEEK_FORWARD
        PlayerShortcuts.action(KeyEvent.KEYCODE_N, true) shouldBe PlayerShortcut.NEXT
        PlayerShortcuts.action(KeyEvent.KEYCODE_N, false) shouldBe null
        PlayerShortcuts.action(KeyEvent.KEYCODE_PERIOD, true) shouldBe PlayerShortcut.SPEED_UP
        PlayerShortcuts.action(KeyEvent.KEYCODE_LEFT_BRACKET, false) shouldBe PlayerShortcut.SPEED_DOWN
        PlayerShortcuts.action(KeyEvent.KEYCODE_F, false) shouldBe PlayerShortcut.FULLSCREEN
        PlayerShortcuts.action(KeyEvent.KEYCODE_VOLUME_UP, false) shouldBe null
    }

    @Test
    fun `settings defaults`() {
        val preferences = PlayerPreferences(InMemoryPreferenceStore())
        preferences.snapshot() shouldBe PlayerSettings()
        preferences.snapshot(metered = true) shouldBe PlayerSettings()
        preferences.backgroundPlay.get() shouldBe false
        preferences.pipOnLeave.get() shouldBe true
        preferences.cellularStreaming.get() shouldBe CellularStreaming.ALWAYS
        preferences.watchedPercent.get() shouldBe 90
        preferences.doubleTapSeconds.get() shouldBe 10
        preferences.preferredSubtitleLanguages.get() shouldBe PlayerPreferences.defaultSubtitleLanguages()
        preferences.subtitleStyle() shouldBe SubtitleStyle()
        PlayerSettings().skipModes shouldBe SkipModes(SkipMode.BUTTON, SkipMode.BUTTON, SkipMode.BUTTON)
        PlayerSettings().skipToggles shouldBe SkipToggles()
    }

    @Test
    fun `preferred languages keep the settings order`() {
        PlayerPreferences.orderedLanguages(setOf("ja", "en", "zz")) shouldBe listOf("en", "ja", "zz")
    }

    @Test
    fun `start in full screen is off until the user turns it on`() {
        PlayerPreferences(InMemoryPreferenceStore()).startFullscreen.get() shouldBe false
        PlayerPreferences(InMemoryPreferenceStore()).startFullscreen.key() shouldBe "pref_player_start_fullscreen"
    }
}
