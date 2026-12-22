package mihon.feature.novels.runtime

import kotlinx.serialization.Serializable
import shiori.domain.novel.model.NovelIds
import java.io.File
import java.security.MessageDigest

/** What `plugin.json` records about an installed plugin. */
@Serializable
data class InstalledNovelPlugin(
    val pluginId: String,
    val name: String,
    val site: String,
    val lang: String,
    val version: String,
    val repository: String,
    val iconUrl: String? = null,
    /** SHA-256 of `plugin.js` as installed; re-checked on every scan. */
    val sha256: String,
    val installedAt: Long,
) {
    val sourceId: Long get() = NovelIds.lnReaderSourceId(pluginId)
}

/**
 * The installed plugins: `<directory>/<sourceId>/{plugin.js,plugin.json}`. A scan re-hashes each `plugin.js` against
 * the hash recorded at install time; a plugin whose file changed is reported, not run.
 */
class NovelPluginStore(private val directory: File) {

    class Scan(
        /** Plugins whose file matches its recorded hash. */
        val valid: List<InstalledNovelPlugin>,
        /** Plugins whose `plugin.js` is missing or changed. */
        val corrupt: List<InstalledNovelPlugin>,
    )

    /** Writes the plugin and its record, replacing an older version. */
    fun install(
        entry: NovelRepoEntry,
        script: ByteArray,
        now: Long = System.currentTimeMillis(),
    ): InstalledNovelPlugin {
        val record = InstalledNovelPlugin(
            pluginId = entry.pluginId,
            name = entry.name,
            site = entry.site,
            lang = entry.lang,
            version = entry.version,
            repository = entry.repository,
            iconUrl = entry.iconUrl,
            sha256 = sha256(script),
            installedAt = now,
        )
        val folder = folder(record.sourceId).apply { mkdirs() }
        File(folder, "plugin.js").writeBytes(script)
        File(folder, "plugin.json").writeText(novelJson.encodeToString(InstalledNovelPlugin.serializer(), record))
        return record
    }

    fun scan(): Scan {
        val valid = ArrayList<InstalledNovelPlugin>()
        val corrupt = ArrayList<InstalledNovelPlugin>()
        directory.listFiles { file -> file.isDirectory }.orEmpty().sortedBy { it.name }.forEach { folder ->
            val record = runCatching {
                novelJson.decodeFromString(InstalledNovelPlugin.serializer(), File(folder, "plugin.json").readText())
            }.getOrNull() ?: return@forEach
            val script = File(folder, "plugin.js").takeIf { it.isFile }?.readBytes()
            if (script != null && sha256(script) == record.sha256) valid += record else corrupt += record
        }
        return Scan(valid, corrupt)
    }

    fun installed(): List<InstalledNovelPlugin> = scan().valid

    /** The plugin's script, checked against its recorded hash. */
    fun script(plugin: InstalledNovelPlugin): String {
        val bytes = File(folder(plugin.sourceId), "plugin.js").takeIf { it.isFile }?.readBytes()
        if (bytes == null || sha256(bytes) != plugin.sha256) throw NovelRuntimeException.Integrity(plugin.pluginId)
        return bytes.toString(Charsets.UTF_8)
    }

    fun remove(plugin: InstalledNovelPlugin) {
        folder(plugin.sourceId).deleteRecursively()
    }

    private fun folder(sourceId: Long) = File(directory, sourceId.toString())

    companion object {
        internal fun sha256(data: ByteArray): String =
            MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }

        /** The newest repository entry that is newer than each installed plugin of the same id. */
        fun updates(
            installed: List<InstalledNovelPlugin>,
            indexes: List<NovelRepoIndex>,
        ): List<Pair<InstalledNovelPlugin, NovelRepoEntry>> = installed.mapNotNull { plugin ->
            val newest = indexes.flatMap { it.entries }
                .filter { it.pluginId == plugin.pluginId && it.isNewerThan(plugin.version) }
                .maxWithOrNull { a, b -> NovelVersion.compare(a.version, b.version) }
            newest?.let { plugin to it }
        }
    }
}
