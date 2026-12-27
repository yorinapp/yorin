package eu.kanade.tachiyomi.data.track.novel

import android.content.Context
import androidx.core.content.edit
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import mihon.feature.media.runtime.AndroidKeystoreSecretCipher

/**
 * A login a site hands out in a web page (Novel Updates, NovelList): the session secret read from the WebView's
 * cookies, encrypted with the Keystore like other secrets and never in backups.
 */
class WebLoginAccount(context: Context, prefsName: String) : WebSession {
    private val store = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)

    private val _loggedIn = MutableStateFlow(secret() != null)
    val loggedIn: StateFlow<Boolean> = _loggedIn.asStateFlow()

    override val isLoggedIn: Boolean get() = _loggedIn.value

    override fun secret(): String? = store.getString(SECRET, null)
        ?.let { runCatching { AndroidKeystoreSecretCipher.decrypt(it) }.getOrNull() }
        ?.takeIf { it.isNotBlank() }

    override fun save(secret: String) {
        store.edit { putString(SECRET, AndroidKeystoreSecretCipher.encrypt(secret)) }
        _loggedIn.value = true
    }

    fun logout() {
        store.edit { clear() }
        _loggedIn.value = false
    }

    private companion object {
        const val SECRET = "secret"
    }
}

/** What a tracker needs of its login, so tests can stand in for the Keystore. */
interface WebSession {
    val isLoggedIn: Boolean
    fun secret(): String?
    fun save(secret: String)
}

/** One request at a time, a short pause between two: how these sites without an api are asked. */
class RequestGate(private val pauseMillis: Long = 600) {
    private val mutex = Mutex()
    private var last = 0L

    suspend fun <T> run(block: suspend () -> T): T = mutex.withLock {
        val wait = last + pauseMillis - System.currentTimeMillis()
        if (wait > 0) delay(wait)
        try {
            block()
        } finally {
            last = System.currentTimeMillis()
        }
    }
}
