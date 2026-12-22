package mihon.feature.suwayomi

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import mihon.feature.media.core.MediaHttp
import mihon.feature.yorinserver.YorinServerRules
import okhttp3.OkHttpClient

/**
 * A Suwayomi server as stored. No secrets: the password lives encrypted in [SuwayomiServers.Passwords]. [sources] is
 * kept so library titles keep their source while the server is offline.
 */
@Serializable
data class SuwayomiServerRecord(
    val serverId: Long,
    val name: String,
    val url: String,
    val userName: String,
    val addedAt: Long,
    val sources: List<SuwayomiRemoteSource> = emptyList(),
    /** Set on the record a Yorin server adds for its Suwayomi engine: no login, the access key comes from the app. */
    val yorinServerId: Long? = null,
) {
    /** "Suwayomi · host/path · user". */
    val subtitle: String
        get() = listOf("Suwayomi", url.substringAfter("://"), userName).filter { it.isNotEmpty() }.joinToString(" · ")
}

/**
 * Suwayomi servers (Sources › Your servers & folders): records in app-state preferences, passwords encrypted with the
 * Keystore. Each source installed on a server is one [SuwayomiSource] in [sources], which the source manager lists
 * with the installed extensions.
 */
class SuwayomiServers(
    private val http: MediaHttp,
    private val okHttp: Lazy<OkHttpClient>,
    private val storage: Storage,
    private val passwords: Passwords,
    /** A connected Yorin server's access key (never stored in a record), by server id. */
    private val yorinToken: (Long) -> String? = { null },
) {
    interface Storage {
        var servers: String
    }

    interface Passwords {
        fun get(serverId: Long): String?
        fun put(serverId: Long, password: String)
        fun remove(serverId: Long)
    }

    private val json = Json { ignoreUnknownKeys = true }
    private val _servers = MutableStateFlow(read())

    /** The servers the user added; a Yorin server's Suwayomi record is shown with that server instead. */
    private val addedServers = MutableStateFlow(_servers.value.filter { it.yorinServerId == null })
    val servers: StateFlow<List<SuwayomiServerRecord>> = addedServers.asStateFlow()

    /** Every record, a Yorin server's included. */
    val allServers: StateFlow<List<SuwayomiServerRecord>> = _servers.asStateFlow()
    private val _sources = MutableStateFlow(buildSources(_servers.value))
    val sources: StateFlow<List<SuwayomiSource>> = _sources.asStateFlow()

    private fun read(): List<SuwayomiServerRecord> =
        runCatching { json.decodeFromString<List<SuwayomiServerRecord>>(storage.servers) }.getOrDefault(emptyList())

    @Synchronized
    private fun write(list: List<SuwayomiServerRecord>) {
        storage.servers = json.encodeToString(list)
        _servers.value = list
        addedServers.value = list.filter { it.yorinServerId == null }
        _sources.value = buildSources(list)
    }

    private fun buildSources(list: List<SuwayomiServerRecord>): List<SuwayomiSource> = list.flatMap { record ->
        val api = client(record)
        val client = record.yorinServerId?.let { id ->
            okHttp.value.newBuilder().addInterceptor(RewriteBase(record.url) { yorinBase(id, record.url) }).build()
        } ?: okHttp.value
        record.sources.map { SuwayomiSource(record.serverId, record.name, it, api, client) }
    }

    fun record(serverId: Long): SuwayomiServerRecord? = _servers.value.firstOrNull { it.serverId == serverId }

    /** The server a Yorin source id belongs to, if it is a Suwayomi source. */
    fun source(sourceId: Long): SuwayomiSource? = _sources.value.firstOrNull { it.id == sourceId }

    /** The Yorin server a Suwayomi source is reached through, null for a server added on its own. */
    fun yorinServerOf(sourceId: Long): Long? =
        source(sourceId)?.let { s -> _servers.value.firstOrNull { it.serverId == s.serverId }?.yorinServerId }

    /** The Suwayomi base of a Yorin server's [url] (token-free) with its access key in the path. */
    private fun yorinBase(yorinServerId: Long, url: String): String? = yorinToken(yorinServerId)
        ?.let { YorinServerRules.Urls(url.removeSuffix("/suwayomi"), it).suwayomiBase }

    fun client(record: SuwayomiServerRecord): SuwayomiClient {
        val yorin = record.yorinServerId
        if (yorin != null) {
            return SuwayomiClient(http, record.url, "", "", requestBase = yorinBase(yorin, record.url) ?: record.url)
        }
        return SuwayomiClient(http, record.url, record.userName, passwords.get(record.serverId).orEmpty())
    }

    fun client(serverId: Long): SuwayomiClient = client(record(serverId) ?: throw SuwayomiException.Removed())

    /** Checks the address and login; returns what the server says it is. */
    suspend fun test(address: String, username: String, password: String): SuwayomiAbout {
        val url = SuwayomiRules.normalizeUrl(address) ?: throw SuwayomiException.InvalidAddress()
        return SuwayomiClient(http, url, username.trim(), password).about()
    }

    /** Checks the server, reads its sources and adds it (or replaces the one with the same address and user). */
    suspend fun add(name: String, address: String, username: String, password: String): SuwayomiServerRecord {
        val user = username.trim()
        val url = SuwayomiRules.normalizeUrl(address) ?: throw SuwayomiException.InvalidAddress()
        val api = SuwayomiClient(http, url, user, password)
        api.about()
        val sources = api.sources()
        val serverId = SuwayomiRules.serverId(url, user)
        val record = SuwayomiServerRecord(
            serverId = serverId,
            name = name.trim().ifEmpty { SuwayomiRules.defaultName(url) },
            url = url,
            userName = user,
            addedAt = record(serverId)?.addedAt ?: System.currentTimeMillis(),
            sources = sources,
        )
        if (user.isEmpty()) passwords.remove(serverId) else passwords.put(serverId, password)
        write(_servers.value.filterNot { it.serverId == serverId } + record)
        return record
    }

    /** Re-reads the server's sources (on its page and after extension changes). */
    suspend fun refreshSources(serverId: Long): SuwayomiServerRecord {
        val record = record(serverId) ?: throw SuwayomiException.Removed()
        val sources = client(record).sources()
        if (sources == record.sources) return record
        val updated = record.copy(sources = sources)
        write(_servers.value.map { if (it.serverId == serverId) updated else it })
        return updated
    }

    /** Forgets the server and its password. Library titles stay (as a missing source until it is added again). */
    fun remove(serverId: Long) {
        passwords.remove(serverId)
        write(_servers.value.filterNot { it.serverId == serverId })
    }

    /**
     * The record of a Yorin server's Suwayomi engine: [serverId] and [baseUrl] are token-free, so library titles keep
     * their source when the access key changes (`contracts/fixtures/yorin-server/urls.json`).
     */
    suspend fun addYorinServer(
        serverId: Long,
        yorinServerId: Long,
        name: String,
        baseUrl: String,
    ): SuwayomiServerRecord {
        val api = SuwayomiClient(http, baseUrl, "", "", requestBase = yorinBase(yorinServerId, baseUrl) ?: baseUrl)
        val sources = api.sources()
        val record = SuwayomiServerRecord(
            serverId = serverId,
            name = name,
            url = baseUrl,
            userName = "",
            addedAt = record(serverId)?.addedAt ?: System.currentTimeMillis(),
            sources = sources,
            yorinServerId = yorinServerId,
        )
        write(_servers.value.filterNot { it.serverId == serverId } + record)
        return record
    }

    fun removeYorinServer(yorinServerId: Long) =
        write(_servers.value.filterNot { it.yorinServerId == yorinServerId })

    /** Sends requests for [from] (a record's token-free base) to the address [to] gives. */
    private class RewriteBase(private val from: String, private val to: () -> String?) : okhttp3.Interceptor {
        override fun intercept(chain: okhttp3.Interceptor.Chain): okhttp3.Response {
            val request = chain.request()
            val target = to()
            val url = request.url.toString()
            if (target == null || !url.startsWith(from)) return chain.proceed(request)
            return chain.proceed(request.newBuilder().url(target + url.removePrefix(from)).build())
        }
    }
}
