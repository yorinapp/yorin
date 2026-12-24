package mihon.feature.yorinserver.ui

import android.content.Context
import eu.kanade.tachiyomi.BuildConfig
import mihon.feature.media.cloudstream.CloudStreamAddon
import mihon.feature.yorinserver.FoundServer
import mihon.feature.yorinserver.YorinServerConnections
import mihon.feature.yorinserver.YorinServerRecord
import mihon.feature.yorinserver.YorinServerRules
import java.io.File

/**
 * Debug builds only: canned content for screenshots. A `files/yorin-server-demo` file turns it on (found servers on
 * the Connect screen, a demo server page behind them); an empty `files/yorin-server-demo-tv` shows the TV layout on
 * any device. Nothing is read from or written to a server.
 */
internal object YorinServerDemo {
    const val SERVER_ID = 1L

    private fun on(context: Context) = BuildConfig.DEBUG && File(context.filesDir, "yorin-server-demo").exists()

    fun forcesTv(context: Context): Boolean =
        BuildConfig.DEBUG && File(context.filesDir, "yorin-server-demo-tv").exists()

    fun found(context: Context): List<FoundServer>? = if (on(context)) {
        listOf(
            FoundServer("http://192.168.1.20:4610", "Studio Mac", listOf("Mihon", "CloudStream")),
            FoundServer("http://192.168.1.31:4610", "Living-room PC", listOf("CloudStream")),
        )
    } else {
        null
    }

    /** The demo server's installed CloudStream extensions with their "use for other titles" setting. */
    fun cloudStreamAddons(context: Context, serverId: Long): List<CloudStreamAddon>? {
        if (!on(context) || serverId != SERVER_ID) return null
        return listOf(
            CloudStreamAddon("ExampleFilms", "Example Films", "", useForOtherTitles = true),
            CloudStreamAddon("ExampleSeries", "Example Series", "", useForOtherTitles = false),
            CloudStreamAddon("ExampleAnime", "Example Anime", "", useForOtherTitles = true),
        )
    }

    fun server(context: Context, serverId: Long): ServerView? {
        if (!on(context) || serverId != SERVER_ID) return null
        val info = YorinServerRules.parseInfo(
            """{"serverId":"6f1c2d3e-0000-4000-8000-00000000a001","name":"Studio Mac",""" +
                """"version":"1.0.0","apiVersion":1,"engines":[""" +
                """{"id":"cloudstream","status":"running","extensions":6},{"id":"mihon","status":"running"}]}""",
        ) as YorinServerRules.ServerInfo.Read
        return ServerView(
            record = YorinServerRecord(
                serverId = SERVER_ID,
                remoteId = info.remoteId,
                name = "Studio Mac",
                baseUrl = "http://192.168.1.20:4610",
                addedAt = 0,
                engines = listOf(YorinServerRules.MIHON, YorinServerRules.CLOUDSTREAM),
            ),
            status = YorinServerConnections.Status(YorinServerRules.State.CONNECTED, info),
            sourceCount = 14,
            mihonInstalled = 18,
            mihonUpdates = 2,
            addonCount = 6,
            csInstalled = 6,
            repos = listOf(
                RepoView(
                    "https://example.org/manga/index.min.json",
                    "Example Manga Repo",
                    YorinServerRules.RepoKind.MIHON,
                    120,
                ),
                RepoView(
                    "https://example.org/streams/repo.json",
                    "Example Streams",
                    YorinServerRules.RepoKind.CLOUDSTREAM,
                    12,
                ),
            ),
        )
    }
}

/** A repository on a server, as its page lists it. */
internal data class RepoView(
    val url: String,
    val name: String,
    val kind: YorinServerRules.RepoKind,
    val extensions: Int?,
)

/** Everything a server's page shows. [mihonInstalled] and the like are null while they load. */
internal data class ServerView(
    val record: YorinServerRecord,
    val status: YorinServerConnections.Status,
    val sourceCount: Int,
    val mihonInstalled: Int? = null,
    val mihonUpdates: Int = 0,
    val addonCount: Int = 0,
    val csInstalled: Int? = null,
    val repos: List<RepoView> = emptyList(),
)
