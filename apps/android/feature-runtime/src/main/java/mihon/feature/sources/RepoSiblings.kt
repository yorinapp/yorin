package mihon.feature.sources

import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/**
 * The other index files a repository may serve next to the one that was pasted (`index.json` for JS manga sources,
 * `index.pb` and `index.min.json` for Mihon/Aniyomi apps, the protobuf one first as Mihon prefers it, `media.json`, `plugins.json`), as addresses to probe. Pure: no network.
 */
object RepoSiblings {

    /** The index file names a repository can serve, in the order they are tried. */
    val files = listOf("index.json", "index.pb", "index.min.json", "media.json", "plugins.json", "plugins.min.json")

    private val rawHost = "raw.githubusercontent.com"
    private val reservedOwners = setOf(
        "orgs", "settings", "marketplace", "topics", "sponsors", "features", "about", "login", "pricing", "search",
        "explore", "notifications", "pulls", "issues", "apps",
    )
    private val githubHosts = setOf("github.com", "www.github.com")

    /** Branches probed for a github.com repository page, after its default branch (`HEAD`). */
    private val githubBranches = listOf("HEAD", "repo")

    /**
     * The index addresses to probe for [link], without [link] itself. Empty when [link] isn't an index file, a raw
     * GitHub folder or a github.com repository page.
     */
    fun candidates(pasted: String): List<String> {
        val link = rawUrl(pasted) ?: pasted
        val url = link.trim().toHttpUrlOrNull() ?: return emptyList()
        val parts = url.pathSegments.filter { it.isNotEmpty() }
        val host = url.host.lowercase()
        val bases = when {
            parts.lastOrNull()?.lowercase() in files -> listOf(base(url.scheme, url.host, url.port, parts.dropLast(1)))
            host in githubHosts -> githubBases(parts)
            host == rawHost && parts.size >= 3 -> listOf(base(url.scheme, url.host, url.port, parts))
            else -> emptyList()
        }
        val self = normalize(link)
        return bases.flatMap { base -> files.map { base + it } }.filter { normalize(it) != self }.distinct()
    }

    /** The raw file behind a `github.com/<owner>/<repo>/(blob|raw)/<branch>/<path>` link, or null for another link. */
    fun rawUrl(link: String): String? {
        val url = link.trim().toHttpUrlOrNull() ?: return null
        if (url.host.lowercase() !in githubHosts) return null
        val parts = url.pathSegments.filter { it.isNotEmpty() }
        val fileKind = parts.getOrNull(2)
        if (parts.size < 5 || (fileKind != "blob" && fileKind != "raw") || parts[0].lowercase() in reservedOwners) {
            return null
        }
        return "https://$rawHost/${parts[0]}/${parts[1]}/${parts[3]}/" + parts.drop(4).joinToString("/")
    }

    /** True for a github.com page of a repository (`/owner/repo`, optionally `/tree/<branch>/<folder>`). */
    fun isGithubRepoPage(link: String): Boolean {
        val url = link.trim().toHttpUrlOrNull() ?: return false
        return url.host.lowercase() in githubHosts && url.pathSegments.count { it.isNotEmpty() } >= 2
    }

    private fun githubBases(parts: List<String>): List<String> {
        if (parts.size < 2) return emptyList()
        val (owner, repo) = parts
        val tree = parts.getOrNull(2) == "tree" && parts.size >= 4
        if (tree) {
            val folder = parts.drop(4)
            return listOf(rawBase(owner, repo, parts[3], folder))
        }
        return githubBranches.map { rawBase(owner, repo, it, emptyList()) }
    }

    private fun rawBase(owner: String, repo: String, branch: String, folder: List<String>) =
        base("https", rawHost, 443, listOf(owner, repo.removeSuffix(".git"), branch) + folder)

    private fun base(scheme: String, host: String, port: Int, folder: List<String>): String {
        val default = if (scheme == "https") 443 else 80
        val authority = if (port == default) host else "$host:$port"
        return "$scheme://$authority/" + folder.joinToString("") { "$it/" }
    }

    private fun normalize(link: String) = link.trim().substringBefore('?').trimEnd('/').lowercase()
}
