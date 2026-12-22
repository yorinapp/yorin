package mihon.feature.media.cloudstream

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull

/** Which add-on version Yorin needs: the decisions behind the mandatory CloudStream add-on update. */
object CloudStreamRequirement {

    /** The add-on's `addon.versionCode` in the release manifest; null when absent or malformed. */
    fun parseManifest(body: String): Long? = try {
        val addon = Json.parseToJsonElement(body).jsonObject["addon"] as? JsonObject
        addon?.get("versionCode")?.jsonPrimitive?.let { it.longOrNull ?: it.contentOrNull?.toLongOrNull() }
            ?.takeIf { it > 0 }
    } catch (_: Exception) {
        null
    }

    /**
     * Whether an install run counts as done. A first install is done once the add-on is there; an update (the
     * add-on was already installed) only when the installer finished or the installed code now meets the requirement,
     * so a failed mandatory update still shows as failed while the old add-on remains.
     */
    fun installSucceeded(
        wasInstalled: Boolean,
        installedNow: Boolean,
        finishedInstalled: Boolean,
        versionCode: Long?,
        requiredVersionCode: Long,
    ): Boolean = if (wasInstalled) {
        finishedInstalled || (installedNow && !updateRequired(versionCode, requiredVersionCode))
    } else {
        finishedInstalled || installedNow
    }

    /** The version code the installed add-on must reach. Nightly's add-on has no remote field. */
    fun required(nightly: Boolean, remote: Long?): Long {
        val minimum = CloudStreamContract.MIN_ADDON_VERSION_CODE
        return if (nightly || remote == null) minimum else maxOf(minimum, remote)
    }

    /** The add-on is installed but older than [required]. */
    fun updateRequired(installedVersionCode: Long?, required: Long): Boolean =
        installedVersionCode != null && installedVersionCode < required

    /** The cached manifest is old enough to fetch again (or was never fetched, or the clock went back). */
    fun shouldFetch(now: Long, fetchedAt: Long, fetchedThisRun: Boolean): Boolean =
        !fetchedThisRun || fetchedAt <= 0 || now < fetchedAt || now - fetchedAt >= REFETCH_AFTER_MS

    const val REFETCH_AFTER_MS = 6 * 60 * 60 * 1000L
}
