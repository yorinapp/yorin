package mihon.feature.novels.runtime

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import shiori.domain.novel.model.NovelIds

/** One plugin a repository offers: an entry of LNReader's `plugins.json` (`{id, name, site, lang, version, url, iconUrl}`). */
data class NovelRepoEntry(
    val repository: String,
    val pluginId: String,
    val name: String,
    val site: String,
    val lang: String,
    val version: String,
    val scriptUrl: String,
    val iconUrl: String?,
) {
    /** `md5("lnreader|" + pluginId)`: library entries are keyed by this, whichever repository the plugin came from. */
    val sourceId: Long get() = NovelIds.lnReaderSourceId(pluginId)

    /** The language as a code (`en`, `pt`), which is what Browse's language filter and grouping compare. */
    val languageCode: String get() = NovelLanguages.code(lang)

    fun isNewerThan(installedVersion: String): Boolean = NovelVersion.compare(version, installedVersion) > 0
}

data class NovelRepoIndex(val url: String, val name: String, val entries: List<NovelRepoEntry>)

/**
 * LNReader's `plugins.json` names languages in words ("English", "Português", "中文"), not codes. A name becomes the
 * ISO code of the language it names; a code stays one, and anything unknown stays as it was.
 */
object NovelLanguages {

    private val CODE = Regex("^[a-z]{2,3}(-[A-Za-z]{2,4})?$")
    private val EXTRA = mapOf(
        "multi" to "all",
        "bahasa indonesia" to "id",
        "bahasa melayu" to "ms",
        "chinese" to "zh",
        "中文" to "zh",
        "简体中文" to "zh",
        "繁體中文" to "zh",
        "português (brasil)" to "pt",
        "brazilian portuguese" to "pt",
        "filipino" to "fil",
        "tagalog" to "fil",
    )
    private val BY_NAME: Map<String, String> by lazy {
        val map = HashMap<String, String>()
        java.util.Locale.getISOLanguages().forEach { code ->
            val locale = java.util.Locale.forLanguageTag(code)
            map.putIfAbsent(locale.getDisplayLanguage(java.util.Locale.ENGLISH).lowercase(), code)
            map.putIfAbsent(locale.getDisplayLanguage(locale).lowercase(), code)
        }
        map + EXTRA
    }

    fun code(name: String): String {
        val trimmed = name.trim()
        if (CODE.matches(trimmed)) return trimmed
        return BY_NAME[trimmed.lowercase()] ?: trimmed
    }
}

/** Reads an LNReader `plugins.json` (a JSON array). */
object NovelRepoParser {

    fun parse(repositoryUrl: String, json: String): NovelRepoIndex {
        val base = repositoryUrl.toHttpUrlOrNull() ?: throw NovelRuntimeException.Repository("Invalid repository URL")
        val array = try {
            novelJson.parseToJsonElement(json) as? JsonArray
        } catch (_: Exception) {
            null
        } ?: throw NovelRuntimeException.Repository("The repository index is not a plugins.json array.")
        val seen = HashSet<String>()
        val entries = array.mapNotNull { element ->
            val item = element as? JsonObject ?: return@mapNotNull null
            val id = item.string("id") ?: return@mapNotNull null
            val file = item.string("url") ?: return@mapNotNull null
            val script = base.resolve(file)?.toString() ?: return@mapNotNull null
            if (!seen.add(id)) return@mapNotNull null
            NovelRepoEntry(
                repository = repositoryUrl,
                pluginId = id,
                name = item.string("name") ?: id,
                site = item.string("site").orEmpty(),
                lang = item.string("lang").orEmpty(),
                version = item.string("version").orEmpty(),
                scriptUrl = script,
                iconUrl = item.string("iconUrl")?.let { base.resolve(it)?.toString() },
            )
        }
        if (array.isNotEmpty() && entries.isEmpty()) {
            throw NovelRuntimeException.Repository("This is not a plugin repository: no entry has an id and a url.")
        }
        return NovelRepoIndex(repositoryUrl, displayName(repositoryUrl), entries)
    }

    private fun JsonObject.string(key: String): String? =
        (this[key] as? JsonPrimitive)?.contentOrNull?.trim()?.takeIf { it.isNotEmpty() }

    /** `owner/repo` for GitHub raw URLs, else the host. */
    internal fun displayName(url: String): String {
        val parsed = url.toHttpUrlOrNull() ?: return url
        val segments = parsed.pathSegments.filter(String::isNotEmpty)
        return if (parsed.host == "raw.githubusercontent.com" && segments.size >= 2) {
            "${segments[0]}/${segments[1]}"
        } else {
            parsed.host
        }
    }
}

/**
 * A lenient semantic version: dot-separated numbers (missing ones are 0), then an optional pre-release, which sorts
 * before the release. A leading `v` is ignored.
 */
object NovelVersion {
    fun compare(a: String, b: String): Int {
        val (coreA, preA) = split(a)
        val (coreB, preB) = split(b)
        for (i in 0 until maxOf(coreA.size, coreB.size)) {
            val diff = coreA.getOrElse(i) { 0 }.compareTo(coreB.getOrElse(i) { 0 })
            if (diff != 0) return diff
        }
        return when {
            preA == null && preB == null -> 0
            preA == null -> 1
            preB == null -> -1
            else -> comparePre(preA, preB)
        }
    }

    private fun split(version: String): Pair<List<Long>, String?> {
        val clean = version.trim().removePrefix("v").removePrefix("V").substringBefore('+')
        val pre = clean.substringAfter('-', "").ifEmpty { null }
        val core = clean.substringBefore('-').split('.').map { part ->
            part.takeWhile(Char::isDigit).toLongOrNull() ?: 0
        }
        return core to pre
    }

    private fun comparePre(a: String, b: String): Int {
        val partsA = a.split('.')
        val partsB = b.split('.')
        for (i in 0 until maxOf(partsA.size, partsB.size)) {
            val x = partsA.getOrNull(i) ?: return -1
            val y = partsB.getOrNull(i) ?: return 1
            val nx = x.toLongOrNull()
            val ny = y.toLongOrNull()
            val diff = when {
                nx != null && ny != null -> nx.compareTo(ny)
                nx != null -> -1
                ny != null -> 1
                else -> x.compareTo(y)
            }
            if (diff != 0) return diff
        }
        return 0
    }
}
