package mihon.feature.sources

import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.longOrNull
import java.math.BigInteger
import java.net.URLEncoder
import java.util.concurrent.atomic.AtomicInteger

/** What a pasted page leads to: the index file inside it, or a message (`contracts/fixtures/sources/format-links.json`, `pages`). */
sealed interface PageHit {
    data class Index(val format: String, val url: String, val body: String) : PageHit
    data class Notice(val message: String) : PageHit
}

/** The words shown for what is no source repository (the same on every platform, in the shared fixture). */
object SourceNotices {
    const val NO_INDEX = "That page isn't a source repository: Yorin found no index on it. " +
        "Paste the repository's index link (the .json file) instead."
    const val KOTATSU_SITES = "That is a list of Kotatsu sites, not a parsers file. " +
        "Paste a Kotatsu parsers link: the .jar file, or the GitHub page of the parsers."
    const val KOTATSU_CATALOG = "That is a catalog of Kotatsu parser repositories, not one repository. " +
        "Open one of them and paste its link."
    const val KOTATSU_NO_FILE = "That repository publishes no parsers file Yorin can install. " +
        "Paste a link to a Kotatsu parsers .jar file instead."
    const val KOTATSU_TSUKI = "That repository's parsers are built for Usagi (Tsuki), which Yorin can't run. " +
        "Paste a link to a Kotatsu parsers .jar file instead."
    const val ADDON_LIST = "That page lists several add-ons, not one. " +
        "Open the add-on you want and paste its manifest link."

    private val json = Json { isLenient = true }

    /** A JSON body that is a Kotatsu list of sites or a catalog of parser repositories. */
    fun forBody(body: String?): String? {
        val o = body?.let { runCatching { json.parseToJsonElement(it.trim()) }.getOrNull() } as? JsonObject
            ?: return null
        return when {
            o["repos"] is JsonArray && "generatedAt" in o -> KOTATSU_CATALOG
            o["sites"] is JsonArray && "sources" !in o -> KOTATSU_SITES
            else -> null
        }
    }
}

/**
 * Finds the index behind a pasted page. A Pages-site folder is asked for its index files; a GitHub, GitLab or Codeberg
 * repository page asks its raw files, Pages site, the forge API's project site, the README and the latest release (a
 * `.jar` asset is a Kotatsu parsers file); before the release, a GitHub repository that gave nothing is looked up in its
 * `gh-pages` and `plugins/v…` branches. At most [MAX_REQUESTS] addresses, in parallel; an answer of 403 or 429 only
 * leaves less to go on. Same rules as `resolveLink` on desktop and `RepoPageResolver` on iOS.
 */
object RepoPageResolver {
    const val MAX_REQUESTS = 32

    private val folderFiles = listOf(
        "versioning.json", "sources.json", "runners.json", "index.json", "index.min.json", "manifest.json",
        "marketplace.json", "Marketplace/Main.json", "marketplace/main.json", "repo.json", "plugins.min.json",
    )
    private val json = Json { isLenient = true }

    internal class Forge(
        val owner: String,
        val repo: String,
        val head: String,
        val raw: (String) -> String,
        val pages: String,
        val api: String,
        val release: String,
        val siteKey: String,
    )

    private val forgePattern = Regex(
        """^https?://(?:www\.)?(github\.com|gitlab\.com|codeberg\.org|codefloe\.com)/([^/?#]+)/([^/?#]+?)(?:\.git)?/?(?:[?#].*)?$""",
        RegexOption.IGNORE_CASE,
    )

    internal fun forge(link: String): Forge? {
        val m = forgePattern.find(link.trim()) ?: return null
        val (host, owner, repo) = m.destructured
        val lower = owner.lowercase()
        return when (host.lowercase()) {
            "github.com" -> Forge(
                owner,
                repo,
                "HEAD",
                { "https://raw.githubusercontent.com/$owner/$repo/$it/" },
                "https://$lower.github.io/$repo",
                "https://api.github.com/repos/$owner/$repo",
                "https://api.github.com/repos/$owner/$repo/releases/latest",
                "homepage",
            )
            "gitlab.com" -> Forge(
                owner,
                repo,
                "HEAD",
                { "https://gitlab.com/$owner/$repo/-/raw/$it/" },
                "https://$lower.gitlab.io/$repo",
                "https://gitlab.com/api/v4/projects/$owner%2F$repo",
                "https://gitlab.com/api/v4/projects/$owner%2F$repo/releases/permalink/latest",
                "",
            )
            // Codeberg and other Forgejo or Gitea hosts share their addresses; only Codeberg has a Pages domain.
            else -> host.lowercase().let { h ->
                Forge(
                    owner,
                    repo,
                    "main",
                    { "https://$h/$owner/$repo/raw/branch/$it/" },
                    if (h == "codeberg.org") "https://$lower.codeberg.page/$repo" else "",
                    "https://$h/api/v1/repos/$owner/$repo",
                    "https://$h/api/v1/repos/$owner/$repo/releases/latest",
                    "website",
                )
            }
        }
    }

