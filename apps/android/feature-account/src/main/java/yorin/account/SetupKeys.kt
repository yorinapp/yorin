package yorin.account

/** One setup item as the contract names it (contracts/fixtures/sync/README.md, Setup › Keys). */
sealed interface SetupItem {
    val kind: String

    data class Repo(val format: String, val url: String) : SetupItem {
        override val kind get() = "repo"
    }

    data class Ext(val format: String, val pkg: String) : SetupItem {
        override val kind get() = "ext"
    }

    data class Media(val repoUrl: String, val id: String) : SetupItem {
        override val kind get() = "media"
    }

    data class Plugin(val format: String, val id: String) : SetupItem {
        override val kind get() = "plugin"
    }

    data class Nuvio(val repoUrl: String, val id: String) : SetupItem {
        override val kind get() = "nuvio"
    }

    data class Addon(val format: String, val url: String) : SetupItem {
        override val kind get() = "addon"
    }

    data class Server(val server: String, val url: String, val user: String) : SetupItem {
        override val kind get() = "server"
    }

    data class Source(val sourceId: String) : SetupItem {
        override val kind get() = "source"
    }

    data object Langs : SetupItem {
        override val kind get() = "langs"
    }

    /** A kind this build doesn't know: kept, never applied. */
    data class Unknown(override val kind: String) : SetupItem
}

/** Setup keys and URL normalisation, the same as `setup-keys.json` on every platform. */
object SetupKeys {
    private val FORMAT = Regex("[a-z0-9-]+")
    private val SCHEME = Regex("[A-Za-z][A-Za-z0-9+.-]*")
    private val SOURCE_ID = Regex("-?[0-9]+")

    /** The normalised URL, or null when [input] is not `<scheme>://<authority>…`. */
    fun normalize(input: String): String? {
        val text = input.trim()
        val split = text.indexOf("://")
        if (split <= 0) return null
        val scheme = text.substring(0, split)
        if (!SCHEME.matches(scheme)) return null
        val rest = text.substring(split + 3)
        val end = rest.indexOfFirst { it == '/' || it == '?' || it == '#' }.let { if (it < 0) rest.length else it }
        var authority = rest.substring(0, end)
        var tail = rest.substring(end)
        authority = authority.substring(authority.lastIndexOf('@') + 1)
        if (authority.isEmpty()) return null
        val lower = scheme.lowercase()
        val host: String
        var port: String
        if (authority.startsWith("[")) {
            val close = authority.indexOf(']')
            if (close < 0) return null
            host = authority.substring(0, close + 1)
            port = authority.substring(close + 1).removePrefix(":")
        } else {
            val colon = authority.lastIndexOf(':')
            host = if (colon < 0) authority else authority.substring(0, colon)
            port = if (colon < 0) "" else authority.substring(colon + 1)
        }
        if (host.isEmpty() || host == "[]") return null
        if ((lower == "http" && port == "80") || (lower == "https" && port == "443")) port = ""
        tail = tail.substringBefore('#')
        val path = tail.substringBefore('?').trimEnd('/')
        val query = if ('?' in tail) tail.substringAfter('?') else ""
        return buildString {
            append(lower).append("://").append(host.lowercase())
            if (port.isNotEmpty()) append(':').append(port)
            append(path)
            if (query.isNotEmpty()) append('?').append(query)
        }
    }

    /** `%`, `:` and `|` as `%25`, `%3A`, `%7C`. */
    fun escape(value: String): String =
        value.replace("%", "%25").replace(":", "%3A").replace("|", "%7C")

    fun unescape(value: String): String =
        value.replace("%3A", ":").replace("%7C", "|").replace("%25", "%")

    /** The key of [item]; URLs are normalised. Null when a URL in the item isn't one. */
    fun key(item: SetupItem): String? = when (item) {
        is SetupItem.Repo -> normalize(item.url)?.let { "repo:${item.format}:$it" }
        is SetupItem.Ext -> "ext:${item.format}:${item.pkg}"
        is SetupItem.Media -> normalize(item.repoUrl)?.let { "media:$it:${escape(item.id)}" }
        is SetupItem.Plugin -> "plugin:${item.format}:${item.id}"
        is SetupItem.Nuvio -> normalize(item.repoUrl)?.let { "nuvio:$it:${escape(item.id)}" }
        is SetupItem.Addon -> normalize(item.url)?.let { "addon:${item.format}:$it" }
        is SetupItem.Server -> normalize(item.url)?.let { "server:${item.server}:$it|${escape(item.user)}" }
        is SetupItem.Source -> "source:${item.sourceId}"
        SetupItem.Langs -> "langs"
        is SetupItem.Unknown -> item.kind
    }

    /** The item [key] names, [SetupItem.Unknown] for an unknown kind, null when the key is invalid. */
    fun parse(key: String): SetupItem? {
        if (key.isEmpty()) return null
        val kind = key.substringBefore(':')
        if (kind.isEmpty()) return null
        val rest = if (':' in key) key.substringAfter(':') else null
        return when (kind) {
            "repo" -> formatAndRest(rest)?.let { (format, url) ->
                normalize(url)?.let { SetupItem.Repo(format, it) }
            }
            "ext" -> formatAndRest(rest)?.let { (format, pkg) -> SetupItem.Ext(format, pkg) }
            "plugin" -> formatAndRest(rest)?.let { (format, id) -> SetupItem.Plugin(format, id) }
            "addon" -> formatAndRest(rest)?.let { (format, url) ->
                normalize(url)?.let { SetupItem.Addon(format, it) }
            }
            "media" -> urlAndId(rest)?.let { (url, id) -> SetupItem.Media(url, id) }
            "nuvio" -> urlAndId(rest)?.let { (url, id) -> SetupItem.Nuvio(url, id) }
            "server" -> server(rest)
            "source" -> rest?.takeIf { SOURCE_ID.matches(it) }?.let { SetupItem.Source(it) }
            "langs" -> if (rest == null) SetupItem.Langs else null
            else -> SetupItem.Unknown(kind)
        }
    }

    private fun formatAndRest(rest: String?): Pair<String, String>? {
        if (rest == null || ':' !in rest) return null
        val format = rest.substringBefore(':')
        val tail = rest.substringAfter(':')
        return if (FORMAT.matches(format) && tail.isNotEmpty()) format to tail else null
    }

    private fun urlAndId(rest: String?): Pair<String, String>? {
        if (rest == null) return null
        val cut = rest.lastIndexOf(':')
        if (cut < 0) return null
        val url = normalize(rest.substring(0, cut)) ?: return null
        val id = unescape(rest.substring(cut + 1))
        return if (id.isEmpty()) null else url to id
    }

    private fun server(rest: String?): SetupItem? {
        val (server, tail) = formatAndRest(rest) ?: return null
        val bar = tail.lastIndexOf('|')
        if (bar < 0) return null
        val url = normalize(tail.substring(0, bar)) ?: return null
        return SetupItem.Server(server, url, unescape(tail.substring(bar + 1)))
    }
}
