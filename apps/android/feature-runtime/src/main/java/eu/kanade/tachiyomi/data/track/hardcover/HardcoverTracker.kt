package eu.kanade.tachiyomi.data.track.hardcover

import android.content.Context
import androidx.core.content.edit
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import mihon.feature.media.runtime.AndroidKeystoreSecretCipher
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/**
 * The Hardcover login: the personal API token, encrypted with the Keystore like other secrets and never in backups,
 * with the user's id and name.
 */
class HardcoverAccount(context: Context) : HardcoverSession {
    private val store = context.getSharedPreferences("hardcover_account", Context.MODE_PRIVATE)

    private val _username = MutableStateFlow(store.getString(USERNAME, "").orEmpty())

    /** The name Hardcover knows the token's owner by; blank when logged out. */
    val username: StateFlow<String> = _username.asStateFlow()

    private val _loggedIn = MutableStateFlow(token() != null)
    val loggedIn: StateFlow<Boolean> = _loggedIn.asStateFlow()

    override val isLoggedIn: Boolean get() = _loggedIn.value

    override fun token(): String? = store.getString(TOKEN, null)
        ?.let { runCatching { AndroidKeystoreSecretCipher.decrypt(it) }.getOrNull() }
        ?.takeIf { it.isNotBlank() }

    override fun userId(): Long? = store.getLong(USER_ID, 0).takeIf { it > 0 }

    override fun save(token: String, userId: Long, username: String) {
        store.edit {
            putString(TOKEN, AndroidKeystoreSecretCipher.encrypt(token))
            putLong(USER_ID, userId)
            putString(USERNAME, username)
        }
        _username.value = username
        _loggedIn.value = true
    }

    fun logout() {
        store.edit { clear() }
        _username.value = ""
        _loggedIn.value = false
    }

    private companion object {
        const val TOKEN = "token"
        const val USER_ID = "user_id"
        const val USERNAME = "username"
    }
}

/** Hardcover as the app holds it: the login and the novel tracker api on it. */
@Inject
@SingleIn(AppScope::class)
class HardcoverTracker(context: Context, network: NetworkHelper) {
    val account = HardcoverAccount(context)

    private val transport = HardcoverTransport { token, query, variables ->
        val body = buildJsonObject {
            put("query", query)
            put("variables", variables)
        }
        val request = Request.Builder()
            .url(HardcoverRequests.API)
            .post(body.toString().toRequestBody("application/json; charset=utf-8".toMediaType()))
            .header("Accept", "application/json")
            .header("User-Agent", HardcoverRequests.USER_AGENT)
            .header("Authorization", "Bearer $token")
            .build()
        withContext(Dispatchers.IO) {
            network.client.newCall(request).await().use { HardcoverRequests.judge(it.code, it.body.string()) }
        }
    }

    val api = HardcoverNovelApi(account, transport)
}
