package yorin.account

import kotlinx.serialization.json.JsonObject

/** A setup row as the plan looks at it. */
data class PlanRow(val key: String, val kind: String, val data: JsonObject, val deleted: Boolean = false)

data class PlanLocal(val installed: Set<String>, val sources: Set<String>)

/** [installer] is `private`, `shizuku`, `packageinstaller` or `legacy`; null counts as the system installer. */
data class PlanPlatform(val os: String, val installer: String? = null)

data class PlanReason(val key: String, val reason: String)

data class SetupPlan(
    val install: List<String> = emptyList(),
    val update: List<String> = emptyList(),
    val remove: List<String> = emptyList(),
    val needsUser: List<PlanReason> = emptyList(),
    val unavailable: List<PlanReason> = emptyList(),
    val failed: List<PlanReason> = emptyList(),
    val later: List<String> = emptyList(),
)

/** `plan(rows, local, platform)` of the contract (Setup › Apply plan). */
object SetupPlanner {
    private val MANGA_FORMATS = setOf("mihon-apk", "aniyomi-apk", "yorin-js", "aidoku")
    private val REPO_FORMATS = MANGA_FORMATS + setOf("shiori", "zangetsu", "lnreader", "nuvio")
    private val SERVERS = setOf("opds", "jellyfin", "suwayomi")

    private fun runs(format: String, os: String) = when (format) {
        "mihon-apk", "aniyomi-apk" -> os == "android"
        "aidoku" -> os != "android"
        else -> true
    }

    fun plan(rows: List<PlanRow>, local: PlanLocal, platform: PlanPlatform): SetupPlan {
        val install = mutableListOf<String>()
        val update = mutableListOf<String>()
        val remove = mutableListOf<String>()
        val needsUser = mutableListOf<PlanReason>()
        val unavailable = mutableListOf<PlanReason>()
        val failed = mutableListOf<PlanReason>()
        val later = mutableListOf<String>()
        val silentMihon = platform.installer == "private" || platform.installer == "shizuku"
        val silentAniyomi = platform.installer == "shizuku"

        for (row in rows) {
            val key = row.key
            if (row.deleted) {
                if (key in local.installed) remove += key
                continue
            }
            val item = SetupKeys.parse(key)
            if (item == null || item.kind != row.kind) {
                failed += PlanReason(key, "invalid")
                continue
            }
            val format = when (item) {
                is SetupItem.Repo -> item.format
                is SetupItem.Ext -> item.format
                else -> null
            }
            val known = when (item) {
                is SetupItem.Repo -> item.format in REPO_FORMATS
                is SetupItem.Ext -> item.format in MANGA_FORMATS
                is SetupItem.Plugin -> item.format == "lnreader"
                is SetupItem.Addon -> item.format == "stremio"
                is SetupItem.Server -> item.server in SERVERS
                is SetupItem.Unknown -> false
                else -> true
            }
            if (!known) {
                unavailable += PlanReason(key, "unknown")
                continue
            }
            if (format != null && !runs(format, platform.os)) {
                unavailable += PlanReason(key, "platform")
                continue
            }
            if (key in local.installed) {
                update += key
                continue
            }
            val d = row.data
            val missing = when (item) {
                is SetupItem.Ext, is SetupItem.Media, is SetupItem.Plugin, is SetupItem.Nuvio ->
                    d.string("repo_url").isNullOrEmpty()
                is SetupItem.Addon -> d.string("transport_url").isNullOrEmpty()
                is SetupItem.Server -> d.string("url").isNullOrEmpty()
                else -> false
            }
            if (missing) {
                failed += PlanReason(key, "invalid")
                continue
            }
            when {
                item is SetupItem.Addon && d.bool("needs_secret") == true ->
                    needsUser += PlanReason(key, "secret")
                item is SetupItem.Server -> when {
                    item.server == "jellyfin" || item.user.isNotEmpty() -> needsUser += PlanReason(key, "sign_in")
                    else -> install += key
                }
                item is SetupItem.Ext && item.format == "mihon-apk" ->
                    if (silentMihon) install += key else needsUser += PlanReason(key, "system_installer")
                item is SetupItem.Ext && item.format == "aniyomi-apk" ->
                    if (silentAniyomi) install += key else needsUser += PlanReason(key, "system_installer")
                item is SetupItem.Source ->
                    if (item.sourceId in local.sources) install += key else later += key
                else -> install += key
            }
        }
        return SetupPlan(
            install.sorted(),
            update.sorted(),
            remove.sorted(),
            needsUser.sortedBy { it.key },
            unavailable.sortedBy { it.key },
            failed.sortedBy { it.key },
            later.sorted(),
        )
    }
}

/** What a device does with an incoming setup row. */
data class SetupResolution(val takeIncoming: Boolean, val restamp: Boolean)

object SetupMerge {
    /**
     * The library rule, plus the first sign-in's: an incoming tombstone never removes a live local row, and when it
     * is as new as the row (or newer) the device re-stamps and pushes its row.
     */
    fun resolve(local: SyncRow?, incoming: SyncRow, firstSync: Boolean): SetupResolution {
        if (firstSync && incoming.deleted && local != null && !local.deleted) {
            return SetupResolution(takeIncoming = false, restamp = incoming.updatedAt >= local.updatedAt)
        }
        return SetupResolution(Merge.replaces(local, incoming), restamp = false)
    }
}
