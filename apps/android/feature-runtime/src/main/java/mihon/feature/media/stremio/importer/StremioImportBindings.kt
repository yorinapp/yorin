package mihon.feature.media.stremio.importer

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
import mihon.feature.media.runtime.AndroidKeystoreSecretCipher
import mihon.feature.media.stremio.StremioAddonManager
import mihon.feature.media.stremio.StremioProvider
import mihon.feature.media.ui.detail.MediaSync
import okhttp3.logging.HttpLoggingInterceptor
import shiori.domain.media.repository.MediaEpisodeRepository
import shiori.domain.media.repository.MediaRepository

@ContributesTo(AppScope::class)
@BindingContainer
object StremioImportBindings {

    @Provides
    @SingleIn(AppScope::class)
    fun providesStremioAccount(context: Context): StremioAccount {
        // Its own private file, encrypted with the Keystore: nothing else ever holds the session key.
        val store = context.getSharedPreferences("stremio_account_secure", Context.MODE_PRIVATE)
        val keys = object : StremioAccount.KeyStore {
            override fun get(): String? = store.getString(KEY, null)
                ?.let { runCatching { AndroidKeystoreSecretCipher.decrypt(it) }.getOrNull() }

            override fun put(key: String) = store.edit { putString(KEY, AndroidKeystoreSecretCipher.encrypt(key)) }

            override fun remove() = store.edit { remove(KEY) }
        }
        return StremioAccount(keys, context.getSharedPreferences("stremio_import", Context.MODE_PRIVATE))
    }

    @Provides
    @SingleIn(AppScope::class)
    fun providesStremioImporter(
        account: StremioAccount,
        network: NetworkHelper,
        mediaRepository: MediaRepository,
        episodeRepository: MediaEpisodeRepository,
        sync: MediaSync,
        provider: StremioProvider,
        addons: StremioAddonManager,
        @AppCoroutineScope scope: CoroutineScope,
    ): StremioImporter {
        // Verbose logging prints URLs and bodies, and the session key is in every request.
        val client = network.client.newBuilder()
            .apply { networkInterceptors().removeAll { it is HttpLoggingInterceptor } }
            .build()
        val http = OkHttpMediaHttp(client)
        return StremioImporter(
            account = account,
            api = { StremioAccountClient(http) },
            writer = { options ->
                StremioImportWriter(mediaRepository, episodeRepository, sync, provider, addons, http, options)
            },
            addons = addons,
            scope = scope,
        )
    }

    private const val KEY = "auth_key"
}
