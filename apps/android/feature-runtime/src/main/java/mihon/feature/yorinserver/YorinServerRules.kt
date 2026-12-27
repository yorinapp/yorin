package mihon.feature.yorinserver

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import java.util.Locale

/** The client side of Yorin Server, pure (`contracts/fixtures/yorin-server`, `docs/yorin-server.md`). */
object YorinServerRules {

    const val DEFAULT_PORT = 4610
    const val SUPPORTED_API_VERSION = 1
    const val DEFAULT_NAME = "Yorin Server"
    const val ADDON_KEY_SCHEME = "yorin-server://"

    const val MIHON = "mihon"
    const val SUWAYOMI = "suwayomi"
    const val CLOUDSTREAM = "cloudstream"

    /** Engines this client knows, in display order. */
    val ENGINES = listOf(MIHON, SUWAYOMI, CLOUDSTREAM)

    /** The engine whose request checks the token, first usable in this order. */
    private val PROBE_ORDER = listOf(CLOUDSTREAM, SUWAYOMI, MIHON)

    private val STATUSES = setOf("off", "downloading", "starting", "running", "failed")
    private val TOKEN = Regex("^[A-Za-z0-9_-]{43}$")
    private val HOST_NAME = Regex("^[a-z0-9.-]+$")
    private val IPV6 = Regex("^[0-9a-f:.]+$")
    private val PORT = Regex("^[0-9]{1,5}$")
    private val HTTP_LINK = Regex("^https?://\\S+$", RegexOption.IGNORE_CASE)
    private val json = Json

    enum class PairingError(val code: String) {
        EMPTY("empty"),
        NOT_SERVER_LINK("notServerLink"),
        MISSING_URL("missingUrl"),
        MISSING_TOKEN("missingToken"),
        BAD_TOKEN("badToken"),
        BAD_SCHEME("badScheme"),
        BAD_URL("badUrl"),
        BAD_PORT("badPort"),
    }

    private class PairingException(val error: PairingError) : Exception()

    sealed interface Pairing {
        /** [token] null: the access key is typed next. [remoteId]: the server's own id from a QR link. */
        data class Address(val baseUrl: String, val token: String?, val remoteId: String?) : Pairing {
            val serverId: Long get() = serverId(baseUrl)
        }

        data class Invalid(val error: PairingError) : Pairing
    }

    fun serverIdKey(baseUrl: String) = "yorin/$baseUrl"

    fun serverId(baseUrl: String): Long = md5Id(serverIdKey(baseUrl))

    /** The trimmed access key, or null when it isn't one. */
    fun token(input: String): String? = input.trim().takeIf { TOKEN.matches(it) }

    /** What the user scanned (`yorin://server?url=…&token=…&id=…`), pasted or typed. */
    fun parsePairing(input: String): Pairing = try {
        parse(input.trim())
    } catch (e: PairingException) {
        Pairing.Invalid(e.error)
    }

    private fun parse(raw: String): Pairing.Address {
        if (raw.isEmpty()) fail(PairingError.EMPTY)
        if (raw.lowercase(Locale.ROOT).startsWith("yorin://")) {
            val rest = raw.substring("yorin://".length).substringBefore('#')
            if (!rest.substringBefore('?').trimEnd('/').equals("server", ignoreCase = true)) {
                fail(PairingError.NOT_SERVER_LINK)
            }
            val params = queryParams(rest.substringAfter('?', ""))
            val url = params["url"]?.trim().orEmpty()
            if (url.isEmpty()) fail(PairingError.MISSING_URL)
            val (base, _) = address(url, allowPath = false)
            val token = params["token"]?.trim().orEmpty()
            if (token.isEmpty()) fail(PairingError.MISSING_TOKEN)
            if (!TOKEN.matches(token)) fail(PairingError.BAD_TOKEN)
            return Pairing.Address(base, token, params["id"]?.trim()?.ifEmpty { null })
        }
        val (base, segments) = address(raw, allowPath = true)
        val first = segments.firstOrNull()
        val token = when {
            first == null || first == "yorin.json" -> null
            TOKEN.matches(first) -> first
            else -> fail(PairingError.BAD_TOKEN)
        }
        return Pairing.Address(base, token, null)
    }

