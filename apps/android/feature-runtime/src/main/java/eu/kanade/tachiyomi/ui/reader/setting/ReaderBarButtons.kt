package eu.kanade.tachiyomi.ui.reader.setting

/** The buttons of the Regular style's bottom bar that can be chosen and ordered; Settings always stays last. */
enum class ReaderBarButton(val id: String) {
    READING_MODE("readingMode"),
    TRANSLATE("translate"),
    ROTATION_LOCK("rotationLock"),
    CROP_BORDERS("cropBorders"),
    AUTO_SCROLL("autoScroll"),
    SCREENSHOT("screenshot"),
}

object ReaderBarButtons {

    /** What a reader who never chose gets, as on iOS; Rotation and Crop borders are opt-in. */
    val STANDARD: List<ReaderBarButton> = listOf(
        ReaderBarButton.READING_MODE,
        ReaderBarButton.TRANSLATE,
        ReaderBarButton.AUTO_SCROLL,
        ReaderBarButton.SCREENSHOT,
    )

    /** [STANDARD] plus Rotation and Crop borders for a reader who had switched those toggles on. */
    fun initial(rotationLock: Boolean, cropBorders: Boolean): List<ReaderBarButton> = ReaderBarButton.entries.filter {
        it in STANDARD ||
            (it == ReaderBarButton.ROTATION_LOCK && rotationLock) ||
            (it == ReaderBarButton.CROP_BORDERS && cropBorders)
    }

    /** The buttons in [stored]: unknown ids and repeats dropped. An empty list is a choice (only Settings shows). */
    fun parse(stored: String): List<ReaderBarButton> = stored.split(',')
        .mapNotNull { id -> ReaderBarButton.entries.firstOrNull { it.id == id.trim() } }
        .distinct()

    fun serialize(buttons: List<ReaderBarButton>): String = buttons.distinct().joinToString(",") { it.id }
}
