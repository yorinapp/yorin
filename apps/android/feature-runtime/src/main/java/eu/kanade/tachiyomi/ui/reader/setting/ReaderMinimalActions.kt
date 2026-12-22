package eu.kanade.tachiyomi.ui.reader.setting

/** Where the Minimal style's page slider sits. [key] is what the preference stores (shared with iOS). */
enum class MinimalSliderSide(val key: String) {
    LEFT("left"),
    RIGHT("right"),
    BOTTOM("bottom"),
    ;

    companion object {
        fun fromKey(key: String?): MinimalSliderSide = entries.firstOrNull { it.key == key } ?: LEFT
    }
}

/** How high the side columns sit. [key] is what the preference stores (shared with iOS). */
enum class MinimalSliderPlacement(val key: String) {
    LOW("low"),
    LOWER_MIDDLE("lowerMiddle"),
    MIDDLE("middle"),
    HIGH("high"),
    ;

    companion object {
        fun fromKey(key: String?): MinimalSliderPlacement = entries.firstOrNull { it.key == key } ?: LOW
    }

    /** The share of the free height the column is lifted by, measured up from the bottom. */
    val fraction: Float
        get() = when (this) {
            LOW -> 0f
            LOWER_MIDDLE -> 0.25f
            MIDDLE -> 0.5f
            HIGH -> 1f
        }

    /** The same spot as a Compose vertical bias: top offset = max(free - column, 0) * (1 - fraction). */
    val bias: Float
        get() = 1f - 2f * fraction
}

/** Which edge the Settings column and its buttons sit on. [key] is what the preference stores (shared with iOS). */
enum class MinimalButtonsSide(val key: String) {
    LEFT("left"),
    RIGHT("right"),
    ;

    companion object {
        /** The stored side, or, until the user picks one, the one opposite the slider (right unless it is on the right). */
        fun resolve(stored: String?, sliderSide: MinimalSliderSide): MinimalButtonsSide =
            entries.firstOrNull { it.key == stored } ?: defaultFor(sliderSide)

        fun defaultFor(sliderSide: MinimalSliderSide): MinimalButtonsSide =
            if (sliderSide == MinimalSliderSide.RIGHT) LEFT else RIGHT
    }
}

/** The buttons the Minimal style can show under Settings. [id] is what the preference stores (shared with iOS). */
enum class MinimalAction(val id: String) {
    ROTATION_LOCK("rotationLock"),
    CROP_BORDERS("cropBorders"),
    BOOKMARK_CHAPTER("bookmarkChapter"),
    BOOKMARK_PAGE("bookmarkPage"),
    READING_MODE("readingMode"),
    CHAPTERS("chapters"),
    SLEEP_TIMER("sleepTimer"),
    AUTO_SCROLL("autoScroll"),
    SHARE_PAGE("sharePage"),
    SAVE_PAGE("savePage"),
    STYLED_SCREENSHOT("stylisedScreenshot"),
    LONG_SCREENSHOT("longScreenshot"),
    ;

    fun available(supportsOrientationLock: Boolean, supportsTouchGestures: Boolean): Boolean = when (this) {
        ROTATION_LOCK -> supportsOrientationLock
        STYLED_SCREENSHOT, LONG_SCREENSHOT -> supportsTouchGestures
        else -> true
    }
}

/** The ordered list of [MinimalAction]s kept as comma separated ids. */
object MinimalActions {

    const val MAX = 3

    /** The buttons the old visibility toggles showed, so nobody's reader changes. */
    fun migrate(rotationLock: Boolean, cropBorders: Boolean): List<MinimalAction> = listOfNotNull(
        MinimalAction.ROTATION_LOCK.takeIf { rotationLock },
        MinimalAction.CROP_BORDERS.takeIf { cropBorders },
    )

    /** The buttons in [stored]: unknown ids and repeats dropped, at most [MAX]. */
    fun parse(
        stored: String,
        supportsOrientationLock: Boolean = true,
        supportsTouchGestures: Boolean = true,
    ): List<MinimalAction> = stored.split(',')
        .mapNotNull { id -> MinimalAction.entries.firstOrNull { it.id == id.trim() } }
        .filter { it.available(supportsOrientationLock, supportsTouchGestures) }
        .distinct()
        .take(MAX)

    fun serialize(buttons: List<MinimalAction>): String = buttons.distinct().take(MAX).joinToString(",") { it.id }
}
