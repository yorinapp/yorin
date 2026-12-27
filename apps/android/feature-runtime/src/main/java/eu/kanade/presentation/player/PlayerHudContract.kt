package eu.kanade.presentation.player

sealed interface PlayerHudAction {
    sealed interface Playback : PlayerHudAction

    data object TogglePlayPause : Playback
    data class SeekTo(val positionMs: Long) : Playback
    data class SeekBy(val deltaMs: Long) : Playback
    data object NextEpisode : Playback
    data object PreviousEpisode : Playback
    data object ToggleLock : Playback
    data object CycleResizeMode : Playback
    data class SetZoom(val zoom: Float) : Playback
    data class HoldBoost(val enabled: Boolean) : Playback
    data object SkipIntro : Playback
    data object Retry : Playback
    data object StartOver : Playback
    data object PlayUpNext : Playback
    data object CancelUpNext : Playback
    data object ConfirmExit : Playback

    data class OpenPanel(val panel: PlayerSheet) : PlayerHudAction
    data object ClosePanel : PlayerHudAction
    data object EnterPip : PlayerHudAction
    data object ToggleFullscreen : PlayerHudAction
    data object OpenTitle : PlayerHudAction
    data object Back : PlayerHudAction
}

sealed interface PlayerPanelState {
    data object Closed : PlayerPanelState

    fun back(supportsTouchGestures: Boolean): PlayerPanelState =
        if (!supportsTouchGestures && (this == PlayerSheet.SUBTITLE_STYLE || this == PlayerSheet.TRANSLATE)) {
            PlayerSheet.AUDIO_SUBS
        } else {
            Closed
        }
}

enum class PlayerSheet : PlayerPanelState {
    SPEED,
    AUDIO_SUBS,
    SUBTITLE_STYLE,
    TRANSLATE,
    QUALITY,
    SOURCES,
    EPISODES,
    MORE,
}

fun seekStepMs(repeats: Int, stepMs: Long): Long = when {
    repeats > 24 -> 60_000L
    repeats > 8 -> 30_000L
    else -> stepMs
}