    private fun fail(error: PairingError): Nothing = throw PairingException(error)

    /** `scheme://host[:port]` and the path's non-empty segments. */
    private fun address(raw: String, allowPath: Boolean): Pair<String, List<String>> {
        var scheme: String? = null
        var rest = raw
        raw.indexOf("://").takeIf { it >= 0 }?.let {
            scheme = raw.substring(0, it).lowercase(Locale.ROOT)
            rest = raw.substring(it + 3)
            if (scheme != "http" && scheme != "https") fail(PairingError.BAD_SCHEME)
        }
        rest = rest.split('?', '#').first()
        val slash = rest.indexOf('/')
        val authority = (if (slash >= 0) rest.substring(0, slash) else rest).substringAfterLast('@')
        val path = if (slash >= 0) rest.substring(slash) else ""
        if (authority.isEmpty() || authority.any { it.isWhitespace() } || path.any { it.isWhitespace() }) {
            fail(PairingError.BAD_URL)
        }
        val host: String
        var port: String?
        if (authority.startsWith('[')) {
            val end = authority.indexOf(']')
            if (end < 0) fail(PairingError.BAD_URL)
            val literal = authority.substring(1, end).lowercase(Locale.ROOT)
            if (literal.isEmpty() || !IPV6.matches(literal) || ':' !in literal) fail(PairingError.BAD_URL)
            val after = authority.substring(end + 1)
            port = when {
                after.isEmpty() -> null
                after.startsWith(':') -> after.substring(1)
                else -> fail(PairingError.BAD_URL)
            }
            host = "[$literal]"
        } else if (authority.count { it == ':' } >= 2) {
            val literal = authority.lowercase(Locale.ROOT)
            if (!IPV6.matches(literal)) fail(PairingError.BAD_URL)
            port = null
            host = "[$literal]"
        } else {
            val name = authority.substringBefore(':').lowercase(Locale.ROOT)
            port = if (':' in authority) authority.substringAfter(':') else null
            if (name.isEmpty() || !HOST_NAME.matches(name) || name.startsWith('.') || name.startsWith('-')) {
                fail(PairingError.BAD_URL)
            }
            host = name
        }
        val portNumber = port?.let { p ->
            p.takeIf { PORT.matches(it) }?.toInt()?.takeIf { it in 1..65535 } ?: fail(PairingError.BAD_PORT)
        } ?: DEFAULT_PORT.takeIf { scheme == null }
        val base = "${scheme ?: "http"}://$host" + (portNumber?.let { ":$it" } ?: "")
        val segments = path.split('/').filter { it.isNotEmpty() }
        if (!allowPath && segments.isNotEmpty()) fail(PairingError.BAD_URL)
        return base to segments
    }

