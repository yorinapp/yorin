package eu.kanade.tachiyomi.ui.player

import eu.kanade.presentation.player.PlayerHudAction
import eu.kanade.presentation.player.PlayerPanelState
import eu.kanade.presentation.player.PlayerSheet
import eu.kanade.presentation.player.seekStepMs
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class PlayerHudContractTest {

    @Test
    fun `D-pad Back returns from subtitle style to tracks before closing`() {
        val style = PlayerHudAction.OpenPanel(PlayerSheet.SUBTITLE_STYLE).panel
        val tracks = style.back(supportsTouchGestures = false)
        assertEquals(PlayerSheet.AUDIO_SUBS, tracks)
        assertEquals(PlayerPanelState.Closed, tracks.back(supportsTouchGestures = false))
    }

    @Test
    fun `touch Back dismisses every sheet directly`() {
        PlayerSheet.entries.forEach { sheet ->
            assertEquals(PlayerPanelState.Closed, sheet.back(supportsTouchGestures = true))
        }
    }

    @Test
    fun `held direction accelerates after eight and twenty four repeats`() {
        assertEquals(5_000L, seekStepMs(8, 5_000L))
        assertEquals(30_000L, seekStepMs(9, 5_000L))
        assertEquals(30_000L, seekStepMs(24, 5_000L))
        assertEquals(60_000L, seekStepMs(25, 5_000L))
    }
}
