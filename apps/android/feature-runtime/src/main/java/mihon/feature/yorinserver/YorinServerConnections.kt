package mihon.feature.yorinserver

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import mihon.feature.media.cloudstream.CloudStreamAddonTypes
import mihon.feature.yorinserver.YorinServerRules.State
import okhttp3.OkHttpClient

/** Manifest URLs of the managed add-ons (with the access key), by row key; only in memory. */
class YorinServerUrls {
    @Volatile
    private var urls: Map<String, String> = emptyMap()

    fun get(key: String): String? = urls[key]

    /** Replaces what is known about [serverId]'s add-ons. */
    @Synchronized
    fun set(serverId: Long, addons: Map<String, String>) {
        val prefix = YorinServerRules.addonKey(serverId, "")
        urls = urls.filterKeys { !it.startsWith(prefix) } + addons
    }
}

/** What a connection adds to the app besides its own record. */
interface YorinServerLinks {
    /** Makes the server's CloudStream extensions the managed add-ons [internalNames] (null: left as they are, paused). */
    suspend fun syncAddons(serverId: Long, internalNames: List<String>?)

    /** The Suwayomi record of the server's Suwayomi engine. */
    suspend fun syncSuwayomi(serverId: Long, name: String, baseUrl: String)

    suspend fun removeAddons(serverId: Long)

    fun removeSuwayomi(serverId: Long)
}

/**
 * The Yorin servers this device is connected to (`docs/yorin-server.md`). A connection adds its Mihon host sources
 * ([sources]), a Suwayomi record and the CloudStream add-ons (through [links]); disconnecting removes all of it. The
 * access key is only in [Tokens].
 */