    /** A file's body: a format hit (never Mihon or Aniyomi, whose index files are read elsewhere), a notice, or nothing. */
    internal fun judge(url: String, body: String?): PageHit? {
        // A template still naming `<your-username>` is not a repository; the built index is elsewhere.
        if (body == null || body.contains("https://<your", ignoreCase = true)) return null
        val found = SourceLinks.detectFormat("https://probe.invalid/index", body)
        val format = found.format
        // A Paperback repository's source metadata (`websiteBaseURL`) reads like an Aidoku list.
        val metadata = format == "aidoku" && "\"websiteBaseURL\"" in body
        if (format != null && !metadata && format !in setOf("mihon", "aniyomi", "server")) {
            return PageHit.Index(format, url, body)
        }
        return SourceNotices.forBody(body)?.let { PageHit.Notice(it) }
    }

    internal class Derived {
        /** Index files to ask. */
        var files = mutableListOf<String>()

        /** Pages sites a text links to. */
        val folders = mutableListOf<String>()

        /** The folders a format deep link names, ahead of the others. */
        val deep = mutableListOf<String>()

        /** Mihon's protobuf indexes (`index.pb`), which are not text: taken as they are. */
        val stores = mutableListOf<String>()
        val jars = mutableListOf<String>()

        /** Other repositories of the same owner whose releases page is linked (`owner/repo`). */
        val releases = mutableListOf<String>()
    }

    private fun ci(pattern: String) = Regex(pattern, RegexOption.IGNORE_CASE)

    private val linkPattern = ci("""https?(?:://|%3A%2F%2F)[^\s"'<>)\]\\`]+""")
    private val deepLink =
        ci(
            """(?:paperback|mana|mihon|tachiyomi|aniyomi|aidoku|cloudstreamrepo)://[^\s"'<>)\]\\`]*?[?&](?:amp;)?(?:url|repo)=(https?[^\s"'<>)\]\\`&]+)""",
        )
    private val nested = ci("""=(?=https?(?::|%3A))""")
    private val skipPattern = ci("""shields\.io|badge|\.(svg|png|jpe?g|gif|webp|md|js|ts|css)$""")
    private val pagesHost = ci("""\.github\.io$|\.gitlab\.io$|\.codeberg\.page$""")
    private val hostPattern = ci(
        """raw\.githubusercontent\.com|\.github\.io|\.gitlab\.io|\.codeberg\.page|gitlab\.com|codeberg\.org|githubusercontent""",
    )
    private val hint = ci("index|plugins|manifest|sources|versioning|repo|marketplace|runners")
    private val forgeOwner =
        ci("""^https?://(?:raw\.githubusercontent\.com|github\.com|gitlab\.com|codeberg\.org)/([^/]+)/""")
    private val pagesOwner = ci("""^https?://([^./]+)\.(?:github|gitlab)\.io/""")
    private val releasesPage = ci("""^https?://github\.com/([^/]+/[^/]+)/releases/?$""")
    private val rawFile = ci("""^https?://github\.com/[^/]+/[^/]+/raw/""")
    private val jarPath = ci("""/(releases/download|raw)/""")
    private val manifestFile = ci("""(package|tsconfig|composer|lock)\.json$""")

    /** A Mihon or Aniyomi extension's own `.jar`: never a parsers file. */
    private val appJar = ci("""(^|/)(tachiyomi|aniyomi)-[^/]*\.jar$""")
    private val bundle = ci("""^(parsers|sources)[-_].*\.zip$""")
    private val kotatsuRepo = ci("""(kotatsu|kototoro)[-_ ]?(multi[-_ ])?parsers|manga parsers library""")
    private val tsukiRepo = ci("""\btsuki\b|\busagi app\b|\bfor usagi\b""")

