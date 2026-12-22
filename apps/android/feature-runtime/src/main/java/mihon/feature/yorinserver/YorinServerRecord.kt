package mihon.feature.yorinserver

import kotlinx.serialization.Serializable

/** A source of the server's Mihon extension host, kept so library titles keep it while the server is away. */
@Serializable
data class YorinMihonSourceRecord(
    val id: String,
    val name: String,
    val lang: String,
    val supportsLatest: Boolean = true,
    val pkgName: String = "",
    val baseUrl: String? = null,
)

/**
 * A Yorin server as stored (`docs/yorin-server.md`, "Data"). No secrets: the access key lives encrypted in
 * [YorinServerConnections.Tokens]. [serverId] is `md5("yorin/<baseUrl>")`, [remoteId] the server's own id.
 */
@Serializable
data class YorinServerRecord(
    val serverId: Long,
    val remoteId: String? = null,
    val name: String,
    val baseUrl: String,
    val addedAt: Long,
    /** Engines that were usable at the last good check. */
    val engines: List<String> = emptyList(),
    /** `internalName`s of the managed add-ons, to keep their URLs while the server is away. */
    val addons: List<String> = emptyList(),
    /** Each managed add-on's extension `tvTypes`, by `internalName`: which Browse modes it lists under. */
    val addonTypes: Map<String, List<String>> = emptyMap(),
    val mihonSources: List<YorinMihonSourceRecord> = emptyList(),
    /** Mihon repositories added to this server's extension host (the host keeps none itself). */
    val mihonRepos: List<String> = emptyList(),
) {
    val host: String get() = baseUrl.substringAfter("://")

    val subtitle: String get() = "Yorin server · $host"
}
