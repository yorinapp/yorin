package mihon.feature.media.switcher

/** What kind of source a "Watching from" choice is, shown as a small badge and a fallback icon beside its name. */
enum class WatchSourceKind {
    /** An Aniyomi extension. */
    ANIYOMI,

    /** A CloudStream extension (a managed add-on of a Yorin Server). */
    CLOUDSTREAM,

    /** The Stremio add-ons. */
    STREMIO,

    /** Another media source extension installed in Yorin. */
    EXTENSION,
    ;

    companion object {
        /**
         * The kind of a choice by its key (`addons`, `addon:<row key>`, `source:<id>`); [isAniyomi] says whether a
         * `source:` choice is an Aniyomi extension.
         */
        fun forChoiceKey(key: String, isAniyomi: Boolean = false): WatchSourceKind? = when {
            key == WatchChoice.ADDONS -> STREMIO
            key.startsWith("addon:") -> CLOUDSTREAM
            key.startsWith("source:") -> if (isAniyomi) ANIYOMI else EXTENSION
            else -> null
        }

        /** The spoken form: "AnimeUnity, CloudStream". */
        fun spoken(name: String, kindLabel: String?): String = if (kindLabel == null) name else "$name, $kindLabel"

        /** "AnimeUnity · CloudStream". */
        fun line(name: String, kindLabel: String?): String = if (kindLabel == null) name else "$name · $kindLabel"

        /** The image to load for a choice: its real icon, or null for the generic kind icon. */
        fun iconModel(icon: String?): String? = icon?.trim()?.takeIf { it.isNotEmpty() }
    }
}
