package eu.kanade.tachiyomi.data.backup.novels

import eu.kanade.tachiyomi.data.backup.models.BackupMediaSetting
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import mihon.feature.novels.NovelReaderSettings
import mihon.feature.novels.NovelSetting
import kotlin.math.abs

/**
 * The global reader settings as `novels.*` keys of the backup's settings (`ShioriExtras` field 5), with the names and
 * ranges of the shared reader (`docs/media-backup-format.md`). Older builds' `novels.justify` and `novels.margin` are
 * still written and read. A value out of range or unknown is skipped, so the setting keeps its value.
 */
object NovelSettingsBackup {
    const val PREFIX = "novels."
    const val PROFILES = "${PREFIX}profiles"

    fun toSettings(s: NovelReaderSettings, profiles: String? = null): List<BackupMediaSetting> = buildList {
        NovelReaderSettings.SETTINGS.forEach { setting ->
            val key = PREFIX + setting.key
            when (val json = s.toJson().getValue(setting.key)) {
                is JsonPrimitive -> when {
                    setting.default is Boolean -> add(BackupMediaSetting(key = key, bool = s.bool(setting.key)))
                    setting.default is String -> add(BackupMediaSetting(key = key, string = s.string(setting.key)))
                    (setting as? NovelSetting.Range)?.integral == true ->
                        add(BackupMediaSetting(key = key, sint64 = s.double(setting.key).toLong()))
                    else -> add(BackupMediaSetting(key = key, double = s.double(setting.key)))
                }
                else -> error("unexpected $json")
            }
        }
        add(BackupMediaSetting(key = "${PREFIX}justify", bool = s.string("align") == "justify"))
        val nearest = NovelReaderSettings.MARGINS.minBy { abs(it.value - s.double("marginH")) }.key
        add(BackupMediaSetting(key = "${PREFIX}margin", string = nearest))
        if (profiles != null) add(BackupMediaSetting(key = PROFILES, string = profiles))
    }

    /** [base] with the `novels.*` keys of [settings] applied, or null when there are none. */
    fun fromSettings(settings: List<BackupMediaSetting>, base: NovelReaderSettings): NovelReaderSettings? {
        val own = settings.filter { it.key.startsWith(PREFIX) && it.key != PROFILES }
        if (own.isEmpty()) return null
        val json = JsonObject(
            own.mapNotNull { setting ->
                val value: JsonElement = when {
                    setting.bool != null -> JsonPrimitive(setting.bool)
                    setting.sint64 != null -> JsonPrimitive(setting.sint64)
                    setting.double != null -> JsonPrimitive(setting.double)
                    setting.string != null -> JsonPrimitive(setting.string)
                    else -> return@mapNotNull null
                }
                setting.key.removePrefix(PREFIX) to value
            }.toMap(),
        )
        return base.apply(json)
    }

    /** The `novels.profiles` text of a backup, if it has one. */
    fun profilesFrom(settings: List<BackupMediaSetting>): String? = settings.firstOrNull { it.key == PROFILES }?.string
}