class YorinServerConnections(
    val client: YorinServerClient,
    private val storage: Storage,
    private val tokens: Tokens,
    private val links: YorinServerLinks,
    private val addonUrls: YorinServerUrls,
    private val okHttp: Lazy<OkHttpClient>,
    private val scope: CoroutineScope,
    private val now: () -> Long = System::currentTimeMillis,
    private val addonTypes: CloudStreamAddonTypes = CloudStreamAddonTypes(),
) {
    interface Storage {
        var servers: String
    }

    interface Tokens {
        fun get(serverId: Long): String?
        fun put(serverId: Long, token: String)
        fun remove(serverId: Long)
    }

    /** The last check of a server: [state] null before the first, [info] what `yorin.json` said. */
    data class Status(
        val state: State? = null,
        val info: YorinServerRules.ServerInfo.Read? = null,
        val checking: Boolean = false,
    )

    /** A connection that wasn't made: the state it ended in, with its message key. */
    class ConnectException(val state: State) : Exception(state.messageKey)

    private val json = Json { ignoreUnknownKeys = true }
    private val _servers = MutableStateFlow(read())
    val servers: StateFlow<List<YorinServerRecord>> = _servers.asStateFlow()
    private val _statuses = MutableStateFlow<Map<Long, Status>>(emptyMap())
    val statuses: StateFlow<Map<Long, Status>> = _statuses.asStateFlow()
    private val _sources = MutableStateFlow(buildSources(_servers.value))
    val sources: StateFlow<List<YorinMihonSource>> = _sources.asStateFlow()

    init {
        _servers.value.forEach(::publishAddonUrls)
    }

    private fun read(): List<YorinServerRecord> =
        runCatching { json.decodeFromString<List<YorinServerRecord>>(storage.servers) }.getOrDefault(emptyList())

    @Synchronized
    private fun write(list: List<YorinServerRecord>) {
        storage.servers = json.encodeToString(list)
        _servers.value = list
        _sources.value = buildSources(list)
    }

    private fun buildSources(list: List<YorinServerRecord>): List<YorinMihonSource> = list.flatMap { record ->
        if (record.mihonSources.isEmpty()) return@flatMap emptyList()
        val http = okHttp.value
        record.mihonSources.mapNotNull { remote ->
            remote.id.toLongOrNull() ?: return@mapNotNull null
            YorinMihonSource(record.serverId, record.name, remote, { method, args ->
                call(record.serverId, method, args)
            }, http)
        }
    }

    private suspend fun call(serverId: Long, method: String, args: JsonObject): JsonElement {
        val urls = urls(serverId) ?: throw YorinServerException(0, "This server is not connected")
        return client.mihon(urls, method, args)
    }

    /** What the server at [baseUrl] says it is, without an access key; null when it doesn't answer as one. */
    suspend fun peek(baseUrl: String): YorinServerRules.ServerInfo.Read? = client.check(baseUrl, null, null).info

    fun record(serverId: Long): YorinServerRecord? = _servers.value.firstOrNull { it.serverId == serverId }

    /** The URLs of a connected server with its access key, or null when it has none. */
    fun urls(serverId: Long): YorinServerRules.Urls? {
        val record = record(serverId) ?: return null
        val token = tokens.get(serverId) ?: return null
        return YorinServerRules.Urls(record.baseUrl, token)
    }

    /**
     * Checks the server and connects it: its record, the engines' sources and add-ons. Throws [ConnectException]
     * when the check doesn't end connected (a wrong access key, a server of another id, an engine off).
     */
    suspend fun connect(pairing: YorinServerRules.Pairing.Address, token: String): YorinServerRecord {
        val check = client.check(pairing.baseUrl, token, pairing.remoteId)
        val info = check.info
        if (check.state != State.CONNECTED || info == null) throw ConnectException(check.state)
        val serverId = pairing.serverId
        val record = YorinServerRecord(
            serverId = serverId,
            remoteId = info.remoteId,
            name = info.name,
            baseUrl = pairing.baseUrl,
            addedAt = record(serverId)?.addedAt ?: now(),
            engines = YorinServerRules.readyEngines(info),
            mihonRepos = record(serverId)?.mihonRepos.orEmpty(),
        )
        tokens.put(serverId, token)
        write(_servers.value.filterNot { it.serverId == serverId } + record)
        _statuses.update { it + (serverId to Status(State.CONNECTED, info)) }
        sync(serverId, info)
        return record(serverId) ?: record
    }

    /** Checks one server again; when it is connected, brings its sources and add-ons in line with the server. */
    suspend fun refresh(serverId: Long) {
        val record = record(serverId) ?: return
        _statuses.update { it + (serverId to (it[serverId] ?: Status()).copy(checking = true)) }
        val check = client.check(record.baseUrl, tokens.get(serverId), record.remoteId)
        _statuses.update { it + (serverId to Status(check.state, check.info ?: it[serverId]?.info)) }
        val info = check.info
        if (check.state == State.CONNECTED && info != null) {
            write(_servers.value.map { if (it.serverId == serverId) it.copy(name = info.name) else it })
            sync(serverId, info)
        } else {
            addonUrls.set(serverId, emptyMap())
            links.syncAddons(serverId, null)
        }
    }

    fun refreshAll() {
        _servers.value.forEach { server -> scope.launch { runCatching { refresh(server.serverId) } } }
    }

    private suspend fun sync(serverId: Long, info: YorinServerRules.ServerInfo.Read) {
        val urls = urls(serverId) ?: return
        val usable = YorinServerRules.readyEngines(info)
        var record = record(serverId) ?: return
        if (YorinServerRules.CLOUDSTREAM in usable) {
            val names = attempt { client.addons(urls) }
            if (names != null) {
                record = record.copy(addons = names, addonTypes = typesOf(urls, names) ?: record.addonTypes)
                write(_servers.value.map { if (it.serverId == serverId) record else it })
                publishAddonUrls(record)
                links.syncAddons(serverId, names)
            }
        }
        if (YorinServerRules.MIHON in usable) {
            attempt { client.mihonSources(urls) }?.let { sources ->
                record = record.copy(mihonSources = sources)
                write(_servers.value.map { if (it.serverId == serverId) record else it })
            }
        }
        if (YorinServerRules.SUWAYOMI in usable) {
            attempt { links.syncSuwayomi(serverId, record.name, record.baseUrl) }
        }
        _statuses.update { it + (serverId to (it[serverId] ?: Status()).copy(checking = false)) }
    }

    /** A call whose failure leaves what the app has as it is. */
    private suspend fun <T> attempt(block: suspend () -> T): T? = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }

    /** The `tvTypes` of the installed extensions [names] from the server's repositories; null when unreadable. */
    private suspend fun typesOf(urls: YorinServerRules.Urls, names: List<String>): Map<String, List<String>>? {
        val repos = attempt { client.repos(urls) } ?: return null
        val wanted = names.toSet()
        return repos.flatMap { it.extensions }.filter { it.internalName in wanted }
            .associate { it.internalName to it.tvTypes }
    }

    private fun publishAddonUrls(record: YorinServerRecord) {
        val urls = urls(record.serverId)
        addonTypes.set(
            YorinServerRules.addonKey(record.serverId, ""),
            record.addons.associate {
                YorinServerRules.addonKey(record.serverId, it) to record.addonTypes[it].orEmpty()
            },
        )
        addonUrls.set(
            record.serverId,
            if (urls == null) {
                emptyMap()
            } else {
                record.addons.associate { urls.addonKey(it) to urls.manifestUrl(it) }
            },
        )
    }

    /** Forgets the server and everything the connection added; titles stay in the library as a missing source. */
    suspend fun disconnect(serverId: Long) {
        links.removeAddons(serverId)
        links.removeSuwayomi(serverId)
        addonUrls.set(serverId, emptyMap())
        addonTypes.set(YorinServerRules.addonKey(serverId, ""), emptyMap())
        tokens.remove(serverId)
        write(_servers.value.filterNot { it.serverId == serverId })
        _statuses.update { it - serverId }
    }

    /** A Mihon repository added to the server's extension host. */
    fun addMihonRepo(serverId: Long, url: String) {
        val record = record(serverId) ?: return
        if (url in record.mihonRepos) return
        write(
            _servers.value.map {
                if (it.serverId ==
                    serverId
                ) {
                    record.copy(mihonRepos = record.mihonRepos + url)
                } else {
                    it
                }
            },
        )
    }

    fun removeMihonRepo(serverId: Long, url: String) {
        val record = record(serverId) ?: return
        write(
            _servers.value.map {
                if (it.serverId ==
                    serverId
                ) {
                    record.copy(mihonRepos = record.mihonRepos - url)
                } else {
                    it
                }
            },
        )
    }

    /** Re-reads the Mihon host's sources after an extension was installed or removed. */
    suspend fun refreshMihonSources(serverId: Long) {
        val urls = urls(serverId) ?: return
        val sources = client.mihonSources(urls)
        val record = record(serverId) ?: return
        write(_servers.value.map { if (it.serverId == serverId) record.copy(mihonSources = sources) else it })
    }

    /** Re-reads the CloudStream add-ons after an extension was installed or removed. */
    suspend fun refreshAddons(serverId: Long) {
        val urls = urls(serverId) ?: return
        val names = client.addons(urls)
        val record = record(serverId) ?: return
        val updated = record.copy(addons = names, addonTypes = typesOf(urls, names) ?: record.addonTypes)
        write(_servers.value.map { if (it.serverId == serverId) updated else it })
        publishAddonUrls(updated)
        links.syncAddons(serverId, names)
    }

    /** What adding a pasted repository link to a server made of it. */
    sealed interface RepoResult {
        data class Added(val kind: YorinServerRules.RepoKind, val url: String, val extensions: Int) : RepoResult

        /** The link isn't a Mihon or CloudStream repository. */
        data object NotRepository : RepoResult

        /** It is one, but the server's engine for it is off. */
        data class EngineOff(val kind: YorinServerRules.RepoKind) : RepoResult
    }

    /** What [link] is for a server (the address read first when its text doesn't say); null when it fails to read. */
    suspend fun classify(link: String): YorinServerRules.RepoLink? {
        val found = YorinServerRules.classifyLink(link)
        if (found.kind != YorinServerRules.RepoKind.NEEDS_BODY) return found
        val address = found.repoUrl.orEmpty()
        return try {
            val body = client.fetchText(address)
            var (kind, listUrl) = YorinServerRules.classifyBody(address, body, null)
            if (kind == YorinServerRules.RepoKind.NEEDS_PLUGIN_LIST && listUrl != null) {
                kind = YorinServerRules.classifyBody(address, body, client.fetchText(listUrl)).first
            }
            YorinServerRules.RepoLink(kind, address)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
    }

    /** The connected servers whose engine can take a repository of [kind]. */
    fun serversFor(kind: YorinServerRules.RepoKind): List<YorinServerRecord> {
        val engine = when (kind) {
            YorinServerRules.RepoKind.MIHON -> YorinServerRules.MIHON
            YorinServerRules.RepoKind.CLOUDSTREAM -> YorinServerRules.CLOUDSTREAM
            else -> return emptyList()
        }
        return servers.value.filter {
            engine in it.engines && statuses.value[it.serverId]?.state == YorinServerRules.State.CONNECTED
        }
    }

    /**
     * Adds the repository [link] points to (a `tachiyomi://add-repo` or `cloudstreamrepo://` link, or an address
     * read first) to the server: CloudStream's to its Bridge, Mihon's to the host's repositories kept here.
     */
    suspend fun addRepository(serverId: Long, link: String): RepoResult {
        val urls = urls(serverId) ?: return RepoResult.NotRepository
        val ready = record(serverId)?.engines.orEmpty()
        val found = classify(link) ?: return RepoResult.NotRepository
        val url = found.repoUrl ?: return RepoResult.NotRepository
        return when (found.kind) {
            YorinServerRules.RepoKind.CLOUDSTREAM -> {
                if (YorinServerRules.CLOUDSTREAM !in ready) return RepoResult.EngineOff(found.kind)
                RepoResult.Added(found.kind, url, client.addRepo(urls, url).extensions.size)
            }
            YorinServerRules.RepoKind.MIHON -> {
                if (YorinServerRules.MIHON !in ready) return RepoResult.EngineOff(found.kind)
                val repo = client.mihonRepo(urls, url)
                addMihonRepo(serverId, url)
                RepoResult.Added(found.kind, url, repo.extensions.size)
            }
            else -> RepoResult.NotRepository
        }
    }
}
