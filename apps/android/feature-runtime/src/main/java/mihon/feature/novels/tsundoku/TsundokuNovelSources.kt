package mihon.feature.novels.tsundoku

import eu.kanade.tachiyomi.extension.model.Extension
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import mihon.feature.novels.runtime.InstalledNovelPlugin

/**
 * The novel sources of the loaded Mihon extensions (Tsundoku): [ExtensionLoader][eu.kanade.tachiyomi.extension.util.ExtensionLoader]
 * routes every `isNovelSource` source here instead of to the manga source manager. Novels mode lists them next to the
 * LNReader plugins and reads them through [TsundokuNovelPlugin].
 */
class TsundokuNovelSources {

    class Entry(val extension: Extension.Loaded, val plugin: TsundokuNovelPlugin)

    private val entries = MutableStateFlow<Map<Long, Entry>>(emptyMap())
    val all: StateFlow<Map<Long, Entry>> = entries.asStateFlow()

    /** Replaces the list with the novel sources of [extensions]. */
    fun update(extensions: Collection<Extension.Loaded>) {
        entries.value = buildMap {
            extensions.forEach { extension ->
                extension.novelSources.forEach { source ->
                    val reader = (TsundokuRouting.route(source) as? TsundokuRoute.Novels)?.reader ?: return@forEach
                    put(source.id, Entry(extension, TsundokuNovelPlugin(source, reader, baseUrl(source))))
                }
            }
        }
    }

    fun plugin(sourceId: Long): TsundokuNovelPlugin? = entries.value[sourceId]?.plugin

    /** What Novels mode shows for each, as an installed plugin record. */
    fun records(): List<InstalledNovelPlugin> = entries.value.values.map { entry ->
        InstalledNovelPlugin(
            pluginId = "tsundoku.${entry.plugin.sourceId}",
            name = entry.plugin.description.name,
            site = entry.plugin.description.site,
            lang = entry.extension.lang,
            version = entry.extension.versionName,
            repository = entry.extension.pkgName,
            sha256 = "",
            installedAt = 0,
            ownSourceId = entry.plugin.sourceId,
        )
    }

    private fun baseUrl(source: Any): String = try {
        source.javaClass.methods.firstOrNull { it.name == "getBaseUrl" && it.parameterCount == 0 }
            ?.invoke(source) as? String
    } catch (_: Exception) {
        null
    }.orEmpty()
}
