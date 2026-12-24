package yorin.account

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

/**
 * The library row's `pinned_at` and the media category row's `section` (`contracts/fixtures/library/README.md`,
 * "Sync"; cases `syncPinnedAt`, `syncSection`, `rowFields`). Same rules as iOS `CloudLibraryFields` and desktop
 * `library_fields`.
 */
object LibraryFields {
    const val PINNED_AT = "pinned_at"
    const val SECTION = "section"

    private val SECTIONS = setOf("anime", "movies")

    /** What a library row says about the pin: [pinnedAt] for a favorite, else 0. Always written. */
    fun pinnedAtValue(pinnedAt: Long, favorite: Boolean): JsonPrimitive =
        JsonPrimitive(if (favorite) pinnedAt.coerceAtLeast(0) else 0L)

    /** What a media category row says about its library: `anime`, `movies` or `""` (shared). */
    fun sectionValue(section: String?): JsonPrimitive = JsonPrimitive(section(section).orEmpty())

    /** `anime` or `movies`; anything else is shared (null). */
    fun section(raw: String?): String? = raw?.takeIf { it in SECTIONS }

    /**
     * The pin a winning library row sets: its value when it has the field (a JSON number; anything else or a
     * negative is 0), null (keep the local pin) when it doesn't; 0 when the row is out of the library.
     */
    fun pinnedAt(data: JsonObject, favorite: Boolean): Long? {
        if (!favorite) return 0
        if (!data.containsKey(PINNED_AT)) return null
        val p = data[PINNED_AT].primitiveOrNull()?.takeIf { !it.isString } ?: return 0
        val n = p.longOrNull ?: p.doubleOrNull?.takeIf { it.isFinite() && it < 9.2e18 }?.toLong() ?: return 0
        return n.coerceAtLeast(0)
    }

    /** [pinnedAt] with the local pin filled in, as the device ends up. */
    fun pinnedAt(data: JsonObject, local: Long?, favorite: Boolean): Long =
        pinnedAt(data, favorite) ?: (local ?: 0).coerceAtLeast(0)

    /**
     * The section a winning media category row sets: `anime`, `movies` or `""` (shared) when it has the field, null
     * (keep the local one) when it doesn't.
     */
    fun sectionChange(data: JsonObject): String? {
        if (!data.containsKey(SECTION)) return null
        return section(data[SECTION].primitiveOrNull()?.takeIf { it.isString }?.content).orEmpty()
    }
}