    /** Query parameters, percent-decoded (`+` stays `+`); the first of a repeated name wins. */
    private fun queryParams(query: String): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        query.split('&').filter { it.isNotEmpty() }.forEach { part ->
            out.putIfAbsent(percentDecode(part.substringBefore('=')), percentDecode(part.substringAfter('=', "")))
        }
        return out
    }

    private fun percentDecode(s: String): String {
        if ('%' !in s) return s
        val bytes = ByteArrayOutputStream()
        var i = 0
        while (i < s.length) {
            val c = s[i]
            val byte = if (c == '%' && i + 2 < s.length) s.substring(i + 1, i + 3).toIntOrNull(16) else null
            if (byte != null) {
                bytes.write(byte)
                i += 3
            } else {
                bytes.write(c.toString().toByteArray(Charsets.UTF_8))
                i++
            }
        }
        return bytes.toString(Charsets.UTF_8.name())
    }

    /** One engine of `yorin.json`, as the clients show it. */
    data class Engine(
        val id: String,
        val status: String,
        val extensions: Long?,
        val version: String?,
        val downloadBytes: Long?,
        val error: String?,
    ) {
        val usable: Boolean get() = status == "running"

        val label: String get() = if (id == CLOUDSTREAM) "CloudStream" else "Mihon"

        val messageKey: String
            get() = when {
                !usable -> "yorinServer.engine.$status"
                id == CLOUDSTREAM -> "yorinServer.engine.extensions"
                id == SUWAYOMI -> "yorinServer.engine.suwayomiVersion"
                else -> "yorinServer.engine.running"
            }
    }

    sealed interface ServerInfo {
        data object Invalid : ServerInfo

        data class Read(
            val remoteId: String?,
            val name: String,
            val version: String?,
            val apiVersion: Int,
            /** Empty when [needsUpdate]. */
            val engines: List<Engine>,
        ) : ServerInfo {
            val needsUpdate: Boolean get() = apiVersion > SUPPORTED_API_VERSION

            val engineLabels: List<String> get() = engines.map { it.label }.distinct()
        }
    }

    /** The body of `GET /yorin.json` answered with 200. */
    fun parseInfo(body: String): ServerInfo {
        val root = parseOrNull(body) as? JsonObject ?: return ServerInfo.Invalid
        val apiVersion = (root["apiVersion"] as? JsonPrimitive)?.takeUnless { it.isString }?.content?.toIntOrNull()
            ?.takeIf { it >= 1 } ?: return ServerInfo.Invalid
        val remoteId = root.string("serverId")?.trim()?.ifEmpty { null }
        val name = root.string("name")?.trim()?.ifEmpty { null } ?: DEFAULT_NAME
        val version = root.string("version")
        if (apiVersion > SUPPORTED_API_VERSION) return ServerInfo.Read(remoteId, name, version, apiVersion, emptyList())
        val byId = LinkedHashMap<String, Engine>()
        (root["engines"] as? JsonArray)?.forEach { element ->
            val e = element as? JsonObject ?: return@forEach
            val id = e.string("id")?.takeIf { it in ENGINES && it !in byId } ?: return@forEach
            byId[id] = Engine(
                id = id,
                status = e.string("status")?.takeIf { it in STATUSES } ?: "unknown",
                extensions = if (id == CLOUDSTREAM) e.count("extensions") else null,
                version = if (id == SUWAYOMI) e.string("version") else null,
                downloadBytes = if (id == SUWAYOMI) e.count("downloadBytes") else null,
                error = e.string("error"),
            )
        }
        return ServerInfo.Read(remoteId, name, version, apiVersion, ENGINES.mapNotNull { byId[it] })
    }

    private fun JsonObject.string(key: String): String? =
        (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content

    private fun JsonObject.count(key: String): Long? =
        (this[key] as? JsonPrimitive)?.takeUnless { it.isString }?.content?.toLongOrNull()?.takeIf { it >= 0 }

    /** The URLs and ids of a server at [baseUrl] reached with [token]. */
    class Urls(baseUrl: String, private val token: String) {
        val baseUrl: String = baseUrl.trimEnd('/')
        val serverId: Long = serverId(this.baseUrl)
        private val tokenBase = "${this.baseUrl}/$token"

        val info: String get() = "$baseUrl/yorin.json"
        val bridgeStatus: String get() = "$tokenBase/status"
        val bridgeRepos: String get() = "$tokenBase/repos"
        val bridgeAddons: String get() = "$tokenBase/addons"
        val suwayomiBase: String get() = "$tokenBase/suwayomi"
        val suwayomiGraphql: String get() = "$suwayomiBase/api/graphql"
        val mihonCall: String get() = "$tokenBase/mihon/call"

        fun bridge(path: String) = "$tokenBase/$path"

        /** The Suwayomi record's url: no access key in it. */
        val suwayomiRecordUrl: String get() = "${this.baseUrl}/suwayomi"

        /** The Suwayomi record's server id, from the token-free base so a token reset keeps its source ids. */
        val suwayomiServerIdKey: String get() = "suwayomi/$baseUrl/suwayomi/"
        val suwayomiServerId: Long get() = md5Id(suwayomiServerIdKey)

        fun manifestUrl(internalName: String) = "$tokenBase/x/${pathSegment(internalName)}/manifest.json"

        fun addonKey(internalName: String) = addonKey(serverId, internalName)
    }

    fun addonKey(serverId: Long, internalName: String) = "$ADDON_KEY_SCHEME$serverId/$internalName"

    private fun pathSegment(s: String): String = buildString {
        s.toByteArray(Charsets.UTF_8).forEach { b ->
            val c = (b.toInt() and 0xff).toChar()
            if ((c.code < 128 && c.isLetterOrDigit()) || c in "-._~") {
                append(c)
            } else {
                append("%%%02X".format(b.toInt() and 0xff))
            }
        }
    }

    enum class State(val code: String) {
        CONNECTED("connected"),
        UNREACHABLE("unreachable"),
        NOT_YORIN_SERVER("notYorinServer"),
        UPDATE_YORIN("updateYorin"),
        DIFFERENT_SERVER("differentServer"),
        NEEDS_TOKEN("needsToken"),
        WRONG_TOKEN("wrongToken"),
        ENGINE_OFF("engineOff"),
        STARTING("starting"),
        SERVER_ERROR("serverError"),
        ;

        val messageKey: String get() = "yorinServer.state.$code"

        /** The server's sources and add-ons stay and show as Paused. */
        val paused: Boolean get() = this != CONNECTED
    }

    /** An HTTP answer, or null [status] when none came (refused, timeout, no route). */
    data class Answer(val status: Int?, val body: String = "")

    /** The engine whose request checks the token, or null when none is usable. */
    fun probeEngine(info: ServerInfo.Read): String? {
        val usable = info.engines.filter { it.usable }.map { it.id }
        return PROBE_ORDER.firstOrNull { it in usable }
    }

    /** The engines usable once connected. */
    fun readyEngines(info: ServerInfo.Read): List<String> = info.engines.filter { it.usable }.map { it.id }

    /**
     * Where the check of `GET /yorin.json` ([info]) and, when one was sent, the token probe ([probe]) ends.
     * [savedRemoteId] is the server's id from pairing or the last check.
     */
    fun state(savedRemoteId: String?, hasToken: Boolean, info: Answer, probe: Answer?): State {
        if (info.status == null) return State.UNREACHABLE
        if (info.status != 200) return State.NOT_YORIN_SERVER
        val read = parseInfo(info.body) as? ServerInfo.Read ?: return State.NOT_YORIN_SERVER
        if (read.needsUpdate) return State.UPDATE_YORIN
        if (savedRemoteId != null && read.remoteId != null && savedRemoteId != read.remoteId) {
            return State.DIFFERENT_SERVER
        }
        if (!hasToken) return State.NEEDS_TOKEN
        if (probeEngine(read) == null) {
            return if (read.engines.any { it.status == "downloading" || it.status == "starting" }) {
                State.STARTING
            } else {
                State.ENGINE_OFF
            }
        }
        val status = probe?.status ?: return State.UNREACHABLE
        return when (status) {
            in 200..299 -> State.CONNECTED
            404 -> State.WRONG_TOKEN
            503 -> State.ENGINE_OFF
            else -> State.SERVER_ERROR
        }
    }

    enum class RepoKind(val code: String) {
        MIHON("mihon"),
        CLOUDSTREAM("cloudstream"),
        NEEDS_BODY("needsBody"),
        NEEDS_PLUGIN_LIST("needsPluginList"),
        NONE("none"),
    }

    data class RepoLink(val kind: RepoKind, val repoUrl: String?)

    /** What a pasted link is for the server, from its text alone. */
    fun classifyLink(link: String): RepoLink {
        val raw = link.trim()
        val lower = raw.lowercase(Locale.ROOT)
        if (lower.startsWith("cloudstreamrepo://")) {
            val rest = raw.substring("cloudstreamrepo://".length)
            val lowerRest = rest.lowercase(Locale.ROOT)
            val url = if (lowerRest.startsWith("http://") || lowerRest.startsWith("https://")) rest else "https://$rest"
            return RepoLink(RepoKind.CLOUDSTREAM, url)
        }
        for (prefix in MIHON_LINKS) {
            if (lower.startsWith(prefix) && (lower.length == prefix.length || lower[prefix.length] in "/?")) {
                val url = queryParams(raw.substringAfter('?', ""))["url"]?.trim().orEmpty()
                return if (url.isEmpty()) RepoLink(RepoKind.NONE, null) else RepoLink(RepoKind.MIHON, url)
            }
        }
        if (HTTP_LINK.matches(raw)) return RepoLink(RepoKind.NEEDS_BODY, raw)
        return RepoLink(RepoKind.NONE, null)
    }

    private val MIHON_LINKS = listOf("tachiyomi://add-repo", "mihon://extension-store")

    /**
     * What [url] answered ([body]); for a `repo.json` with plugin lists, [pluginList] is its first list once read.
     * [RepoKind.NEEDS_PLUGIN_LIST] comes with the list's URL.
     */
    fun classifyBody(url: String, body: String, pluginList: String?): Pair<RepoKind, String?> {
        val root = parseOrNull(body) ?: return RepoKind.NONE to null
        when (root) {
            is JsonArray -> {
                val objects = root.filterIsInstance<JsonObject>()
                return when {
                    objects.any { "pkg" in it && "apk" in it } -> RepoKind.MIHON to null
                    objects.any(::isCloudStreamEntry) -> RepoKind.CLOUDSTREAM to null
                    else -> RepoKind.NONE to null
                }
            }
            is JsonObject -> {
                val legacyRepo = (root["meta"] as? JsonObject)?.string("signingKeyFingerprint") != null
                val store = root.string("signingKey") != null && ("extensionList" in root || "extensionListUrl" in root)
                if (legacyRepo || store) return RepoKind.MIHON to null
                val lists = root["pluginLists"] as? JsonArray ?: return RepoKind.NONE to null
                val first = lists.firstNotNullOfOrNull { e ->
                    (e as? JsonPrimitive)?.takeIf { it.isString }?.content?.trim()?.ifEmpty { null }
                } ?: return RepoKind.NONE to null
                if (pluginList == null) {
                    val resolved = url.toHttpUrlOrNull()?.resolve(first)?.toString() ?: first
                    return RepoKind.NEEDS_PLUGIN_LIST to resolved
                }
                val list = parseOrNull(pluginList) as? JsonArray ?: return RepoKind.NONE to null
                return (if (list.any(::isCloudStreamEntry)) RepoKind.CLOUDSTREAM else RepoKind.NONE) to null
            }
            else -> return RepoKind.NONE to null
        }
    }

    private fun parseOrNull(text: String): JsonElement? = try {
        json.parseToJsonElement(text)
    } catch (_: Exception) {
        null
    }

    private fun isCloudStreamEntry(e: JsonElement): Boolean {
        val o = e as? JsonObject ?: return false
        if ("internalName" in o) return true
        val url = o.string("url") ?: return false
        return url.substringBefore('?').substringBefore('#').lowercase(Locale.ROOT).endsWith(".cs3")
    }

    /** `md5(key)` as a Tachiyomi id: first 8 bytes big-endian, sign bit cleared (the Stremio rule). */
    private fun md5Id(key: String): Long {
        val digest = MessageDigest.getInstance("MD5").digest(key.toByteArray())
        var high = 0L
        for (i in 0 until 8) high = (high shl 8) or (digest[i].toLong() and 0xff)
        return high and Long.MAX_VALUE
    }
}