    private fun tidy(raw: String): String? {
        var url = raw.trimEnd('.', ',', ';', ':', '*')
        if (url.contains("%2F", ignoreCase = true)) {
            url = runCatching { java.net.URLDecoder.decode(url.replace("+", "%2B"), "UTF-8") }.getOrNull()
                ?.substringBefore('&') ?: return null
        }
        return url.substringBefore('?').substringBefore('#')
    }

    private fun owner(url: String): String? =
        (forgeOwner.find(url) ?: pagesOwner.find(url))?.groupValues?.get(1)?.lowercase()

    /**
     * Links in a README, a homepage or a page that point at an index file or a Pages site. An APK index is only followed
     * to the page's own [owner] (a fork's README often still links the project it came from).
     */
    internal fun derivedLinks(text: String?, skip: List<String> = emptyList(), owner: String? = null): Derived {
        val links = Derived()
        if (text == null) return links
        val named = deepLink.findAll(text).mapNotNull { tidy(it.groupValues[1])?.trimEnd('/') }.toSet()
        val seen = skip.toMutableSet()
        // A link inside another link's parameter (`…?r=aniyomi://add-repo?url=https://…`) is a link of its own.
        for (m in linkPattern.findAll(nested.replace(text, "= "))) {
            val url = tidy(m.value) ?: continue
            if (!seen.add(url) || skipPattern.containsMatchIn(url)) continue
            val host = url.substringAfter("://").substringBefore('/').lowercase()
            val lower = url.lowercase()
            val their = owner(url)
            val own = owner == null || their == null || their == owner.lowercase()
            val releases = releasesPage.find(url)?.groupValues?.get(1)
            when {
                releases != null -> if (own) links.releases += releases
                lower.endsWith(".jar") && jarPath.containsMatchIn(url) ->
                    if (!appJar.containsMatchIn(url)) links.jars += url
                lower.endsWith("/index.pb") -> if (own) links.stores += url
                lower.endsWith(".json") -> {
                    if (manifestFile.containsMatchIn(url) || (lower.endsWith("/index.min.json") && !own)) continue
                    if (rawFile.containsMatchIn(url) || url in named || hostPattern.containsMatchIn(host)) {
                        links.files += url
                    }
                }
                url.trimEnd('/') in named -> links.deep += url.trimEnd('/')
                pagesHost.containsMatchIn(host) -> links.folders += url.trimEnd('/')
            }
        }
        links.files = links.files.sortedBy { if (hint.containsMatchIn(it)) 0 else 1 }.toMutableList()
        return links
    }

    private class Asset(val name: String, val size: Long, val url: String)

    private fun jsonObject(body: String?): JsonObject? =
        body?.let { runCatching { json.parseToJsonElement(it) }.getOrNull() } as? JsonObject

    private fun JsonObject.text(key: String) = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content

    private fun assets(body: String?): List<Asset> =
        (jsonObject(body)?.get("assets") as? JsonArray).orEmpty().mapNotNull { item ->
            val o = item as? JsonObject ?: return@mapNotNull null
            val url = o.text("browser_download_url") ?: return@mapNotNull null
            Asset(o.text("name") ?: url.substringAfterLast('/'), (o["size"] as? JsonPrimitive)?.longOrNull ?: 0, url)
        }

    /** The `.jar` asset a forge's latest-release answer lists: the largest when it has several. */
    internal fun releaseJar(body: String?): String? =
        assets(body).filter { it.name.endsWith(".jar", ignoreCase = true) && !appJar.containsMatchIn(it.name) }
            .maxByOrNull { it.size }?.url
            ?: ci("""https?:[^"'\s]+?\.jar""").findAll(body.orEmpty()).map { it.value.replace("\\/", "/") }
                .firstOrNull { !appJar.containsMatchIn(it) }

    /**
     * A parsers library published as a zip of `classes.dex` (`parsers-*.zip`, `sources-*.zip`): the newest, by the
     * numbers in its name. The host loads it like a `.jar`.
     */
    internal fun releaseBundle(body: String?): String? {
        val number = Regex("""\d+""")
        return assets(body).filter { bundle.containsMatchIn(it.name) }
            .maxByOrNull { a -> number.replace(a.name.lowercase()) { it.value.padStart(20, '0') } }?.url
    }

