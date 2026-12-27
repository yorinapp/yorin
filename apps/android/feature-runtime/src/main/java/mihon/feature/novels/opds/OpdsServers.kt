package mihon.feature.novels.opds

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import shiori.domain.novel.model.NovelIds

/**
 * A book server as stored: no secrets, the password lives encrypted in [OpdsServers.Passwords]. [url] is the
 * catalog's start page, saved as typed without a trailing slash; the source id is `md5("opds/" + url + "/" + user)`.
 */
@Serializable
data class OpdsServerRecord(
    val name: String,
    val url: String,
    val user: String,
    val addedAt: Long,
) {
    val sourceId: Long get() = NovelIds.opdsSourceId(url, user)

    val host: String get() = url.toHttpUrlOrNull()?.host ?: url

    /** "host/path · user". */
    val subtitle: String
        get() = listOf(url.substringAfter("://"), user).filter { it.isNotEmpty() }.joinToString(" · ")
}

/** What a request to a server is signed with; [headerFor] gives the `Authorization` header for the server's own origin only. */
class OpdsAccess(val url: String, val user: String, private val password: String) {
    private val origin = origin(url)

    fun headerFor(target: String): String? =
        if (origin != null && origin(target) == origin) Opds.basicAuthHeader(user, password) else null

    override fun toString() = "OpdsAccess($url, $user)"

    private fun origin(text: String): Triple<String, String, Int>? =
        text.toHttpUrlOrNull()?.let { Triple(it.scheme, it.host, it.port) }
}

/** The presets of the add-server sheet; the address saved is the catalog's start page. */
enum class OpdsPreset(val needsKey: Boolean = false, val fixedUrl: String? = null) {
    CUSTOM,
    CALIBRE,
    KAVITA(needsKey = true),
    KOMGA,
    STANDARD_EBOOKS(fixedUrl = "https://standardebooks.org/feeds/opds"),
    ;

    /** The catalog address this preset makes from what was typed; null when something is missing. */
    fun url(address: String, key: String = ""): String? {
        fixedUrl?.let { return it }
        val base = address.trim().trimEnd('/')
        if (base.isEmpty()) return null
        return when (this) {
            CUSTOM -> base
            CALIBRE -> "$base/opds"
            KOMGA -> "$base/opds/v1.2/catalog"
            KAVITA -> key.trim().trim('/').takeIf { it.isNotEmpty() }?.let { "$base/api/opds/$it" }
            STANDARD_EBOOKS -> null
        }
    }
}

/** The address as saved: trimmed, no trailing slash, http or https; null when it is not one. */
fun normalizeOpdsUrl(url: String): String? {
    val trimmed = url.trim().trimEnd('/')
    val parsed = trimmed.toHttpUrlOrNull() ?: return null
    return trimmed.takeIf { parsed.host.isNotEmpty() }
}

/**
 * The saved book servers (Browse › Servers in Novels): records in app-state preferences, so backups never carry
 * them, and passwords encrypted with the Keystore like Jellyfin tokens.
 */
class OpdsServers(private val storage: Storage, private val passwords: Passwords) {
    interface Storage {
        var servers: String
    }

    interface Passwords {
        fun get(sourceId: Long): String?
        fun put(sourceId: Long, password: String)
        fun remove(sourceId: Long)
    }

    private val json = Json { ignoreUnknownKeys = true }
    private val _servers = MutableStateFlow(read())
    val servers: StateFlow<List<OpdsServerRecord>> = _servers.asStateFlow()

    private fun read(): List<OpdsServerRecord> =
        runCatching { json.decodeFromString<List<OpdsServerRecord>>(storage.servers) }.getOrDefault(emptyList())

    @Synchronized
    private fun write(list: List<OpdsServerRecord>) {
        storage.servers = json.encodeToString(list)
        _servers.value = list
    }

    fun record(sourceId: Long): OpdsServerRecord? = _servers.value.firstOrNull { it.sourceId == sourceId }

    fun hasPassword(sourceId: Long): Boolean = !passwords.get(sourceId).isNullOrEmpty()

    fun access(record: OpdsServerRecord) = OpdsAccess(record.url, record.user, passwords.get(record.sourceId).orEmpty())

    /**
     * Adds a server, or edits the one with id [editing]. A blank [password] keeps the saved one (unless [clearPassword]);
     * a changed address or username makes a new source id, so the password is carried along. Null [url] is invalid.
     */
    @Synchronized
    fun save(
        editing: Long?,
        name: String,
        url: String,
        user: String,
        password: String,
        clearPassword: Boolean = false,
    ): OpdsServerRecord {
        val normalized = normalizeOpdsUrl(url) ?: throw IllegalArgumentException("Not an address")
        val previous = editing?.let(::record)
        val record = OpdsServerRecord(
            name = name.trim().ifEmpty { defaultName(normalized) },
            url = normalized,
            user = user.trim(),
            addedAt = previous?.addedAt ?: System.currentTimeMillis(),
        )
        val id = record.sourceId
        val carried = previous?.let { passwords.get(it.sourceId) }
        when {
            clearPassword -> passwords.remove(id)
            password.isNotEmpty() -> passwords.put(id, password)
            carried != null -> passwords.put(id, carried)
        }
        if (previous != null && previous.sourceId != id) passwords.remove(previous.sourceId)
        write(_servers.value.filterNot { it.sourceId == id || it.sourceId == previous?.sourceId } + record)
        return record
    }

    /** Forgets the server and its password. Books already added stay in the library. */
    fun remove(sourceId: Long) {
        passwords.remove(sourceId)
        write(_servers.value.filterNot { it.sourceId == sourceId })
    }

    companion object {
        fun defaultName(url: String): String = url.toHttpUrlOrNull()?.host ?: url
    }
}
