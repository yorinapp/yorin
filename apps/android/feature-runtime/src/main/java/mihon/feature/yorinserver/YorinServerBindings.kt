package mihon.feature.yorinserver

import android.content.Context
import androidx.core.content.edit
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.BindingContainer
import dev.zacsweers.metro.ContributesTo
import dev.zacsweers.metro.Provides
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.ui.player.OkHttpMediaHttp
import kotlinx.coroutines.CoroutineScope
import mihon.core.metro.AppCoroutineScope
import mihon.feature.media.cloudstream.CloudStreamAddonTypes
import mihon.feature.media.runtime.AndroidKeystoreSecretCipher
import mihon.feature.media.stremio.StremioAddonManager
import mihon.feature.suwayomi.SuwayomiServers
import okhttp3.logging.HttpLoggingInterceptor
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore

/** The access keys, encrypted with the Keystore in their own private file (as TorBox's key and Stremio's session). */
class YorinServerTokens(context: Context) : YorinServerConnections.Tokens {
    private val store = context.getSharedPreferences("yorin_server_tokens", Context.MODE_PRIVATE)

    private fun key(serverId: Long) = "yorinServer.token.$serverId"

    override fun get(serverId: Long): String? = store.getString(key(serverId), null)
        ?.let { runCatching { AndroidKeystoreSecretCipher.decrypt(it) }.getOrNull() }

    override fun put(serverId: Long, token: String) =
        store.edit { putString(key(serverId), AndroidKeystoreSecretCipher.encrypt(token)) }

    override fun remove(serverId: Long) = store.edit { remove(key(serverId)) }
}

@ContributesTo(AppScope::class)
@BindingContainer
object YorinServerBindings {

    @Provides
    @SingleIn(AppScope::class)
    fun providesYorinServerTokens(context: Context): YorinServerTokens = YorinServerTokens(context)

    @Provides
    @SingleIn(AppScope::class)
    fun providesYorinServerUrls(): YorinServerUrls = YorinServerUrls()

    @Provides
    @SingleIn(AppScope::class)
    fun providesYorinServerConnections(
        network: NetworkHelper,
        preferenceStore: PreferenceStore,
        tokens: YorinServerTokens,
        urls: YorinServerUrls,
        addons: Lazy<StremioAddonManager>,
        suwayomi: Lazy<SuwayomiServers>,
        addonTypes: CloudStreamAddonTypes,
        @AppCoroutineScope scope: CoroutineScope,
    ): YorinServerConnections {
        // App state: backups never carry the server list or its keys (docs/yorin-server.md).
        val list = preferenceStore.getString(Preference.appStateKey("pref_yorin_servers"), "[]")
        val storage = object : YorinServerConnections.Storage {
            override var servers: String
                get() = list.get()
                set(value) = list.set(value)
        }
        // The access key is in every request path: no URL logging
        val client = lazy {
            network.client.newBuilder()
                .apply { networkInterceptors().removeAll { it is HttpLoggingInterceptor } }
                .build()
        }
        val links = object : YorinServerLinks {
            override suspend fun syncAddons(serverId: Long, internalNames: List<String>?) =
                addons.value.syncYorinServer(serverId, internalNames)

            override suspend fun syncSuwayomi(serverId: Long, name: String, baseUrl: String) {
                val urls = YorinServerRules.Urls(baseUrl, "")
                suwayomi.value.addYorinServer(urls.suwayomiServerId, serverId, name, urls.suwayomiRecordUrl)
            }

            override suspend fun removeAddons(serverId: Long) = addons.value.removeYorinServer(serverId)

            override fun removeSuwayomi(serverId: Long) = suwayomi.value.removeYorinServer(serverId)
        }
        return YorinServerConnections(
            client = YorinServerClient(OkHttpMediaHttp(client)),
            storage = storage,
            tokens = tokens,
            links = links,
            addonUrls = urls,
            okHttp = client,
            scope = scope,
            addonTypes = addonTypes,
        )
    }
}