    internal fun folderOf(link: String): String {
        var folder = link.trim().substringBefore('?').substringBefore('#')
        val indexNames = listOf(
            "versioning", "sources", "runners", "index", "index.min", "manifest", "marketplace", "repo", "plugins.min",
        )
        for (name in indexNames) {
            if (folder.lowercase().endsWith("/$name.json")) folder = folder.dropLast(name.length + 6)
        }
        return folder.trimEnd('/')
    }

    /** The pages of a documentation site that hold its "add the repository" links. */
    private val docPages = listOf(
        "add-repo",
        "add-anime-repo",
        "add-manga-repo",
        "docs/guides/getting-started",
        "installation",
    )

    /** Folders Paperback builds publish their `versioning.json` in. */
    private val buildFolders = listOf("0.9/stable", "0.8/stable")

    private val branchIndexFiles = listOf(
        "index.min.json",
        "index.json",
        "sources.json",
        "versioning.json",
        "plugins.min.json",
        "main.json",
        "marketplace.json",
    )

    /** `gh-pages` folders that hold assets, never an index. */
    private val assetFolder = ci("""^(\.|icons?$|assets?$|images?$|sources$|static$|_)""")

    private val treeEntry = Regex(""""name":"([^"]+)","path":"[^"]*","contentType":"(file|directory)"""")

    private class Entry(val name: String, val isDirectory: Boolean)

    private fun jsonArray(body: String?): List<JsonObject> =
        (body?.let { runCatching { json.parseToJsonElement(it) }.getOrNull() } as? JsonArray)
            .orEmpty()
            .filterIsInstance<JsonObject>()

    private fun compareVersions(a: String, b: String): Int {
        val x = a.split('.').map { it.toBigInteger() }
        val y = b.split('.').map { it.toBigInteger() }
        for (i in 0 until maxOf(x.size, y.size)) {
            val d = (x.getOrNull(i) ?: BigInteger.ZERO).compareTo(y.getOrNull(i) ?: BigInteger.ZERO)
            if (d != 0) return d
        }
        return 0
    }

    /**
     * A GitHub repository whose index sits where no fixed guess looks: in the `gh-pages` branch's root or one folder
     * down (`generic/sources.json`, `0.8/versioning.json`), or in the newest `plugins/v…` branch
     * (`.dist/plugins.min.json`, LNReader). Asks the GitHub API for the listings: at most four folders.
     */
    private suspend fun publishedBranch(
        forge: Forge,
        get: suspend (String) -> String?,
        first: suspend (List<suspend () -> PageHit?>) -> PageHit?,
    ): PageHit? {
        if ("github.com" !in forge.api) return null

        // The API, else GitHub's own tree page (the API allows 60 requests an hour without a sign-in).
        suspend fun entriesAt(path: String): List<Entry> {
            val q = if (path.isEmpty()) {
                ""
            } else {
                "/" + path.split('/').joinToString("/") { URLEncoder.encode(it, "UTF-8").replace("+", "%20") }
            }
            val viaApi = jsonArray(get("${forge.api}/contents$q?ref=gh-pages")).mapNotNull { e ->
                val name = e.text("name") ?: return@mapNotNull null
                val type = e.text("type") ?: return@mapNotNull null
                Entry(name, type == "dir")
            }
            if (viaApi.isNotEmpty()) return viaApi
            val page = get("https://github.com/${forge.owner}/${forge.repo}/tree/gh-pages$q").orEmpty()
            return treeEntry.findAll(page)
                .associate { it.groupValues[1] to (it.groupValues[2] == "directory") }
                .map { (name, isDirectory) -> Entry(name, isDirectory) }
        }
        fun indexIn(entries: List<Entry>) =
            branchIndexFiles.firstOrNull { file -> entries.any { !it.isDirectory && it.name == file } }
        suspend fun probe(branch: String, path: String): PageHit? {
            val url = forge.raw(branch) + path
            return judge(url, get(url))
        }

        val root = entriesAt("")
        indexIn(root)?.let { probe("gh-pages", it) }?.let { return it }
        val folders = root.filter { it.isDirectory && !assetFolder.containsMatchIn(it.name) }.take(4)
        val inFolder = first(
            folders.map { folder ->
                suspend { indexIn(entriesAt(folder.name))?.let { probe("gh-pages", "${folder.name}/$it") } }
            },
        )
        if (inFolder != null) return inFolder

        var names = jsonArray(get("${forge.api}/branches?per_page=100")).mapNotNull { it.text("name") }
        if (names.isEmpty()) {
            val page = get("https://github.com/${forge.owner}/${forge.repo}/branches/all?query=plugins%2Fv")
            names = Regex("""plugins/v\d+(?:\.\d+)*""").findAll(page.orEmpty()).map { it.value }.distinct().toList()
        }
        val versioned = Regex("""^plugins/v(\d+(?:\.\d+)*)$""")
        val newest = names.mapNotNull { versioned.find(it) }
            .maxWithOrNull { a, b -> compareVersions(a.groupValues[1], b.groupValues[1]) }
            ?: return null
        return probe(newest.value, ".dist/plugins.min.json")
    }

    /** The `index_v2` address of a Mihon `repo.json`. */
    private fun storeOf(body: String?): String? =
        jsonObject(body)?.text("index_v2")?.takeIf { it.startsWith("http", ignoreCase = true) }

    /** A Mihon or Aniyomi APK list: the store it names (`repo.json`'s `index_v2`), else the list itself. */
    private suspend fun apkIndex(url: String, body: String?, get: suspend (String) -> String?): PageHit? {
        if (body == null || !ci(""""apk"\s*:""").containsMatchIn(body)) return null
        val family = SourceLinks.detectFormat(url, body).format
        if (family != "mihon" && family != "aniyomi") return null
        if (family == "mihon" && url.endsWith("/index.min.json", ignoreCase = true)) {
            val store = storeOf(get(url.dropLast("index.min.json".length) + "repo.json"))
            store?.let { return PageHit.Index(family, it, "") }
        }
        return PageHit.Index(family, url, body)
    }

    /** [pageBody] is what the link itself already answered; without it a non-forge page is asked. */
    suspend fun resolve(link: String, pageBody: String? = null, fetch: suspend (String) -> String?): PageHit? {
        val used = AtomicInteger()
        val get: suspend (String) -> String? = { url ->
            if (used.incrementAndGet() > MAX_REQUESTS) null else runCatching { fetch(url) }.getOrNull()
        }

        suspend fun first(jobs: List<suspend () -> PageHit?>): PageHit? = coroutineScope {
            val hits = jobs.map { job -> async { job() } }.awaitAll().filterNotNull()
            hits.firstOrNull { it is PageHit.Index } ?: hits.firstOrNull()
        }
        fun probe(url: String): suspend () -> PageHit? = { judge(url, get(url)) }
        fun probes(folder: String, files: List<String>) = files.map { probe("$folder/$it") }

        suspend fun derived(links: Derived, home: List<String>, extra: List<String>): PageHit? {
            links.jars.firstOrNull()?.let { return PageHit.Index("kotatsu", it, "") }
            val quick = listOf("versioning.json", "index.min.json")
            val deep = listOf("versioning.json", "sources.json", "index.min.json")
            val jobs = links.deep.take(2).flatMap { probes(it, deep) } +
                home.flatMap { probes(it, quick) } +
                links.files.take(3).map { url ->
                    suspend {
                        val body = get(url)
                        judge(url, body) ?: apkIndex(url, body, get)
                    }
                } +
                (extra.filter { it !in home } + links.folders.take(2)).flatMap { probes(it, quick) }
            val hit = if (jobs.isEmpty()) null else first(jobs.take(8))
            return hit ?: links.stores.firstOrNull()?.let { PageHit.Index("mihon", it, "") }
        }

        val forge = forge(link)
        if (forge == null) {
            val folder = folderOf(link)
            first(probes(folder, folderFiles))?.let { return it }
            val address = link.trim()
            val host = address.substringAfter("://").substringBefore('/').substringBefore('?').lowercase()
            val path = address.substringAfter("://").substringBefore('?').substringBefore('#').substringAfter('/', "")
            val isPages = pagesHost.containsMatchIn(host)
            val owner = if (isPages) host.substringBefore('.') else null
            val page = pageBody ?: get(address)
            derived(derivedLinks(page, listOf(folder), owner), listOf(folder), emptyList())?.let { return it }
            if (isPages && path.isEmpty()) {
                val pages = coroutineScope { docPages.map { async { get("$folder/$it").orEmpty() } }.awaitAll() }
                derived(derivedLinks(pages.joinToString("\n"), listOf(folder), owner), emptyList(), emptyList())
                    ?.let { return it }
            }
            val manifests = ci("""(https|stremio)://[^\s"'<>]+/manifest\.json""")
                .findAll(page.orEmpty()).map { it.value }.toSet()
            return if (manifests.size >= 3) PageHit.Notice(SourceNotices.ADDON_LIST) else null
        }

        val guesses = listOf(
            "index.min.json",
            "index.json",
            "manifest.json",
            "marketplace.json",
            "Marketplace/Main.json",
            "marketplace/main.json",
        ).map { forge.raw(forge.head) + it } +
            buildFolders.map { forge.raw(forge.head) + "$it/versioning.json" } +
            (forge.raw("gh-pages") + "0.9/stable/versioning.json")
        val sites = if (forge.pages.isEmpty()) {
            emptyList()
        } else {
            listOf(
                "index.min.json",
                "sources.json",
                "versioning.json",
                "main/sources.json",
                "0.9/stable/versioning.json",
            )
                .map { "${forge.pages}/$it" }
        }
        // A source-code repository (`…-source`, `fonte-…`) publishes its index in a sibling's `repo` branch.
        val sibling = forge.repo.replace(ci("-source$"), "").replace(ci("^fonte-"), "")
        // The repository's own published branch: a Mihon or Aniyomi list with no `index.pb` beside it is only there.
        val publishedList = forge.raw("repo") + "index.min.json"
        return coroutineScope {
            val publishedAnswer = async { get(publishedList) }
            val jobs = guesses.map { probe(it) }.toMutableList()
            jobs += suspend { judge(publishedList, publishedAnswer.await()) }
            jobs += sites.map { probe(it) }
            // A published branch with `index.json` and `index.pb` but no `index.min.json`: its `repo.json` names the
            // store.
            jobs += suspend {
                storeOf(get(forge.raw("repo") + "repo.json"))?.let { PageHit.Index("mihon", it, "") }
            }
            if (sibling != forge.repo && "github.com" in forge.api) {
                val published = "https://raw.githubusercontent.com/${forge.owner}/$sibling/repo"
                jobs += suspend {
                    storeOf(get("$published/repo.json"))?.let { PageHit.Index("mihon", it, "") }
                }
            }
            val apiAnswer = async { get(forge.api) }
            val readmeAnswer = async { get(forge.raw(forge.head) + "README.md") }
            first(jobs)?.let { return@coroutineScope it }
            apkIndex(publishedList, publishedAnswer.await(), get)?.let { return@coroutineScope it }
            val api = jsonObject(apiAnswer.await())
            val readme = readmeAnswer.await().orEmpty()
            val site = api?.takeIf { forge.siteKey.isNotEmpty() }?.text(forge.siteKey)
                ?.takeIf { it.startsWith("http", ignoreCase = true) }?.trimEnd('/')
            // The project's own site: its links lead to an index too.
            val homeBody = site?.let { get(it) }.orEmpty()
            val links = derivedLinks("$readme\n$homeBody", guesses + publishedList + forge.pages, forge.owner)
            val words = "${forge.repo}\n${api?.text("description").orEmpty()}\n$readme"
            val kotatsu = kotatsuRepo.containsMatchIn(words)
            // Usagi's Tsuki parsers have another API: a file that can't load is never offered.
            val tsuki = tsukiRepo.containsMatchIn(words)
            fun parsers(url: String): PageHit =
                if (tsuki) PageHit.Notice(SourceNotices.KOTATSU_TSUKI) else PageHit.Index("kotatsu", url, "")
            val home = listOfNotNull(site)
            derived(links, home, home)?.let { found ->
                val kotatsu = found is PageHit.Index && found.format == "kotatsu"
                return@coroutineScope if (kotatsu) parsers((found as PageHit.Index).url) else found
            }
            publishedBranch(forge, get, ::first)?.let { return@coroutineScope it }
            // A source-code repository of Kotatsu parsers ships its parsers as a release asset.
            val release = get(forge.release)
            (releaseJar(release) ?: if (kotatsu) releaseBundle(release) else null)
                ?.let { return@coroutineScope parsers(it) }
            // Or its README points at the releases of the owner's build repository.
            val other = links.releases.firstOrNull { !it.equals("${forge.owner}/${forge.repo}", ignoreCase = true) }
            if (other != null && (kotatsu || tsuki)) {
                releaseJar(get("https://api.github.com/repos/$other/releases/latest"))
                    ?.let { return@coroutineScope parsers(it) }
            }
            when {
                tsuki && (kotatsu || other != null) -> PageHit.Notice(SourceNotices.KOTATSU_TSUKI)
                kotatsu -> PageHit.Notice(SourceNotices.KOTATSU_NO_FILE)
                else -> null
            }
        }
    }
}
