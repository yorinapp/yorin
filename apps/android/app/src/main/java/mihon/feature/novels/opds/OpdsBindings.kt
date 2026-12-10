package mihon.feature.novels.opds

import android.content.Context
import androidx.core.content.edit
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.BindingContainer
import dev.zacsweers.metro.ContributesTo
import dev.zacsweers.metro.Provides
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.NetworkHelper
import mihon.feature.media.runtime.AndroidKeystoreSecretCipher
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore

@ContributesTo(AppScope::class)
@BindingContainer
object OpdsBindings {

    @Provides
    @SingleIn(AppScope::class)
    fun providesOpdsServers(context: Context, preferenceStore: PreferenceStore): OpdsServers {
        // App state: backups never carry the server list or its passwords.
        val list = preferenceStore.getString(Preference.appStateKey("pref_opds_servers"), "[]")
        val storage = object : OpdsServers.Storage {
            override var servers: String
                get() = list.get()
                set(value) = list.set(value)
        }
        val store = context.getSharedPreferences("opds_passwords", Context.MODE_PRIVATE)
        val passwords = object : OpdsServers.Passwords {
            private fun key(sourceId: Long) = "opds.password.$sourceId"

            override fun get(sourceId: Long): String? = store.getString(key(sourceId), null)
                ?.let { runCatching { AndroidKeystoreSecretCipher.decrypt(it) }.getOrNull() }

            override fun put(sourceId: Long, password: String) =
                store.edit { putString(key(sourceId), AndroidKeystoreSecretCipher.encrypt(password)) }

            override fun remove(sourceId: Long) = store.edit { remove(key(sourceId)) }
        }
        return OpdsServers(storage, passwords)
    }

    @Provides
    @SingleIn(AppScope::class)
    fun providesOpdsClient(network: NetworkHelper): OpdsClient = OpdsClient(network.client)
}
