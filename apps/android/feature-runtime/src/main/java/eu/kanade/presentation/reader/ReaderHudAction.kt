package eu.kanade.presentation.reader

sealed interface ReaderHudAction {
    data object NavigateBack : ReaderHudAction
    data object ToggleMenu : ReaderHudAction
    data object PreviousChapter : ReaderHudAction
    data object NextChapter : ReaderHudAction

    /** Zero-based viewer index, independent of the slider direction. */
    data class SeekPage(val page: Int) : ReaderHudAction

    data object FinishSeek : ReaderHudAction
    data object OpenReadingMode : ReaderHudAction
    data object OpenTranslate : ReaderHudAction
    data object OpenRotation : ReaderHudAction
    data object OpenSettings : ReaderHudAction
    data object OpenShortcuts : ReaderHudAction
    data object OpenChapters : ReaderHudAction
    data object ToggleBookmark : ReaderHudAction
    data object BookmarkPage : ReaderHudAction
    data object ToggleAutoScroll : ReaderHudAction
    data object ToggleCropBorders : ReaderHudAction
    data object CaptureScreenshot : ReaderHudAction
    data object CaptureLongScreenshot : ReaderHudAction
    data object MakeCard : ReaderHudAction
    data object ToggleWebView : ReaderHudAction
    data object OpenBrowser : ReaderHudAction
    data object ShareChapter : ReaderHudAction
    data object OpenPageActions : ReaderHudAction
    data object SavePage : ReaderHudAction
    data object SharePage : ReaderHudAction
    data object OpenSleepTimer : ReaderHudAction
    data object ToggleReadingOrder : ReaderHudAction
}
