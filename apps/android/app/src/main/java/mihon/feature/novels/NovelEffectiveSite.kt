package mihon.feature.novels

import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.util.Locale

/**
 * The site a source is used at, one answer for everything that shows or uses it (Open in browser, the source's
 * subtitle, check windows, a download's Referer and cookie scope; docs/NOVELS_PLAN.md, "Browser mode"): the declared
 * `site` unless that is a placeholder (a plugin whose base URL is a setting declares e.g. `https://example.invalid`);
 * else the origin of the first real absolute address in [known] (the novel's, the candidate's, the file's, in that
 * order); else the first real host the plugin has requested; else the declared one.
 */
object NovelEffectiveSite {

    fun of(declared: String, known: List<String?> = emptyList(), usedHosts: Collection<String> = emptyList()): String {
        if (declared.toHttpUrlOrNull()?.let { isReal(it.host) } == true) return declared
        known.forEach { address ->
            val url = address?.toHttpUrlOrNull() ?: return@forEach
            if (isReal(url.host)) return "${url.scheme}://${url.host}${if (isDefaultPort(url)) "" else ":${url.port}"}"
        }
        return usedHosts.firstOrNull { isReal(it) }?.let { "https://$it" } ?: declared
    }

    /** A host that never resolves (`*.invalid`, `*.example`, `*.test`, `*.localhost`), as a plugin declares it. */
    fun isPlaceholder(host: String): Boolean {
        val h = host.trimEnd('.').lowercase(Locale.ROOT)
        return PLACEHOLDERS.any { h == it || h.endsWith(".$it") }
    }

    private fun isReal(host: String) = host.isNotBlank() && !isPlaceholder(host)

    private fun isDefaultPort(url: okhttp3.HttpUrl) = url.port == okhttp3.HttpUrl.defaultPort(url.scheme)

    private val PLACEHOLDERS = listOf("invalid", "example", "test", "localhost")
}
