package tachiyomi.data.manga

import kotlinx.serialization.json.JsonObject

internal object MangaMemoRefresh {
    /** The stored memo with the [reported] values on top; a listing's smaller memo doesn't drop what the details gave. */
    fun merge(stored: JsonObject, reported: JsonObject): JsonObject {
        return if (reported.isEmpty()) stored else JsonObject(stored + reported)
    }
}
